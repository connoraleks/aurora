import SwiftUI

// One book's file, wherever it is kept: the words on its row, what its menu offers, and the page
// that brings it here. `BookPlaces.mark` says which.

/// Where a book's file is, in a few words. Nothing when it's simply here.
struct BookMarkLabel: View {
    let book: LocalBook
    private let places = BookPlaces.shared

    init(book: LocalBook) { self.book = book }

    var body: some View {
        if let (words, symbol) = said {
            Label(words, systemImage: symbol)
                .font(.caption)
                .foregroundStyle(Theme.inkMuted)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private var said: (String, String)? {
        let mark = places.mark(for: book)
        switch mark {
        case .here(.loan): return places.lending.offline(book).map { ("Yours until \(Timestamp.short($0.until))", "clock") }
        case .away(.loan): return ("Opens from \(book.lentBy.map { "\($0)'s" } ?? "a clubmate's") computer", PlaceKind.computer.symbol)
        case .failed(.loan): return ("Couldn't be saved. Try again from its menu.", "exclamationmark.circle")
        default: return Self.said(mark)
        }
    }

    private static func said(_ mark: BookPlaces.Mark?) -> (String, String)? {
        switch mark {
        case nil, .here, .iCloud(.inCloud): nil
        case .iCloud(.inCloudOnly): (PlaceKind.iCloud.within, "icloud.and.arrow.down")
        case .iCloud(.failed): ("Couldn't download. Open it to try again.", "exclamationmark.icloud")
        case .iCloud(.downloading(let part)): (downloading(part), "icloud.and.arrow.down")
        case .iCloud(.uploading): ("Waiting to go to your iCloud", "icloud.and.arrow.up")
        case .iCloud(.onlyHere): ("Only on this \(DeviceName.casual)", DeviceName.symbol)
        case .iCloud(.noRoom): ("Your iCloud storage is full", "exclamationmark.icloud")
        case .away(let kind): (kind.within, "arrow.down.circle")
        case .arriving(_, let part): (downloading(part), "arrow.down.circle")
        case .failed: ("Couldn't download. Open it to try again.", "exclamationmark.circle")
        }
    }

    static func downloading(_ part: Double?) -> String {
        part.map { "Downloading, \(Percent.text($0 * 100))" } ?? "Downloading…"
    }
}

/// What can be done with a book's file, for `PhoneBookMenu`.
struct BookFileMenuItems: View {
    let book: LocalBook
    private let places = BookPlaces.shared

    init(book: LocalBook) { self.book = book }

    var body: some View {
        switch places.mark(for: book) {
        case .away(.loan), .failed(.loan):
            // Only with its owner's yes. Without one it is read from their computer.
            if places.lending.offline(book) != nil { download("Save it here") }
        case .iCloud(.inCloudOnly), .iCloud(.failed), .away, .failed:
            download("Download")
        case .arriving:
            Button("Stop downloading", systemImage: "stop.circle") { if let ref = book.sourceKey { places.stop(ref) } }
        case .here(.loan):
            Button("Return it now", systemImage: "arrow.uturn.backward") {
                if let file = book.borrowedFile { Task { await places.lending.giveBack(file) } }
            }
        case .iCloud(.inCloud), .here:
            Button("Remove download", systemImage: "arrow.down.circle.dotted") { places.removeDownload(book) }
        case .iCloud(.onlyHere):
            Button("Keep in iCloud", systemImage: "icloud.and.arrow.up") { places.cloud.keep(book) }
        case .iCloud(.downloading), .iCloud(.uploading), .iCloud(.noRoom), nil:
            EmptyView()
        }
    }

    private func download(_ words: String) -> some View {
        Button(words, systemImage: "arrow.down.circle") { Task { _ = try? await places.ready(book.id) } }
    }
}

/// A book that can't be read just yet: its cover and title, and what it is waiting for.
private struct WaitingBookPage<Content: View>: View {
    let book: LocalBook
    let cover: UIImage?
    @ViewBuilder let content: Content

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 18) {
                    BookCoverView(title: book.title, author: book.authors.first, image: cover, width: 150)
                        .accessibilityHidden(true)
                    Text(book.title)
                        .font(Theme.display(24))
                        .foregroundStyle(Theme.ink)
                        .multilineTextAlignment(.center)
                    content
                }
                .frame(maxWidth: 420)
                .frame(maxWidth: .infinity)
                .padding(.horizontal, 24)
                .padding(.vertical, 48)
            }
            .scrollContentBackground(.hidden)
            .ambientBackground()
            .navigationBarTitleDisplayMode(.inline)
            .sheetCloseToolbarItem()
        }
    }
}

