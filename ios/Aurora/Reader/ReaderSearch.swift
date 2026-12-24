import ReaderKit
import SwiftUI

/// Finding text in the open book: a word, a name or a line, anywhere in it. Pure text
/// matching over each chapter's canonical text, so a hit is a position like a bookmark's.
enum BookSearch {
    /// One place the text was found.
    struct Hit: Identifiable, Hashable, Sendable {
        /// Reading-order index.
        let chapter: Int
        /// Canonical offset and length in the chapter (UTF-16), like bookmark positions.
        let offset: Int
        let length: Int
        /// The words around it, from the same paragraph, for the results list.
        let before: String
        let match: String
        let after: String

        var id: String { "\(chapter):\(offset)" }

        /// "…the oilskin slid off in the night…", on one line.
        var snippet: String { before + match + after }
    }

    /// Shorter than this, nearly every page matches.
    static let minimumLength = 2
    /// Past this many hits the list stops growing (and says so).
    static let limit = 500
    /// Roughly how much of the paragraph shows either side of a hit.
    static let contextBefore = 42
    static let contextAfter = 90

    /// The query as it is matched (curly quotes folded, spaces collapsed), or nil when it's
    /// too short to search for.
    static func prepare(_ query: String) -> String? {
        let words = fold(query).split(whereSeparator: \.isWhitespace)
        let joined = words.joined(separator: " ")
        return joined.count >= minimumLength ? joined : nil
    }

    /// Up to `limit` places `query` (already prepared) appears in a chapter's text. Case,
    /// accents and curly versus straight quotes are ignored: "doesnt" won't match, but
    /// "doesn't" finds "doesn’t" and "cafe" finds "Café".
    ///
    /// `paragraphs` are the chapter's blocks (their canonical ranges, in order), so the words
    /// shown around a hit come from its own paragraph: canonical text runs paragraphs
    /// together ("…over it. But the oilskin…", even "over it.But") with no line between.
    static func matches(in text: String, chapter: Int, query: String, paragraphs: [NSRange] = [], limit: Int = limit) -> [Hit] {
        guard !query.isEmpty, limit > 0 else { return [] }
        let original = text as NSString
        // Folding swaps single UTF-16 units for single units, so offsets in the folded copy
        // are offsets in the original.
        let haystack = fold(text) as NSString
        guard haystack.length == original.length else { return [] }
        var hits: [Hit] = []
        var from = 0
        while hits.count < limit, from < haystack.length {
            let found = haystack.range(
                of: query,
                options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive],
                range: NSRange(location: from, length: haystack.length - from)
            )
            guard found.location != NSNotFound, found.length > 0 else { break }
            let paragraph = enclosing(found.location, in: paragraphs) ?? original.paragraphRange(for: found)
            hits.append(hit(in: original, range: found, paragraph: paragraph, chapter: chapter))
            from = found.location + found.length
        }
        return hits
    }

    /// The block that holds `offset` (blocks are in order and don't overlap).
    static func enclosing(_ offset: Int, in paragraphs: [NSRange]) -> NSRange? {
        var low = 0
        var high = paragraphs.count - 1
        while low <= high {
            let mid = (low + high) / 2
            let block = paragraphs[mid]
            if offset < block.location {
                high = mid - 1
            } else if offset >= block.location + block.length {
                low = mid + 1
            } else {
                return block
            }
        }
        return nil
    }

    /// The hit with the words around it, kept to its paragraph and cut at spaces.
    private static func hit(in text: NSString, range: NSRange, paragraph: NSRange, chapter: Int) -> Hit {
        let matchEnd = range.location + range.length
        // A hit can run on into the next paragraph; its words are shown whole.
        let paragraphEnd = min(text.length, max(paragraph.location + paragraph.length, matchEnd))

        var start = max(paragraph.location, range.location - contextBefore)
        let clippedStart = start > paragraph.location
        if clippedStart {
            // Start on a whole word.
            let space = text.range(of: " ", options: [], range: NSRange(location: start, length: range.location - start))
            if space.location != NSNotFound { start = space.location + 1 }
        }
        var end = min(paragraphEnd, matchEnd + contextAfter)
        let clippedEnd = end < paragraphEnd
        if clippedEnd {
            let space = text.range(of: " ", options: .backwards, range: NSRange(location: matchEnd, length: end - matchEnd))
            if space.location != NSNotFound { end = space.location }
        }
        // Never split a letter made of two UTF-16 units (an emoji, say).
        let whole = text.rangeOfComposedCharacterSequences(for: NSRange(location: start, length: end - start))
        start = min(start, whole.location)
        end = max(end, whole.location + whole.length)

        var before = clean(text.substring(with: NSRange(location: start, length: range.location - start)))
        var after = clean(text.substring(with: NSRange(location: matchEnd, length: end - matchEnd)))
        before = String(before.drop { $0.isWhitespace })
        while after.last?.isWhitespace == true { after.removeLast() }
        if clippedStart { before = "…" + before }
        if clippedEnd { after += "…" }
        return Hit(
            chapter: chapter,
            offset: range.location,
            length: range.length,
            before: before,
            match: clean(text.substring(with: range)),
            after: after
        )
    }

    /// Line breaks as spaces; picture placeholders dropped.
    private static func clean(_ text: String) -> String {
        String(String.UnicodeScalarView(text.unicodeScalars.compactMap { scalar -> Unicode.Scalar? in
            switch scalar.value {
            case 0xFFFC: return nil
            case 0x0A, 0x0D, 0x09, 0x2028, 0x2029: return " "
            default: return scalar
            }
        }))
    }

    /// Curly quotes and apostrophes as a keyboard types them, and odd spaces as plain ones.
    /// Every swap is one UTF-16 unit for one, so offsets don't move.
    static func fold(_ text: String) -> String {
        String(String.UnicodeScalarView(text.unicodeScalars.map { scalar -> Unicode.Scalar in
            switch scalar.value {
            case 0x2018, 0x2019, 0x201A, 0x201B, 0x2032, 0x02BC: return "'"
            case 0x201C, 0x201D, 0x201E, 0x201F, 0x2033: return "\""
            case 0x00A0, 0x2007, 0x202F, 0x0A, 0x0D, 0x09, 0x2028, 0x2029: return " "
            default: return scalar
            }
        }))
    }
}

