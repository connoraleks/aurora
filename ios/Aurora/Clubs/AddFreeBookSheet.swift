import SwiftUI

/// "Add a free book" to the club's library (the website's /clubs/[id]/library/add): a search of the
/// books Standard Ebooks and LibriVox have, with a few classics to start from.
struct AddFreeBookSheet: View {
    let model: ClubLibraryModel
    @State private var query = ""
    /// Before anything is typed. Kept, so adding one marks it here instead of swapping the list.
    @State private var classics: [FreeBook] = []
    @State private var found: [FreeBook] = []
    /// The words `found` answers.
    @State private var foundFor: String?
    @State private var searching = false
    @State private var failure: String?
    @State private var added: Set<String> = []
    @State private var saving: Set<String> = []
    @State private var error: String?

    private var typed: String { query.trimmingCharacters(in: .whitespaces) }
    private var isSearch: Bool { typed.count >= 2 }
    private var books: [FreeBook] { isSearch ? found : classics }
    private var nothing: Bool { isSearch && foundFor == typed && found.isEmpty }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    SearchField(prompt: "Title or author", text: $query)
                    if searching, books.isEmpty { ProgressView().frame(maxWidth: .infinity).padding(.top, 20) }
                    if let failure { Text(failure).font(.subheadline).foregroundStyle(Theme.inkMuted) }
                    if nothing { EmptyNote("No free edition found", detail: "Try fewer words, or the original title.") }
                    if !books.isEmpty { list }
                    Text(ClubLibrary.addNote)
                        .font(.footnote)
                        .foregroundStyle(Theme.inkMuted)
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(.horizontal, 4)
                }
                .padding(.horizontal, 20)
                .padding(.top, 8)
                .padding(.bottom, 32)
                .readableColumn()
            }
            .scrollDismissesKeyboard(.interactively)
            .ambientBackground()
            .scrollContentBackground(.hidden)
            .navigationTitle("Add a free book")
            .navigationBarTitleDisplayMode(.inline)
            .sheetCloseToolbarItem(.trailing)
            .errorAlert($error)
        }
        .sheetClose()
        .followsAppTheme()
        .task(id: typed) { await search() }
        .usageNoResults(.book, when: nothing)
    }

    private var list: some View {
        VStack(alignment: .leading, spacing: 4) {
            if !isSearch {
                Text("Try one of these").font(Theme.display(20)).foregroundStyle(Theme.ink)
                    .accessibilityAddTraits(.isHeader)
                    .padding(.bottom, 4)
            }
            DividedRows(books) { row($0) }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .glassPanel()
    }

    private func row(_ book: FreeBook) -> some View {
        let here = book.inLibrary || added.contains(book.id)
        return PickRow(title: book.title, authors: book.authors, coverURL: book.coverUrl, detail: book.editions.text,
                       action: here ? "In the library" : "Add", busy: saving.contains(book.id), tap: here ? nil : { add(book) })
    }

    /// Waits for a pause in the typing. One letter is too little to search with.
    private func search() async {
        failure = nil
        if !isSearch { (found, foundFor) = ([], nil) }
        guard isSearch || classics.isEmpty else {
            searching = false
            return
        }
        searching = true
        let words = isSearch ? typed : ""
        if isSearch { try? await Task.sleep(for: .milliseconds(350)) }
        guard !Task.isCancelled else { return }
        do {
            let books = try await model.api.freeBooks(clubId: model.clubId, query: words)
            guard !Task.isCancelled else { return }
            if words.isEmpty { classics = books } else { (found, foundFor) = (books, words) }
        } catch {
            guard !Task.isCancelled else { return }
            if !words.isEmpty { (found, foundFor) = ([], nil) }
            failure = ErrorText.reason(error)
        }
        searching = false
    }

    private func add(_ book: FreeBook) {
        saving.insert(book.id)
        Task {
            if await performed($error, { try await model.api.addToClubLibrary(clubId: model.clubId, book: book) }) {
                added.insert(book.id)
                Haptics.success()
                await model.load()
            }
            saving.remove(book.id)
        }
    }
}
