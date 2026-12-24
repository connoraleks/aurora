import Photos
import SwiftUI

/// A picture to share, drawn by the website: a quote (QuoteCardSheet) or a reading moment
/// (ShareCardSheet). Square or tall, Night or Paper, remembered between pictures; this shows
/// the picture, hands it to the share sheet as a PNG file, and saves it straight to Photos.
struct SharePictureSheet: View {
    let title: String
    let footnote: String
    let fileName: String
    let accessibilityLabel: String
    /// Why a shape can't be drawn, known before asking (a quote too long for a square).
    var problem: (QuoteCard.Shape) -> String? = { _ in nil }
    /// A page sent along with the picture, so chats show a link people can tap.
    var link: URL? = nil
    /// A choice of the picture's own (a switch for what it shows), under the shape and look,
    /// and what it is set to: the picture is drawn again when that changes.
    var options: AnyView? = nil
    var optionsKey = ""
    /// Your page's plain link, to send without the picture (the library card). Last on the
    /// sheet, and there even when the picture can't be drawn.
    var pageLink: URL? = nil
    let draw: (QuoteCard.Shape, QuoteCard.Look) async throws -> Data
    @Environment(\.dismiss) private var dismiss
    @AppStorage("quoteCard.shape") private var shapeName = QuoteCard.Shape.square.rawValue
    @AppStorage("quoteCard.look") private var lookName = QuoteCard.Look.night.rawValue
    @State private var image: UIImage?
    @State private var file: URL?
    @State private var drawnData: Data?
    @State private var saving = PhotoSave.idle
    @State private var isDrawing = false
    @State private var error: String?

    private var shape: QuoteCard.Shape { QuoteCard.Shape(rawValue: shapeName) ?? .square }
    private var look: QuoteCard.Look { QuoteCard.Look(rawValue: lookName) ?? .night }

    private struct Choice: Hashable {
        let shape: String
        let look: String
        let options: String
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 18) {
                    preview
                    Picker("Shape", selection: $shapeName) {
                        ForEach(QuoteCard.Shape.allCases) { Text($0.label).tag($0.rawValue) }
                    }
                    .pickerStyle(.segmented)
                    Picker("Look", selection: $lookName) {
                        ForEach(QuoteCard.Look.allCases) { Text($0.label).tag($0.rawValue) }
                    }
                    .pickerStyle(.segmented)
                    if let options { options }
                    if let file {
                        ShareLink(item: file, message: link.map { Text($0.absoluteString) }) {
                            Label("Share", systemImage: "square.and.arrow.up").frame(maxWidth: .infinity)
                        }
                        .buttonStyle(.pillWide)
                        Button { Task { await saveToPhotos() } } label: {
                            Label(saving.label, systemImage: saving.symbol).frame(maxWidth: .infinity)
                        }
                        .buttonStyle(.pillSecondaryWide)
                        .disabled(saving == .saving || saving == .saved)
                        if case .failed(let reason) = saving {
                            Text(reason)
                                .font(.footnote)
                                .foregroundStyle(Theme.inkMuted)
                                .frame(maxWidth: .infinity, alignment: .leading)
                        }
                    }
                    Text(footnote)
                        .font(.footnote)
                        .foregroundStyle(Theme.inkFaint)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    if let pageLink {
                        VStack(alignment: .leading, spacing: 10) {
                            Text(ShareCard.profileLinkPrompt).font(.subheadline).foregroundStyle(Theme.inkMuted)
                            ShareLink(item: pageLink) {
                                Label(ShareCard.profileLinkLabel, systemImage: "link").frame(maxWidth: .infinity)
                            }
                            .buttonStyle(.pillSecondaryWide)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                    }
                }
                .padding(20)
                .readableColumn(520)
            }
            .ambientBackground()
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
            .sheetCloseToolbarItem(placement: .confirmationAction)
            .task(id: Choice(shape: shapeName, look: lookName, options: optionsKey)) { await render() }
        }
        .sheetClose("Done")
        .presentationDetents([.large])
    }

    @ViewBuilder
    private var preview: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 18, style: .continuous).fill(Theme.surfaceSunken)
            if let image {
                Image(uiImage: image)
                    .resizable()
                    .scaledToFit()
                    .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
                    .opacity(isDrawing ? 0.5 : 1)
                    .accessibilityLabel(accessibilityLabel)
            }
            if isDrawing { ProgressView() }
            if let error {
                Text(error)
                    .font(.footnote)
                    .foregroundStyle(Theme.inkMuted)
                    .multilineTextAlignment(.center)
                    .padding(20)
            }
        }
        .aspectRatio(shape.aspect, contentMode: .fit)
        .frame(maxHeight: 440)
        .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).stroke(Theme.line))
    }

    private func render() async {
        error = nil
        file = nil
        drawnData = nil
        saving = .idle
        if let reason = problem(shape) {
            image = nil
            error = reason
            return
        }
        isDrawing = true
        do {
            let data = try await draw(shape, look)
            try Task.checkCancellation()
            guard let drawn = UIImage(data: data) else { throw SocialError.message("The picture couldn't be drawn. Try again.") }
            // The share sheet is given a file, so apps receive a PNG with a sensible name.
            let folder = FileManager.default.temporaryDirectory.appending(path: "share-pictures", directoryHint: .isDirectory)
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            let url = folder.appending(path: fileName)
            try data.write(to: url, options: .atomic)
            image = drawn
            file = url
            drawnData = data
            isDrawing = false
        } catch is CancellationError {
            // The shape or look changed while this one was being drawn: the next draw owns the spinner.
        } catch {
            guard !Task.isCancelled else { return }
            isDrawing = false
            image = nil
            self.error = (error as? SocialError)?.errorDescription ?? "The picture couldn't be drawn. Check your connection and try again."
        }
    }

    /// Adds the picture to Photos. The share sheet's own "Save Image" works too, but a button of
    /// its own is easier to find (a tester couldn't find a way to save the library card).
    private func saveToPhotos() async {
        guard let data = drawnData else { return }
        saving = .saving
        do {
            try await PhotoSave.add(png: data)
            saving = .saved
            UIAccessibility.post(notification: .announcement, argument: "Saved to Photos")
        } catch {
            saving = .failed((error as? SocialError)?.errorDescription ?? "The picture couldn't be saved. Try again.")
        }
    }
}