/// The search sheet's state, kept while the book is open so reopening the sheet shows the
/// last search.
@MainActor
@Observable
final class ReaderSearch {
    var query = ""
    /// The hits so far, in reading order; they arrive a chapter at a time.
    private(set) var results: [BookSearch.Hit] = []
    /// The (prepared) query the results are for.
    private(set) var searchedQuery: String?
    private(set) var isSearching = false
    /// The book has more hits than the list shows.
    private(set) var isCapped = false

    var preparedQuery: String? { BookSearch.prepare(query) }

    /// Searches the whole book for the current query, after a pause in typing. Run from a
    /// task keyed on the query, so a new keystroke cancels the search under way.
    func run(in session: BookSession, debounce: Duration = .milliseconds(250)) async {
        guard let needle = preparedQuery else {
            results = []
            searchedQuery = nil
            isSearching = false
            isCapped = false
            return
        }
        // Reopening the sheet: these results are already complete.
        if needle == searchedQuery, !isSearching { return }
        if debounce > .zero {
            try? await Task.sleep(for: debounce)
            if Task.isCancelled { return }
        }
        searchedQuery = needle
        results = []
        isCapped = false
        isSearching = true
        // Percentages (for "ahead of you") need every chapter measured.
        await session.prepare()
        var found: [BookSearch.Hit] = []
        for index in 0 ..< session.chapterCount {
            let content = await session.content(at: index)
            if Task.isCancelled { return }
            let text = content.canonicalText
            let paragraphs = content.blocks.map(\.canonicalRange).filter { $0.length > 0 }
            let room = BookSearch.limit - found.count + 1
            let hits = await Task.detached(priority: .userInitiated) {
                BookSearch.matches(in: text, chapter: index, query: needle, paragraphs: paragraphs, limit: room)
            }.value
            if Task.isCancelled { return }
            found += hits
            if found.count > BookSearch.limit {
                found.removeLast(found.count - BookSearch.limit)
                isCapped = true
                results = found
                break
            }
            if !hits.isEmpty { results = found }
        }
        isSearching = false
    }
}

/// Search this book: a box at the top, the places it was found below, grouped by chapter.
/// Tapping one goes there (a jump: "Back to page…" returns) and selects the words.
struct ReaderSearchSheet: View {
    let model: ReaderModel
    @Bindable var search: ReaderSearch
    @Binding var isPresented: Bool
    @FocusState private var fieldFocused: Bool

    private var session: BookSession? {
        if case .ready(let session) = model.loadState { return session }
        return nil
    }

    private struct TaskKey: Equatable {
        let query: String?
        let ready: Bool
    }

    var body: some View {
        NavigationStack {
            content
                .themedForm()
                .navigationTitle("Search")
                .navigationBarTitleDisplayMode(.inline)
                .safeAreaInset(edge: .top) { searchField }
                .sheetCloseToolbarItem(placement: .confirmationAction)
        }
        .sheetClose("Done") { isPresented = false }
        .presentationDetents([.large])
        .task(id: TaskKey(query: search.preparedQuery, ready: session != nil)) {
            if let session { await search.run(in: session) }
        }
        .task {
            // Straight to typing, unless there's a search to look back over.
            guard search.query.isEmpty else { return }
            try? await Task.sleep(for: .milliseconds(350))
            fieldFocused = true
        }
    }

