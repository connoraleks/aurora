import SwiftUI

// Your favorite genres and books, as Settings, Customize your page and the Make it yours
// walkthrough all pick them.

/// One of a few short choices, as a pill: at least 44 points tall, filled in when picked.
struct PickChip: View {
    let label: String
    let picked: Bool
    let action: () -> Void
    /// A pill on one line, and round corners clear of the words when large text wraps.
    private var shape: RoundedRectangle { RoundedRectangle(cornerRadius: 22, style: .continuous) }

    var body: some View {
        Button(action: action) {
            Text(label)
                .font(.subheadline)
                .padding(.horizontal, 14)
                .padding(.vertical, 8)
                .frame(minHeight: 44)
                .foregroundStyle(picked ? Theme.primaryInk : Theme.inkMuted)
                .background(shape.fill(picked ? Theme.primary : Color.clear))
                .overlay(shape.strokeBorder(picked ? Color.clear : Theme.fieldEdge))
                .contentShape(shape)
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(picked ? .isSelected : [])
    }
}

/// What picking a genre or a book does to the list, apart from how it looks.
enum FavoritePicks {
    static func has(_ genre: String, in genres: [String]) -> Bool {
        genres.contains { $0.caseInsensitiveCompare(genre) == .orderedSame }
    }

    static func toggle(_ genre: String, in genres: inout [String]) {
        if has(genre, in: genres) {
            genres.removeAll { $0.caseInsensitiveCompare(genre) == .orderedSame }
        } else if genres.count < ProfileShowcaseRules.genresMax {
            genres.append(genre)
        }
    }

    /// A genre typed by hand: trimmed, 32 letters at most, starting with a capital.
    static func add(typed: String, to genres: inout [String]) {
        let genre = String(typed.trimmingCharacters(in: .whitespaces).prefix(32))
        guard !genre.isEmpty, !has(genre, in: genres), genres.count < ProfileShowcaseRules.genresMax else { return }
        genres.append(genre.prefix(1).uppercased() + genre.dropFirst())
    }

    /// At the end of your Top 8: never twice, never a ninth.
    static func add(_ book: SpaceBook, to books: inout [SpaceBook]) {
        guard books.count < ProfileSpaceRules.topBooksMax, !books.contains(where: { $0.id == book.id }) else { return }
        books.append(book)
    }

    /// The same book from two places: a search result and one you have.
    static func same(_ book: SpaceBook, _ found: BookCandidate) -> Bool {
        book.title.caseInsensitiveCompare(found.title) == .orderedSame
            && (book.authors.first ?? "").caseInsensitiveCompare(found.authors.first ?? "") == .orderedSame
    }
}

/// Suggested genres to tap, plus your own.
struct GenreChoices: View {
    @Binding var genres: [String]
    @State private var draft = ""
    @Environment(\.dynamicTypeSize) private var typeSize

    static let suggested = [
        "Fantasy", "Science fiction", "Mystery", "Thriller", "Romance", "Literary fiction",
        "Historical fiction", "Horror", "Nonfiction", "Memoir", "Graphic novels", "Poetry",
    ]

    private var full: Bool { genres.count >= ProfileShowcaseRules.genresMax }

    var body: some View {
        let own = genres.filter { !FavoritePicks.has($0, in: Self.suggested) }
        VStack(alignment: .leading, spacing: 16) {
            FlowLayout(spacing: 8) {
                ForEach(Self.suggested + own, id: \.self) { genre in
                    let picked = FavoritePicks.has(genre, in: genres)
                    PickChip(label: genre, picked: picked) { FavoritePicks.toggle(genre, in: &genres) }
                        .disabled(full && !picked)
                }
            }
            // Side by side there's no room left to type at the largest text sizes.
            let row = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: 12)) : AnyLayout(HStackLayout(spacing: 12))
            row {
                TextField("Add your own", text: $draft)
                    .submitLabel(.done)
                    .onSubmit(add)
                    .glassField()
                Button("Add", action: add)
                    .buttonStyle(.pillSecondary)
                    .disabled(full || draft.trimmingCharacters(in: .whitespaces).isEmpty)
            }
            Text(full ? "That's all \(ProfileShowcaseRules.genresMax). Tap one to take it off."
                 : "\(genres.count) of \(ProfileShowcaseRules.genresMax) picked")
                .font(.footnote).foregroundStyle(Theme.inkMuted)
        }
    }

    private func add() {
        FavoritePicks.add(typed: draft, to: &genres)
        draft = ""
    }
}

