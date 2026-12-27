import SwiftUI

/// Opens a file from the phone in the right reader: comics in the comic reader, EPUBs in
/// the book reader, audiobooks in the player (which starts playing). A comic can hand over
/// to the next issue of its series without closing the reader.
struct OpenBookView: View {
    let library: LibraryStore
    let sessions: SessionLog
    let api: AuroraAPI?
    @State private var book: LocalBook

    init(book: LocalBook, library: LibraryStore, sessions: SessionLog, api: AuroraAPI?) {
        // As it is now: the list it was tapped in may not know yet that its file arrived.
        _book = State(initialValue: library.book(id: book.id) ?? book)
        self.library = library
        self.sessions = sessions
        self.api = api
    }

    var body: some View {
        Group {
            if let hold = BookPlaces.shared.lending.hold(book) {
                // Borrowed and its time is up, or the reader's own while their copies are all out.
                HeldBookView(book: book, hold: hold, cover: library.coverImage(for: book), api: api)
            } else if book.isAway {
                // Its file is in the reader's iCloud, or another of their places. Every way to open a
                // book comes through here.
                BookDownloadView(book: book, cover: library.coverImage(for: book)) { book = $0 }
                    .id(book.id)
            } else if book.isAudio {
                // The player lands its own finish moment (the book can end with this closed).
                AudiobookPlayerView(book: book, api: api, startsPlaying: true)
            } else if book.isComic {
                ComicReaderView(book: book, library: library, sessions: sessions, api: api) { next in
                    book = library.book(id: next.id) ?? next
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
        .onDisappear {
            CloudLibrary.shared.openBook = nil
            BookPlaces.shared.lending.tidy()
        }
        .closesForIncomingFile()
    }
}
