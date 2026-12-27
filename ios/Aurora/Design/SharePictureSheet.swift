import PassKit
import Photos
import SwiftUI
import UniformTypeIdentifiers

/// A picture to share, drawn by the website: a quote (QuoteCardSheet) or a reading moment
/// (ShareCardSheet). Square or tall, Night or Paper, remembered between pictures (but for one
/// that has a look of its own to open in); this shows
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
    /// Something the reader can change that isn't on the picture, under the buttons.
    var extra: AnyView? = nil
    /// A sticker: one shape cut out of its background, to go over the reader's own photo. It
    /// starts on Paper, shows on a plain backing, and can be copied to paste into a story.
    var isCutOut = false
    /// The look this picture opens in, when it isn't the one last used for the others.
    var startLook: QuoteCard.Look? = nil
    /// The link on its own, to send without the picture (the library card, a club's vote). Last on
    /// the sheet, and there even when the picture can't be drawn.
    var plainLink: ShareCard.PlainLink? = nil
    let draw: (QuoteCard.Shape, QuoteCard.Look) async throws -> Data
    @Environment(\.dismiss) private var dismiss
    @AppStorage("quoteCard.shape") private var shapeName = QuoteCard.Shape.square.rawValue
    @AppStorage("quoteCard.look") private var lookName = QuoteCard.Look.night.rawValue
    /// What was picked here for a picture with a look of its own; nil until then.
    @State private var ownLook: String?
    @State private var copied = false
    @State private var image: UIImage?
    @State private var file: URL?
    @State private var drawnData: Data?
    @State private var saving = PhotoSave.idle
    @State private var isDrawing = false
    @State private var error: String?

    private var shape: QuoteCard.Shape { QuoteCard.Shape(rawValue: shapeName) ?? .square }
    private var lookChoice: Binding<String> {
        // A cut-out opens in Paper, which stands out on most photos, whatever other pictures wear.
        guard let start = startLook ?? (isCutOut ? .paper : nil) else { return $lookName }
        return Binding(get: { ownLook ?? start.rawValue }, set: { ownLook = $0 })
    }
    private var look: QuoteCard.Look { QuoteCard.Look(rawValue: lookChoice.wrappedValue) ?? .night }
    /// Wide over tall: the picture's own when it has one shape, else the shape picked.
    private var aspect: CGFloat {
        guard isCutOut else { return shape.aspect }
        guard let image, image.size.height > 0 else { return 0.6 }
        return image.size.width / image.size.height
    }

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
                    if !isCutOut {
                        Picker("Shape", selection: $shapeName) {
                            ForEach(QuoteCard.Shape.allCases) { Text($0.label).tag($0.rawValue) }
                        }
                        .pickerStyle(.segmented)
                    }
                    Picker("Look", selection: lookChoice) {
                        ForEach(QuoteCard.Look.allCases) { Text($0.label).tag($0.rawValue) }
                    }
                    .pickerStyle(.segmented)
                    if let options { options }
                    // The last picture's buttons stay in place, off, while the next one is drawn, so
                    // changing a switch doesn't move the page.
                    if let file {
                        if isCutOut {
                            Button(action: copy) {
                                Label(copied ? "Copied" : "Copy", systemImage: copied ? "checkmark" : "doc.on.doc").frame(maxWidth: .infinity)
                            }
                            .buttonStyle(.pillWide)
                            .disabled(isDrawing)
                        }
                        ShareLink(item: file, message: link.map { Text($0.absoluteString) }) {
                            Label("Share", systemImage: "square.and.arrow.up").frame(maxWidth: .infinity)
                        }
                        .buttonStyle(PillButtonStyle(kind: isCutOut ? .secondary : .primary, fullWidth: true))
                        .disabled(isDrawing)
                        Button { Task { await saveToPhotos() } } label: {
                            Label(saving.label, systemImage: saving.symbol).frame(maxWidth: .infinity)
                        }
                        .buttonStyle(.pillSecondaryWide)
                        .disabled(isDrawing || saving == .saving || saving == .saved)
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
                    if let extra { extra.glassPanel() }
                    if let plainLink {
                        VStack(alignment: .leading, spacing: 10) {
                            Text(plainLink.prompt).font(.subheadline).foregroundStyle(Theme.inkMuted)
                            ShareLink(item: plainLink.url) {
                                Label(plainLink.label, systemImage: "link").frame(maxWidth: .infinity)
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
            .sheetCloseToolbarItem(.trailing)
            .task(id: Choice(shape: shapeName, look: lookChoice.wrappedValue, options: optionsKey)) { await render() }
        }
        .sheetClose("Done")
        .presentationDetents([.large])
    }

    @ViewBuilder
    private var preview: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 18, style: .continuous).fill(isCutOut ? Theme.accentSoft : Theme.surfaceSunken)
            if let image {
                Image(uiImage: image)
                    .resizable()
                    .scaledToFit()
                    .clipShape(RoundedRectangle(cornerRadius: isCutOut ? 0 : 18, style: .continuous))
                    .padding(isCutOut ? 16 : 0)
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
        // The line goes on before the height limit: a tall picture is narrower than the sheet.
        .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).stroke(Theme.line))
        .aspectRatio(aspect, contentMode: .fit)
        .frame(maxHeight: 440)
    }

    private func render() async {
        error = nil
        saving = .idle
        copied = false
        if let reason = problem(shape) {
            image = nil
            file = nil
            drawnData = nil
            isDrawing = false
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
            file = nil
            drawnData = nil
            self.error = (error as? SocialError)?.errorDescription ?? "The picture couldn't be drawn. Check your connection and try again."
        }
    }

    /// Puts the PNG itself on the clipboard, see-through parts and all, to paste over a photo.
    private func copy() {
        guard let data = drawnData else { return }
        UIPasteboard.general.setData(data, forPasteboardType: UTType.png.identifier)
        copied = true
        UIAccessibility.post(notification: .announcement, argument: "Copied")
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

/// A reading moment as a picture: a finished book, a streak, a club's pick, a year in books,
/// today's bookmark, a stack of finishes, a top shelf.
struct ShareCardSheet: View {
    let api: AuroraAPI
    let request: ShareCard.Request

    var body: some View {
        SharePictureSheet(
            title: "Share as picture",
            footnote: request.footnote,
            fileName: request.fileName,
            accessibilityLabel: request.accessibilityLabel,
            link: request.link,
            isCutOut: request.isCutOut,
            plainLink: request.plainLink
        ) { shape, look in
            try await api.shareCard(request, shape: shape, look: look)
        }
    }
}

/// Your library card: one picture of your page to share. It names its reader, so the switch to
/// leave the name off sits right on it. Its back is a checkout card with your latest finishes
/// stamped in. Your page's plain link is shared from here too. The website draws it in your
/// theme's colors, and it opens in Night or Paper, whichever your app is in.
struct LibraryCardSheet: View {
    let api: AuroraAPI
    let username: String
    @State var side = CheckoutCard.Side.front
    @State private var named = true
    /// Whether anyone can open the page the card points to; nil until it's read.
    @State private var publicPage: PublicPageChoice?
    /// Whether this device can hold the card in Apple Wallet, and the website can make one.
    @State private var walletOffered = false
    /// Night or Paper as picked for the app: on a page in a color of your own, the sheet's own
    /// scheme says only whether that color is light or dark.
    private let appScheme = SchemeOnCard()

    var body: some View {
        let request = ShareCard.Request(side == .back ? .checkoutCard(username: username, named: named) : .libraryCard(username: username, named: named))
        SharePictureSheet(
            title: "Library card",
            footnote: request.footnote,
            fileName: request.fileName,
            accessibilityLabel: request.accessibilityLabel,
            link: request.link,
            options: AnyView(VStack(spacing: 14) {
                Picker(CheckoutCard.sides, selection: $side) {
                    ForEach(CheckoutCard.Side.allCases) { Text($0.label).tag($0) }
                }
                .pickerStyle(.segmented)
                Toggle("Show my name", isOn: $named).tint(Theme.accent).frame(minHeight: 44)
            }),
            optionsKey: "\(side.rawValue) \(named ? "named" : "nameless")",
            // The card with your name has your page's address on it: without this, it leads to a
            // sign-in. It stays when the name is off, so the switch above doesn't move the sheet.
            extra: publicPage != nil || walletOffered ? AnyView(VStack(spacing: 14) {
                if let choice = publicPage {
                    PublicPageToggle(
                        api: api,
                        isOn: Binding(get: { publicPage?.isOn ?? false }, set: { publicPage?.isOn = $0 }),
                        shelfVisibility: choice.shelfVisibility
                    )
                }
                // The card in Wallet always carries your name and your page, as its note says.
                if walletOffered { WalletCardButton(api: api) }
            }) : nil,
            startLook: appScheme.value == .light ? .paper : .night,
            plainLink: ShareCard.profilePlainLink(username: username)
        ) { shape, look in
            try await api.shareCard(request, shape: shape, look: look)
        }
        .task { publicPage = try? await api.publicPageChoice() }
        .task { walletOffered = PKAddPassesViewController.canAddPasses() ? await api.walletCardOffered() : false }
    }
}

/// How well your ratings match a friend's, as a picture. It names nobody unless you switch
/// both your first names on.
struct ReadingMatchSheet: View {
    let api: AuroraAPI
    let friendId: UUID
    @State private var named = false

    var body: some View {
        let request = ShareCard.Request(.readingMatch(friendId: friendId, named: named))
        SharePictureSheet(
            title: ReadingMatch.label,
            footnote: request.footnote,
            fileName: request.fileName,
            accessibilityLabel: request.accessibilityLabel,
            link: request.link,
            options: AnyView(Toggle(ReadingMatch.names, isOn: $named).tint(Theme.accent).frame(minHeight: 44)),
            optionsKey: named ? "named" : "nameless"
        ) { shape, look in
            try await api.shareCard(request, shape: shape, look: look)
        }
    }
}