/// Your favorites as covers, with the places still free. A tap on a cover takes it off again, and
/// one on a free place adds a book.
struct FavoriteCovers: View {
    @Binding var books: [SpaceBook]
    let add: () -> Void

    var body: some View {
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 14), count: 4), spacing: 16) {
            ForEach(books) { book in
                Button {
                    Motion.run { books.removeAll { $0.id == book.id } }
                } label: {
                    Color.clear.aspectRatio(2 / 3, contentMode: .fit)
                        .overlay {
                            GeometryReader { space in
                                BookCoverView(title: book.title, author: book.authors.first, url: book.coverUrl.flatMap(URL.init(string:)), width: space.size.width)
                            }
                        }
                        .overlay(alignment: .topTrailing) {
                            Image(systemName: "xmark")
                                // A mark on a cover, whose size doesn't follow the text's.
                                .font(.system(size: 11, weight: .bold))
                                .foregroundStyle(Theme.ink)
                                .frame(width: 24, height: 24)
                                .background(Theme.surfaceRaised, in: Circle())
                                .overlay { Circle().strokeBorder(Theme.line) }
                                .offset(x: 8, y: -8)
                        }
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Remove \(book.title)")
            }
            ForEach(books.count ..< max(books.count, ProfileSpaceRules.topBooksMax), id: \.self) { place in
                let next = place == books.count
                Button(action: add) {
                    RoundedRectangle(cornerRadius: 8)
                        .strokeBorder(next ? Theme.inkMuted : Theme.fieldEdge, style: StrokeStyle(lineWidth: 1, dash: [4, 4]))
                        .aspectRatio(2 / 3, contentMode: .fit)
                        .overlay { if next { Image(systemName: "plus").font(.title3).foregroundStyle(Theme.ink) } }
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Add a book")
                // One way in is enough for VoiceOver.
                .accessibilityHidden(!next)
            }
        }
        // Eight covers stay in sight on the unfolded screen and on iPad.
        .frame(maxWidth: 440)
    }
}

/// Finds favorites for your Top 8: your Library first, then any other book. One that isn't in your
/// Library doesn't go there, so it never counts toward your stats or goals. It stays open while
/// you pick, and closes by itself after the eighth.
struct FavoriteBookSheet: View {
    let api: AuroraAPI
    let library: [SpaceBook]
    @Binding var books: [SpaceBook]
    @Environment(\.dismiss) private var dismiss
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var query = ""
    @State private var found: [BookCandidate] = []
    @State private var state: Search = .idle
    @State private var adding: BookCandidate?
    @State private var error: String?

    private enum Search { case idle, searching, done, failed }

    private var words: String { query.trimmingCharacters(in: .whitespaces) }

    private var mine: [SpaceBook] {
        guard !words.isEmpty else { return library }
        return library.filter { book in
            book.title.localizedCaseInsensitiveContains(words) || book.authors.contains { $0.localizedCaseInsensitiveContains(words) }
        }
    }

