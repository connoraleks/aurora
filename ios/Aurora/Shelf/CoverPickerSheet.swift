import PhotosUI
import SwiftUI

/// Choose cover art for your copy: the edition you own, shown off on your shelf, your
/// bookcase and in what friends see you reading. Mirrors the website's /books/:id/cover.
struct CoverPickerSheet: View {
    let api: AuroraAPI
    let bookId: UUID
    let title: String
    /// Set to choose a club's cover art (owner and admins) instead of the reader's own.
    var club: (clubBookId: UUID, name: String, currentUrl: String?)? = nil
    /// Called as soon as the pick is saved, to show it right away (nil: the standard cover).
    var onPicked: ((String?) -> Void)? = nil
    /// The cover inside the reader's own EPUB or comic, when they added one: offered as a tile.
    var file: FileCover? = nil
    /// Called after the sheet closes, to reload in the background.
    let onChosen: () async -> Void

    struct FileCover {
        let image: UIImage
        /// With no pick, their library shows this one (`LocalBook.isDefaultCover`), so it's marked
        /// current; otherwise the book's cover shows.
        let isDefault: Bool
        /// The book has a standard cover to go back to.
        let hasStandard: Bool
        /// Makes it the default, or the standard cover.
        let setDefault: @MainActor (Bool) -> Void
    }

    /// The reader's library shows something else than the standard cover, and could show that.
    private var canGoBack: Bool {
        guard let file, file.isDefault else { return custom }
        return file.hasStandard
    }

    @Environment(\.dismiss) private var dismiss
    @State private var options: [CoverOption]?
    @State private var custom = false
    @State private var saving: String?
    @State private var error: String?
    @State private var photoItem: PhotosPickerItem?
    @State private var uploading = false

