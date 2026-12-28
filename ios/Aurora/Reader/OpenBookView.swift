import SwiftUI

/// Opens a file from the phone in the right reader: comics in the comic reader, EPUBs in
/// the book reader, audiobooks in the player (which starts playing). A comic can hand over
/// to the next issue of its series without closing the reader.
struct OpenBookView: View {
    let library: LibraryStore
    let sessions: SessionLog
    let api: AuroraAPI?
    @State private var book: LocalBook
    /// The copy it needs, for a clubmate's book or one of the reader's own that they share.
    @State private var copy: OpenCopy?

    init(book: LocalBook, library: LibraryStore, sessions: SessionLog, api: AuroraAPI?) {
        // As it is now: the list it was tapped in may not know yet that its file arrived.
        let book = library.book(id: book.id) ?? book
        _book = State(initialValue: book)
        _copy = State(initialValue: BookPlaces.shared.lending.copy(for: book))
        self.library = library
        self.sessions = sessions
        self.api = api
    }

    var body: some View {
        Group {
            if let copy, case .closed(let why) = copy.phase {
                // Somebody else has it, or its days are over.
                HeldBookView(book: book, why: why, owner: copy.owner, cover: library.coverImage(for: book), api: api) {
                    BookPlaces.shared.lending.tidy()
                    show(library.book(id: book.id) ?? book)
                }
            } else if let copy, copy.isWaiting {
                BorrowedOpeningView(book: book, copy: copy, cover: library.coverImage(for: book))
            } else if book.isAway, !book.isBorrowed {
                // Its file is in the reader's iCloud, or another of their places. Every way to open a
                // book comes through here.
                BookDownloadView(book: book, cover: library.coverImage(for: book)) { show($0) }
                    .id(book.id)
            } else if book.isAudio {
                // The player lands its own finish moment (the book can end with this closed).
                AudiobookPlayerView(book: book, api: api, startsPlaying: true)
            } else if book.isComic {
                ComicReaderView(book: book, library: library, sessions: sessions, api: api) { next in
                    show(library.book(id: next.id) ?? next)
                }
                // A new reader, with its own state, for each comic.
                .id(book.id)
            } else {
                ReaderView(book: book, library: library, sessions: sessions, api: api)
            }
        }
        // A book finished on its last page: the finish moment lands once the reader is closed.
        .onDisappear { FinishMoment.shared.readerClosed() }
        .onChange(of: book.id, initial: true) { _, id in
            CloudLibrary.shared.openBook = id
            ListeningOn.shared.willOpen(id)
        }
        .onAppear { copy?.claim(.reader) }
        .onDisappear {
            CloudLibrary.shared.openBook = nil
            copy?.release(.reader)
            BookPlaces.shared.lending.tidy()
        }
        .closesForIncomingFile()
    }

    /// Opens a book here: this one again, or the next of its series.
    private func show(_ next: LocalBook) {
        let needed = BookPlaces.shared.lending.copy(for: next)
        if needed !== copy { copy?.release(.reader) }
        needed?.claim(.reader)
        copy = needed
        book = next
    }
}
