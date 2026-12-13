import SwiftUI

/// Opens a file from the phone in the right reader: comics in the comic reader, EPUBs in
/// the book reader.
struct OpenBookView: View {
    let book: LocalBook
    let library: LibraryStore
    let sessions: SessionLog
    let api: AuroraAPI?

    var body: some View {
        if book.isComic {
            ComicReaderView(book: book, library: library, sessions: sessions, api: api)
        } else {
            ReaderView(book: book, library: library, sessions: sessions, api: api)
        }
    }
}