/// Opening a book that isn't here yet: it comes down first, then opens by itself. Closing stops an
/// ebook coming from iCloud; one from another place, which can be a long audiobook, keeps coming.
struct BookDownloadView: View {
    let book: LocalBook
    let cover: UIImage?
    let onReady: (LocalBook) -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var problem: String?
    @State private var attempt = 0
    private let places = BookPlaces.shared

    init(book: LocalBook, cover: UIImage?, onReady: @escaping (LocalBook) -> Void) {
        self.book = book
        self.cover = cover
        self.onReady = onReady
    }

    private var kind: PlaceKind { book.home?.kind ?? .iCloud }

    private var part: Double? {
        switch places.mark(for: book) {
        case .iCloud(.downloading(let part)), .arriving(_, let part): part
        default: nil
        }
    }

    var body: some View {
        WaitingBookPage(book: book, cover: cover) {
            if let problem { stopped(problem) } else { coming }
        }
        .sheetClose(kind == .iCloud ? "Cancel" : "Close")
        .followsAppTheme()
        .task(id: attempt) {
            do {
                let ready = try await places.ready(book.id)
                if !Task.isCancelled { onReady(ready) }
            } catch is CancellationError {
                // Stopped, here or on its place's page.
                if !Task.isCancelled { dismiss() }
            } catch {
                if !Task.isCancelled { problem = ErrorText.reason(error) }
            }
        }
    }

    @ViewBuilder
    private var coming: some View {
        if let part {
            AuroraProgressBar(fraction: part).frame(maxWidth: 220)
        } else {
            ProgressView()
        }
        VStack(spacing: 6) {
            Text("Downloading from \(kind.yours)…")
                .font(.subheadline)
                .foregroundStyle(Theme.inkMuted)
            if kind != .iCloud {
                Text("You can close this. It keeps downloading, and waits in your library.")
                    .font(.footnote)
                    .foregroundStyle(Theme.inkFaint)
            }
        }
        .multilineTextAlignment(.center)
        if kind != .iCloud, let ref = book.sourceKey {
            Button("Stop") { places.stop(ref) }
                .buttonStyle(.pillSecondary)
                .accessibilityHint("Stops this download")
        }
    }

    @ViewBuilder
    private func stopped(_ problem: String) -> some View {
        VStack(spacing: 6) {
            Text(problem)
                .foregroundStyle(Theme.inkMuted)
            if book.percent > 0 {
                Text("Your place in it is safe.")
                    .font(.footnote)
                    .foregroundStyle(Theme.inkFaint)
            }
        }
        .multilineTextAlignment(.center)
        Button("Try again") {
            self.problem = nil
            attempt += 1
        }
        .buttonStyle(.pill)
    }
}

/// A clubmate's book on its way to being open. Nothing of it is saved here.
struct BorrowedOpeningView: View {
    let book: LocalBook
    let copy: OpenCopy
    let cover: UIImage?

