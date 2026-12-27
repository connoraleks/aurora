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
        case .here(.loan), .away(.loan): return places.lending.loan(book).map { ("Borrowed from \($0.ownerName) until \(Timestamp.short($0.dueAt))", "clock") }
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
        case .iCloud(.inCloudOnly), .iCloud(.failed), .away, .failed:
            Button("Download", systemImage: "arrow.down.circle") { Task { _ = try? await places.ready(book.id) } }
        case .arriving:
            Button("Stop downloading", systemImage: "stop.circle") { if let ref = book.sourceKey { places.stop(ref) } }
        case .here(.loan):
            EmptyView()
        case .iCloud(.inCloud), .here:
            Button("Remove download", systemImage: "arrow.down.circle.dotted") { places.removeDownload(book) }
        case .iCloud(.onlyHere):
            Button("Keep in iCloud", systemImage: "icloud.and.arrow.up") { places.cloud.keep(book) }
        case .iCloud(.downloading), .iCloud(.uploading), .iCloud(.noRoom), nil:
            EmptyView()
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
        NavigationStack {
            ScrollView {
                VStack(spacing: 18) {
                    BookCoverView(title: book.title, author: book.authors.first, image: cover, width: 150)
                        .accessibilityHidden(true)
                    Text(book.title)
                        .font(Theme.display(24))
                        .foregroundStyle(Theme.ink)
                        .multilineTextAlignment(.center)
                    if let problem { stopped(problem) } else { coming }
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

/// A file that stays closed: a borrowed book that went back, or the reader's own while clubmates
/// have every copy of it.
struct HeldBookView: View {
    let book: LocalBook
    let hold: BookLending.Hold
    let cover: UIImage?
    let api: AuroraAPI?

    @State private var asking: UUID?
    @State private var error: String?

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
                    Text(words)
                        .font(.subheadline)
                        .foregroundStyle(Theme.inkMuted)
                        .multilineTextAlignment(.center)
                        .fixedSize(horizontal: false, vertical: true)
                    if case .lentOut(let borrowers) = hold { list(borrowers) }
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
            .errorAlert($error)
        }
        .sheetClose()
        .followsAppTheme()
        .task { await BookPlaces.shared.lendingChanged() }
    }

    private var words: String {
        switch hold {
        case .returned: "This book went back to its owner. Your place and notes are saved. To go on reading, borrow it again in your club's library."
        case .lentOut(let borrowers) where borrowers.count == 1: "\(borrowers[0].name) has your copy, so it's closed here until it's back."
        case .lentOut: "Your copies are all lent out, so it's closed here until one is back."
        }
    }

    private func list(_ borrowers: [BookLending.Borrower]) -> some View {
        VStack(spacing: 0) {
            ForEach(borrowers) { borrower in
                BorrowerRow(borrower: borrower, isAsking: asking == borrower.id) { askBack(borrower.id) }
                if borrower.id != borrowers.last?.id { RowDivider() }
            }
        }
        .glassPanel(padding: 14)
    }

    private func askBack(_ loan: UUID) {
        guard let api else { return }
        asking = loan
        Task {
            await perform($error) { try await api.askBack(loan: loan) }
            await BookPlaces.shared.lendingChanged()
            asking = nil
        }
    }
}

/// Somebody who has one of the reader's copies, and asking for it back.
struct BorrowerRow: View {
    let borrower: BookLending.Borrower
    let isAsking: Bool
    let askBack: () -> Void
    @Environment(\.dynamicTypeSize) private var typeSize

    init(borrower: BookLending.Borrower, isAsking: Bool, askBack: @escaping () -> Void) {
        self.borrower = borrower
        self.isAsking = isAsking
        self.askBack = askBack
    }

    var body: some View {
        let layout = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: 8)) : AnyLayout(HStackLayout(spacing: 12))
        layout {
            VStack(alignment: .leading, spacing: 2) {
                Text(borrower.name).font(.subheadline.weight(.semibold)).foregroundStyle(Theme.ink)
                Text(borrower.text).font(.caption).foregroundStyle(Theme.inkMuted)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            if !borrower.isRecalled {
                Button(isAsking ? "Asking…" : "Ask for it back", action: askBack)
                    .buttonStyle(.smallPill)
                    .disabled(isAsking)
                    .accessibilityLabel("Ask \(borrower.name) for it back")
            }
        }
        .padding(.vertical, 10)
    }
}