/// Saving a share picture to Photos (add-only: Book Worms never reads the photo library).
enum PhotoSave: Equatable {
    case idle, saving, saved
    case failed(String)

    var label: String {
        switch self {
        case .saving: "Saving…"
        case .saved: "Saved to Photos"
        case .idle, .failed: "Save to Photos"
        }
    }

    var symbol: String { self == .saved ? "checkmark" : "square.and.arrow.down" }

    static let deniedMessage = "Book Worms isn't allowed to add to Photos. Turn it on in Settings > Apps > Book Worms > Photos, or use Share > Save Image."

    static func add(png data: Data) async throws {
        let status = await PHPhotoLibrary.requestAuthorization(for: .addOnly)
        guard status == .authorized || status == .limited else { throw SocialError.message(deniedMessage) }
        try await PHPhotoLibrary.shared().performChanges {
            PHAssetCreationRequest.forAsset().addResource(with: .photo, data: data, options: nil)
        }
    }
}

/// A reading moment as a picture: a finished book, a streak, a club's pick, a year in books.
struct ShareCardSheet: View {
    let api: AuroraAPI
    let request: ShareCard.Request

    var body: some View {
        SharePictureSheet(
            title: "Share as picture",
            footnote: request.footnote,
            fileName: request.fileName,
            accessibilityLabel: request.accessibilityLabel,
            link: request.link
        ) { shape, look in
            try await api.shareCard(request, shape: shape, look: look)
        }
    }
}

/// Your library card: one picture of your page to share. It is the one share picture that
/// names its reader, so the switch to leave the name off sits right on it. Your page's plain
/// link is shared from here too.
struct LibraryCardSheet: View {
    let api: AuroraAPI
    let username: String
    @State private var named = true

    var body: some View {
        let request = ShareCard.Request(.libraryCard(username: username, named: named))
        SharePictureSheet(
            title: "Library card",
            footnote: request.footnote,
            fileName: request.fileName,
            accessibilityLabel: request.accessibilityLabel,
            link: request.link,
            options: AnyView(Toggle("Show my name", isOn: $named).tint(Theme.accent).frame(minHeight: 44)),
            optionsKey: named ? "named" : "nameless",
            pageLink: ShareCard.profileLink(username: username)
        ) { shape, look in
            try await api.shareCard(request, shape: shape, look: look)
        }
    }
}