    var body: some View {
        WaitingBookPage(book: book, cover: cover) {
            if case .opening(let part?) = copy.phase {
                AuroraProgressBar(fraction: part).frame(maxWidth: 220)
            } else {
                ProgressView()
            }
            Text(copy.kind.isMine ? "Checking for a free copy…" : "Opening from \(copy.owner.map { "\($0)'s" } ?? "its owner's") computer…")
                .font(.subheadline)
                .foregroundStyle(Theme.inkMuted)
                .multilineTextAlignment(.center)
        }
        .sheetClose()
        .followsAppTheme()
    }
}

/// A book that stays closed: a clubmate's that somebody else has now, or the reader's own while
/// their copies are out.
struct HeldBookView: View {
    let book: LocalBook
    let why: BookLending.Closed
    let owner: String?
    let cover: UIImage?
    let api: AuroraAPI?
    let again: () -> Void

    @State private var asking: UUID?
    @State private var asked: Set<UUID> = []
    @State private var error: String?

    /// The clubmates with one of the reader's own copies offline: those can be asked for it back.
    private var readers: [BookLending.Reader] {
        guard !book.isBorrowed, case .why(_, let readers) = why else { return [] }
        return readers.filter { $0.userId != nil && $0.offlineUntil != nil }
    }

    /// Not when it isn't shared with them any more: trying again changes nothing.
    private var canTry: Bool {
        switch why {
        case .why(.notShared, _), .why(.notAllowed, _): false
        default: true
        }
    }

    var body: some View {
        WaitingBookPage(book: book, cover: cover) {
            Text(BookLending.closedText(why, owner: owner))
                .font(.subheadline)
                .foregroundStyle(Theme.inkMuted)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
            if canTry { Button("Try again", action: again).buttonStyle(.pill) }
            if !readers.isEmpty {
                VStack(spacing: 0) {
                    ForEach(readers, id: \.self) { reader in
                        FileReaderRow(reader: reader, me: nil, isAsking: asking == reader.userId, isAsked: reader.userId.map(asked.contains) ?? false) { askBack(reader) }
                        if reader != readers.last { RowDivider() }
                    }
                }
                .glassPanel(padding: 14)
            }
        }
        .errorAlert($error)
        .sheetClose()
        .followsAppTheme()
    }

    private func askBack(_ reader: BookLending.Reader) {
        guard let api, let id = reader.userId, let file = BookLending.lent(book, BookPlaces.shared.lending.mine)?.fileId else { return }
        asking = id
        Task {
            await perform($error) {
                try await api.askBack(file, from: id)
                asked.insert(id)
            }
            asking = nil
        }
    }
}

/// Somebody who has one of the copies. Its owner can ask for it back when it is offline.
struct FileReaderRow: View {
    let reader: BookLending.Reader
    let me: UUID?
    let isAsking: Bool
    let isAsked: Bool
    /// Nil when it isn't the reader's own to ask for.
    let askBack: (() -> Void)?
    @Environment(\.dynamicTypeSize) private var typeSize

    init(reader: BookLending.Reader, me: UUID?, isAsking: Bool = false, isAsked: Bool = false, askBack: (() -> Void)? = nil) {
        self.reader = reader
        self.me = me
        self.isAsking = isAsking
        self.isAsked = isAsked
        self.askBack = askBack
    }

    var body: some View {
        let layout = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: 8)) : AnyLayout(HStackLayout(spacing: 12))
        layout {
            Text(BookLending.readerText(reader, me: me))
                .font(.subheadline)
                .foregroundStyle(Theme.ink)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
            if let askBack, reader.userId != nil, reader.offlineUntil != nil, !reader.isWanted {
                Button(isAsked ? "Asked" : isAsking ? "Asking…" : "Ask for it back", action: askBack)
                    .buttonStyle(.smallPill)
                    .disabled(isAsking || isAsked)
                    .accessibilityLabel(isAsked ? "Asked \(reader.name ?? "them")" : "Ask \(reader.name ?? "them") for it back")
            }
        }
        .padding(.vertical, 8)
    }
}
