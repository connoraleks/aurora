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
    /// Called after the sheet closes, to reload in the background.
    let onChosen: () async -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var options: [CoverOption]?
    @State private var custom = false
    @State private var saving: String?
    @State private var error: String?

    private let columns = [GridItem(.adaptive(minimum: 96), spacing: 14)]

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    Text(club.map { "What \($0.name) shows for \(title). It follows the owner's cover art until you pick one." }
                        ?? "Show off the edition you own. Your pick appears in your library, on your profile and in what friends see you reading.")
                        .font(.footnote)
                        .foregroundStyle(Theme.inkMuted)
                    if custom || club != nil {
                        Button(club == nil ? "Go back to the standard cover" : "Follow the owner's cover art") { save(nil) }
                            .font(.footnote.weight(.semibold))
                            .foregroundStyle(Theme.accent)
                            .disabled(saving != nil)
                    }
                    if let options {
                        if options.isEmpty {
                            Text("Open Library doesn't list other editions of this book with covers.")
                                .font(.subheadline)
                                .foregroundStyle(Theme.inkMuted)
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 40)
                        } else {
                            LazyVGrid(columns: columns, alignment: .leading, spacing: 18) {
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
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
            }
            .task { await load() }
        }
    }

    private func tile(_ option: CoverOption) -> some View {
        let isCurrent = club.map { $0.currentUrl == option.coverUrl } ?? (option.current == true)
        return Button {
            save(option.coverUrl)
        } label: {
            VStack(alignment: .leading, spacing: 6) {
                // The 2:3 frame first, the art laid over it, so wide scans can't widen the tile.
                Color.clear
                    .aspectRatio(2 / 3, contentMode: .fit)
                    .overlay {
                        AsyncImage(url: option.thumbnailURL) { image in
                            image.resizable().scaledToFill()
                        } placeholder: {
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

    private func save(_ coverUrl: String?) {
        saving = coverUrl ?? "standard"
        error = nil
        Task {
            // Fetch the full-size art while saving, so the shelf draws it the moment it shows.
            if let url = coverUrl.flatMap(URL.init(string:)) {
                Task { _ = await CoverImages.image(for: url, maxPixels: CoverImages.maxPixels(forWidth: nil)) }
            }
            do {
                if let club {
                    try await api.chooseClubCover(clubBookId: club.clubBookId, coverUrl: coverUrl)
                } else {
                    try await api.chooseCover(bookId: bookId, coverUrl: coverUrl)
                }
                onPicked?(coverUrl)
                dismiss()
                let reload = onChosen
                Task { await reload() }
            } catch {
                self.error = "Couldn't save your cover art. Try again."
            }
            saving = nil
        }
    }
}