    private var searchField: some View {
        HStack(spacing: 8) {
            Image(systemName: "magnifyingglass")
                .foregroundStyle(Theme.quietInk)
                .accessibilityHidden(true)
            TextField("Search this book", text: $search.query)
                .focused($fieldFocused)
                .submitLabel(.search)
                .autocorrectionDisabled()
                .textInputAutocapitalization(.never)
                .onSubmit { fieldFocused = false }
            if !search.query.isEmpty {
                Button {
                    search.query = ""
                    fieldFocused = true
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .foregroundStyle(Theme.quietInk)
                        .frame(width: 44, height: 40)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Clear search")
            }
        }
        .padding(.leading, 12)
        .frame(minHeight: 40)
        .themedInk()
        .background(AppThemeStore.shared.fillsForms ? Theme.surfaceSunken : Color(.tertiarySystemFill), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .padding(.horizontal, 16)
        .padding(.bottom, 8)
        .themedBar()
    }

    @ViewBuilder private var content: some View {
        if search.preparedQuery == nil {
            ContentUnavailableView(
                "Search this book",
                systemImage: "magnifyingglass",
                description: Text("Find a word, a name or a line anywhere in the book.")
            )
            .themedInk()
        } else if search.results.isEmpty {
            if search.isSearching || search.searchedQuery != search.preparedQuery {
                ProgressView("Searching…")
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ContentUnavailableView.search(text: search.query.trimmingCharacters(in: .whitespaces)).themedInk()
            }
        } else {
            results
        }
    }

    private var results: some View {
        let groups = groupedResults()
        let readPercent = model.readingPercent
        return List {
            summary
                .listRowSeparator(.hidden)
                .listRowBackground(AppThemeStore.shared.fillsForms ? Color.clear : nil)
            ForEach(groups) { group in
                Section {
                    ForEach(group.hits) { hit in
                        Button {
                            isPresented = false
                            model.show(hit)
                        } label: {
                            ReaderSearchRow(hit: hit, place: model.searchPlace(for: hit), readPercent: readPercent)
                        }
                    }
                } header: {
                    Text(group.title)
                }
            }
        }
        .listStyle(.plain)
        .scrollDismissesKeyboard(.immediately)
    }

    /// "23 results", "Searching…" while chapters are still going, or the cap.
    private var summary: some View {
        HStack(spacing: 8) {
            Text(summaryText)
            if search.isSearching { ProgressView().controlSize(.small) }
        }
        .font(.footnote)
        .foregroundStyle(Theme.quietInk)
        .themedInk()
        .accessibilityElement(children: .combine)
    }

    private var summaryText: String {
        let count = search.results.count
        if search.isCapped { return "Showing the first \(count) results" }
        if search.isSearching { return "\(count) so far…" }
        return count == 1 ? "1 result" : "\(count) results"
    }

    private struct Group: Identifiable {
        let id: Int
        let title: String
        var hits: [BookSearch.Hit]
    }

    /// Hits in a row that share a chapter title, under that title.
    private func groupedResults() -> [Group] {
        var groups: [Group] = []
        for hit in search.results {
            let title = model.searchChapterTitle(for: hit)
            if let last = groups.last, last.title == title, last.hits.last?.chapter == hit.chapter {
                groups[groups.count - 1].hits.append(hit)
            } else {
                groups.append(Group(id: groups.count, title: title, hits: [hit]))
            }
        }
        return groups
    }
}

/// One place the text was found: the words around it with the match in bold, and the page.
struct ReaderSearchRow: View {
    let hit: BookSearch.Hit
    let place: ReaderModel.SearchPlace
    /// Where the reader has read to; a hit past it is marked as ahead.
    let readPercent: Double

    private var isAhead: Bool {
        guard let percent = place.percent else { return false }
        return percent > readPercent + 0.05
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            snippet
                .font(.subheadline)
                .foregroundStyle(.primary)
                .multilineTextAlignment(.leading)
                .lineLimit(3)
            HStack(spacing: 6) {
                Text(place.label).monospacedDigit()
                if isAhead {
                    Text("Ahead of you")
                        .foregroundStyle(Theme.accent)
                }
            }
            .font(.caption)
            .foregroundStyle(Theme.quietInk)
        }
        .themedInk()
        .padding(.vertical, 2)
        .frame(maxWidth: .infinity, alignment: .leading)
        .contentShape(Rectangle())
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(place.label)\(isAhead ? ", ahead of you" : ""): \(hit.snippet)")
        .accessibilityHint("Goes to this place in the book")
    }

    private var snippet: Text {
        var text = AttributedString(hit.before)
        var match = AttributedString(hit.match)
        match.inlinePresentationIntent = .stronglyEmphasized
        match.foregroundColor = Theme.accent
        text.append(match)
        text.append(AttributedString(hit.after))
        return Text(text)
    }
}

/// DEBUG `-readerSearch <words>`: open the reader with the search sheet showing those words,
/// for screenshots.
enum ReaderSearchHarness {
    static var query: String? {
        #if DEBUG
        let words = UserDefaults.standard.string(forKey: "readerSearch")
        return words?.isEmpty == false ? words : nil
        #else
        nil
        #endif
    }
}