    var body: some View {
        let mine = self.mine
        let others = words.count < 2 ? [] : found.filter { c in !mine.contains { FavoritePicks.same($0, c) } }
        NavigationStack {
            List {
                Group {
                    if !mine.isEmpty {
                        Section("Your Library") {
                            ForEach(mine) { book in
                                row(book.title, book.authors, book.coverUrl, picked: books.contains { $0.id == book.id }, busy: false) { toggle(book) }
                            }
                        }
                    }
                    if !others.isEmpty {
                        Section {
                            ForEach(others) { candidate in
                                let picked = books.first { FavoritePicks.same($0, candidate) }
                                row(candidate.title, candidate.authors, candidate.coverUrl, picked: picked != nil, busy: adding == candidate) {
                                    if let picked { toggle(picked) } else { add(candidate) }
                                }
                            }
                        } header: {
                            Text(mine.isEmpty ? "Books" : "More books")
                        } footer: {
                            if others.contains(where: { $0.googleBooksId != nil }) { Text("Some results powered by Google.") }
                        }
                    }
                    if let message = self.message(empty: mine.isEmpty && others.isEmpty) {
                        Text(message).foregroundStyle(Theme.inkMuted)
                    }
                }
                .themedRows()
            }
            .themedForm()
            // Under the title, always: left to itself iOS puts a round Search button at the foot
            // of the Duo's side column.
            .searchable(text: $query, placement: .navigationBarDrawer(displayMode: .always), prompt: "Search for a book you love")
            .searchHint("Search for a book you love", typed: query)
            .navigationTitle("Favorites, \(books.count) of \(ProfileSpaceRules.topBooksMax)")
            .navigationBarTitleDisplayMode(.inline)
            .sheetCloseToolbarItem(.trailing)
        }
        .task(id: query) { await search() }
        .errorAlert($error)
        .sheetClose("Close")
    }

    private func message(empty: Bool) -> String? {
        guard words.count >= 2 else { return empty ? "Type a title or an author to find your favorites." : nil }
        switch state {
        case .failed: return "Search isn't responding. Try again in a moment."
        case .done: return empty ? "No matches. Try fewer words." : nil
        case .idle, .searching: return found.isEmpty ? "Searching\u{2026}" : nil
        }
    }

    private func row(_ title: String, _ authors: [String], _ cover: String?, picked: Bool, busy: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 12) {
                BookCoverView(title: title, author: authors.first, url: cover.flatMap(URL.init(string:)), width: 36)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 2) {
                    Text(title).foregroundStyle(Theme.ink).lineLimit(typeSize.isAccessibilitySize ? nil : 2)
                    if !authors.isEmpty {
                        Text(authors.joined(separator: ", ")).font(.caption).foregroundStyle(Theme.inkMuted).lineLimit(typeSize.isAccessibilitySize ? nil : 1)
                    }
                }
                Spacer(minLength: 0)
                if busy {
                    ProgressView()
                } else {
                    Image(systemName: picked ? "checkmark.circle.fill" : "plus.circle")
                        .font(.title3)
                        .foregroundStyle(picked ? Theme.accent : Theme.inkMuted)
                        .swapsSymbol(picked)
                }
            }
            .contentShape(Rectangle())
        }
        .disabled(adding != nil)
        .accessibilityAddTraits(picked ? .isSelected : [])
    }

    private func toggle(_ book: SpaceBook) {
        if books.contains(where: { $0.id == book.id }) {
            books.removeAll { $0.id == book.id }
        } else {
            pick(book)
        }
    }

    private func pick(_ book: SpaceBook) {
        FavoritePicks.add(book, to: &books)
        Haptics.tap()
        if books.count >= ProfileSpaceRules.topBooksMax { dismiss() }
    }

    private func add(_ candidate: BookCandidate) {
        adding = candidate
        Task {
            await perform($error) { pick(try await api.favoriteBook(candidate)) }
            adding = nil
        }
    }

    private func search() async {
        guard words.count >= 2 else {
            found = []
            state = .idle
            return
        }
        state = .searching
        try? await Task.sleep(for: .milliseconds(250))
        guard !Task.isCancelled else { return }
        do {
            let answer = try await api.searchBooks(words)
            guard !Task.isCancelled else { return }
            found = answer
            state = .done
        } catch {
            // Typing on cancels the request in flight; that isn't a failure.
            guard !Task.isCancelled else { return }
            found = []
            state = .failed
        }
    }
}
