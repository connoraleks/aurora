import SwiftUI

/// Finding a book to pick, for every screen that asks for one: the search (`BookFinder`), the rows
/// to pick from (`PickRow`) and what stands under them (`FinderSays`, `GoogleBooksCredit`). The box
/// is `SearchField`, and a screen brings what happens when a book is tapped. The website's is
/// src/components/find-book.tsx.

/// A search for a book as you type: from our own list at once, then from the full catalog.
///
///     .task(id: query) { await finder.look(for: query, ask: api.searchBooks) }
@MainActor @Observable
final class BookFinder {
    /// The words, and whether only the quick half is wanted (`AuroraAPI.searchBooks`).
    typealias Ask = @MainActor (_ words: String, _ suggest: Bool) async throws -> [BookCandidate]

    /// The latest answer. It stays until the next one is in.
    private(set) var books: [BookCandidate] = []
    private(set) var state = BookSearchState.idle
    /// The words `books` answers in full, or "" while they're on their way or when the search failed.
    private(set) var answered = ""

    nonisolated init() {}

    /// Long enough to search for. Until then a screen says what to type.
    static func isTyped(_ text: String) -> Bool { trimmed(text).count >= SearchMatch.minQuery }

    static func trimmed(_ text: String) -> String { text.trimmingCharacters(in: .whitespacesAndNewlines) }

    /// Nothing typed: nothing found.
    func clear() {
        books = []
        state = .idle
        answered = ""
    }

    /// Looks for `text` once you pause for `wait`. Run it in a `.task(id:)`, so typing on ends it.
    func look(for text: String, wait: Duration = .milliseconds(250), ask: @escaping Ask) async {
        let words = Self.trimmed(text)
        guard Self.isTyped(words) else { return clear() }
        if words == answered { return }
        state = .loading
        // What's on hand answers other words, so going back to those asks again.
        answered = ""
        try? await Task.sleep(for: wait)
        guard !Task.isCancelled else { return }
        // Both at once: the quick half shows when it's the first one in.
        async let quick = quickBooks(words, ask)
        let full: [BookCandidate]?
        do { full = try await ask(words, false) } catch { full = nil }
        // Typing on cancels the request in flight; that isn't a failure.
        guard !Task.isCancelled else { return }
        if let full {
            Motion.run {
                books = full
                answered = words
                state = .done
            }
            return
        }
        // The quick half may still be on its way, and is all there will be.
        let some = await quick
        guard !Task.isCancelled else { return }
        Motion.run {
            books = some
            state = .failed
        }
    }

    private func quickBooks(_ words: String, _ ask: Ask) async -> [BookCandidate] {
        let found = (try? await ask(words, true)) ?? []
        if state == .loading, answered.isEmpty, !Task.isCancelled, !found.isEmpty { Motion.run { books = found } }
        return found
    }
}

/// A book in a list to pick from: a tap anywhere on it picks it. `action` is the word on its
/// button, and `on` fills it in (it's on the shelf already). Without `tap` the row only says `action`.
struct PickRow: View {
    let title: String
    let authors: [String]
    let coverURL: String?
    /// After who wrote it: the year, or where it is in your library.
    var detail: String?
    var note: String?
    var action = "Add"
    /// What the button does, for VoiceOver. "Add Dune" when left out.
    var label: String?
    var on = false
    var busy = false
    /// Set by `formRow()`.
    var inForm = false
    var tap: (() -> Void)?
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    /// The covers here are smaller than in Search, so more books fit above the keyboard.
    static let cover: CGFloat = 40

    var body: some View {
        // The largest text needs the whole width for the title.
        let layout = dynamicTypeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 6))
            : AnyLayout(HStackLayout(spacing: ResultRow.gap))
        layout {
            ResultText(title: title, line: ResultRow.says(authors.joined(separator: ", "), detail), note: note, width: Self.cover) {
                BookCoverView(title: title, author: authors.first, url: coverURL.flatMap(URL.init(string:)), width: Self.cover)
            }
            .accessibilityElement(children: .combine)
            .onTapGesture { if !busy { tap?() } }
            if let tap {
                Button(busy ? "Adding…" : action, action: tap)
                    .buttonStyle(.smallPill(selected: on))
                    .fixedSize()
                    .disabled(busy)
                    .accessibilityLabel(label ?? "\(action) \(title)")
            } else {
                Text(action).font(.footnote).foregroundStyle(Theme.inkMuted).fixedSize()
            }
        }
        .padding(.vertical, inForm ? 0 : 8)
    }
}

extension PickRow {
    /// For a row of a List or Form, which leaves room above and below by itself.
    func formRow() -> PickRow {
        var row = self
        row.inForm = true
        return row
    }

    /// A book from the catalog: when it came out, and whether you or someone you know has it.
    init(_ book: BookCandidate, pages: Bool = false, action: String = "Add", label: String? = nil, note: String? = nil,
         on: Bool = false, busy: Bool = false, tap: @escaping () -> Void) {
        let length = pages ? book.pageCount.map { "\($0) pages" } : nil
        self.init(title: book.title, authors: book.authors, coverURL: book.coverUrl,
                  detail: ResultRow.says(book.publishedYear.map(String.init), length),
                  note: note ?? book.knownLabel, action: action, label: label, on: on, busy: busy, tap: tap)
    }

    /// One of your own books.
    init(_ book: SpaceBook, action: String = "Add", label: String? = nil, on: Bool = false, busy: Bool = false, tap: @escaping () -> Void) {
        self.init(title: book.title, authors: book.authors, coverURL: book.coverUrl, action: action, label: label, on: on, busy: busy, tap: tap)
    }
}

/// Under the books of a search: that it's looking, that it couldn't, or that nothing fits.
/// Nothing when the books speak for themselves.
struct FinderSays: View {
    let state: BookSearchState
    /// How many of what was looked for are showing.
    let found: Int
    /// With anything else that fits and is listed above them, such as your own books.
    var listed: Int?
    /// What else to do when it isn't there: "add it by hand below".
    var orElse: String?

    var body: some View {
        let words = SearchMatch.says(state, found: found, listed: listed, orElse: orElse)
        if words == SearchMatch.looking {
            ProgressView().frame(maxWidth: .infinity).padding(.vertical, 12).accessibilityLabel(words)
        } else if !words.isEmpty {
            FinderNote(words)
        }
    }
}

/// A line of small text in a screen that finds something: what to type, or what a search says.
struct FinderNote: View {
    let text: String

    init(_ text: String) { self.text = text }

    var body: some View {
        Text(text).font(.subheadline).foregroundStyle(Theme.inkMuted).fixedSize(horizontal: false, vertical: true)
    }
}