    private let columns = [GridItem(.adaptive(minimum: 96), spacing: 14)]
    private static let thumbPixels = 280

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    Text(club.map { "What \($0.name) shows for \(title). It follows the owner's cover art until you pick one." }
                        ?? "Show off the edition you own. Your pick appears in your library, on your profile and in what friends see you reading.")
                        .font(.footnote)
                        .foregroundStyle(Theme.inkMuted)
                    if club == nil {
                        VStack(alignment: .leading, spacing: 4) {
                            PhotosPicker(selection: $photoItem, matching: .images) {
                                Label(uploading ? "Uploading…" : "Upload your own", systemImage: "photo.badge.plus")
                                    .font(.subheadline.weight(.semibold))
                            }
                            .disabled(uploading || saving != nil)
                            Text("A photo of your copy, or art for an edition that isn't listed. Friends see it too; clubs keep the standard cover.")
                                .font(.caption)
                                .foregroundStyle(Theme.inkMuted)
                        }
                    }
                    if canGoBack || club != nil {
                        Button(club == nil ? "Go back to the standard cover" : "Follow the owner's cover art") {
                            file?.setDefault(false)
                            save(nil)
                        }
                            .font(.footnote.weight(.semibold))
                            .foregroundStyle(Theme.accent)
                            .disabled(saving != nil)
                    }
                    if let options {
                        // A comic may have no other editions, and still its file's cover.
                        if options.isEmpty, file == nil {
                            Text("Open Library doesn't list other editions of this book with covers.")
                                .font(.subheadline)
                                .foregroundStyle(Theme.inkMuted)
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 40)
                        } else {
                            LazyVGrid(columns: columns, alignment: .leading, spacing: 18) {
                                if club == nil, let file { fileTile(file) }
                                ForEach(options) { option in tile(option) }
                            }
                        }
                    } else if error == nil {
                        ProgressView().frame(maxWidth: .infinity).padding(.vertical, 40)
                    }
                    if let error {
                        Text(error).font(.footnote).foregroundStyle(Theme.danger)
                    }
                }
                .padding()
            }
            .background(Theme.bg.ignoresSafeArea())
            .navigationTitle(club == nil ? "Choose cover art" : "Club cover art")
            .navigationBarTitleDisplayMode(.inline)
            .sheetCloseToolbarItem()
            .task { await load() }
            .onChange(of: photoItem) { _, item in
                if let item { upload(item) }
            }
        }
        .sheetClose("Cancel")
    }

    private func tile(_ option: CoverOption) -> some View {
        // With no pick, the file's cover may be what shows, not the book's cover.
        let isCurrent = club.map { $0.currentUrl == option.coverUrl }
            ?? (option.current == true && (custom || file?.isDefault != true))
        return Button {
            save(option.coverUrl)
        } label: {
            VStack(alignment: .leading, spacing: 6) {
                // The 2:3 frame first, the art laid over it, so wide scans can't widen the tile.
                Color.clear
                    .aspectRatio(2 / 3, contentMode: .fit)
                    .overlay {
                        if let thumb = option.thumbnailURL {
                            // Through the cover cache, so the tapped thumbnail can stand in
                            // on the shelf at once (see save).
                            RemoteCover(url: thumb, maxPixels: Self.thumbPixels) { Theme.surfaceSunken }
                        } else {
                            Theme.surfaceSunken
                        }
                    }
                    .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
                .overlay {
                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                        .strokeBorder(isCurrent ? Theme.accent : Color.clear, lineWidth: 2.5)
                }
                .overlay {
                    if saving == option.coverUrl { ProgressView() }
                }
                Group {
                    if isCurrent {
                        Text("Current").fontWeight(.semibold).foregroundStyle(Theme.ink)
                    } else if option.recommended {
                        Text("Suggested").fontWeight(.semibold).foregroundStyle(Theme.ink)
                    }
                    Text(option.label + languageSuffix(option.language)).foregroundStyle(Theme.inkMuted)
                }
                .font(.caption2)
                .lineLimit(3)
            }
        }
        .buttonStyle(.plain)
        .disabled(isCurrent || saving != nil)
        .accessibilityLabel("Use the \(option.label) cover")
    }

    /// The cover inside the added file. Choosing it clears the pick; friends still see the
    /// book's cover, since the file never leaves this phone.
    private func fileTile(_ file: FileCover) -> some View {
        let isCurrent = !custom && file.isDefault
        return Button {
            file.setDefault(true)
            save(nil)
        } label: {
            VStack(alignment: .leading, spacing: 6) {
                Color.clear
                    .aspectRatio(2 / 3, contentMode: .fit)
                    .overlay { CoverFill(image: file.image) }
                    .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
                    .overlay {
                        RoundedRectangle(cornerRadius: 6, style: .continuous)
                            .strokeBorder(isCurrent ? Theme.accent : Color.clear, lineWidth: 2.5)
                    }
                Group {
                    if isCurrent {
                        Text("Current").fontWeight(.semibold).foregroundStyle(Theme.ink)
                    }
                    Text("Your EPUB's cover · friends see the standard one").foregroundStyle(Theme.inkMuted)
                }
                .font(.caption2)
                .lineLimit(3)
            }
        }
        .buttonStyle(.plain)
        .disabled(isCurrent || saving != nil)
        .accessibilityLabel("Use your EPUB's cover")
    }

    private func languageSuffix(_ code: String?) -> String {
        guard let code, code != "eng" else { return "" }
        let names = ["spa": "Spanish", "fre": "French", "ger": "German", "ita": "Italian", "por": "Portuguese", "dut": "Dutch", "jpn": "Japanese"]
        return " · " + (names[code] ?? code)
    }

    private func load() async {
        do {
            (options, custom) = try await api.coverOptions(bookId: bookId)
        } catch {
            self.error = "Open Library didn't answer. Try again in a minute."
        }
    }

    /// Uploads the chosen photo as this copy's cover art, shows it at once and closes.
    private func upload(_ item: PhotosPickerItem) {
        uploading = true
        error = nil
        Task {
            defer { uploading = false; photoItem = nil }
            guard let data = try? await item.loadTransferable(type: Data.self), let photo = CoverUpload.jpeg(from: data) else {
                error = "Couldn't read that picture. Try another one."
                return
            }
            do {
                let url = try await api.uploadCover(bookId: bookId, jpeg: photo.jpeg)
                if let remote = URL(string: url) { CoverImages.seed(remote, with: photo.image) }
                onPicked?(url)
                let reload = onChosen
                dismiss()
                Task { await reload() }
            } catch {
                self.error = "Couldn't upload that picture. Try again."
            }
        }
    }

    private func save(_ coverUrl: String?) {
        // Show the pick everywhere straight away and close; the save and the full-size art
        // follow in the background. The tapped thumbnail stands in until the art arrives.
        if let coverUrl, let url = URL(string: coverUrl),
           let thumb = options?.first(where: { $0.coverUrl == coverUrl })?.thumbnailURL,
           let image = CoverImages.cached(thumb, maxPixels: Self.thumbPixels) {
            CoverImages.seed(url, with: image)
        }
        if club == nil { onPicked?(coverUrl) }
        let api = api, bookId = bookId, club = club, reload = onChosen, picked = onPicked
        dismiss()
        Task {
            if let url = coverUrl.flatMap(URL.init(string:)) {
                // Warms the copy the Library's tiles draw.
                Task { _ = await CoverImages.image(for: url, maxPixels: CoverImages.maxPixels(forWidth: nil), detail: CoverImages.detail(forWidth: nil)) }
            }
            do {
                if let club {
                    try await api.chooseClubCover(clubBookId: club.clubBookId, coverUrl: coverUrl)
                    picked?(coverUrl)
                } else {
                    try await api.chooseCover(bookId: bookId, coverUrl: coverUrl)
                    // A photo they uploaded earlier may no longer be used.
                    try? await api.removeUnusedCovers()
                }
            } catch {
                // Not saved: the reload below puts the shelf back as the server has it.
            }
            await reload()
        }
    }
}

extension LibraryStore {
    /// The cover inside the book's EPUB or comic on this phone, for the picker.
    func fileCover(for entry: ShelfEntry) -> CoverPickerSheet.FileCover? {
        guard let file = readable(for: entry.id), let image = coverImage(for: file) else { return nil }
        return CoverPickerSheet.FileCover(image: image, isDefault: file.isDefaultCover(for: entry),
                                          hasStandard: entry.book.coverUrl != nil) { [weak self] isDefault in
            self?.update(file.id) { $0.keepsShelfCover = isDefault ? nil : true }
        }
    }
}
