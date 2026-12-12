import SwiftUI

/// Library → Discover: genre and length chips, "Tune your picks", and rows of suggestions,
/// each saying why it's here. Matches the website's /shelf/discover. With `like` set it shows
/// "More like this" for that book instead (the website's /shelf/discover/like).
struct DiscoverSection: View {
    let api: AuroraAPI
    var like: Suggestion?
    @Environment(ShelfModel.self) private var shelf
    @State private var rows: [SuggestionRow]?
    @State private var failed = false
    @State private var opened: BookRoute?
    @State private var moreLike: Suggestion?
    @State private var busy: Set<String> = []
    @State private var added: Set<String> = []
    @State private var error: String?
    @State private var notice: String?
    @State private var genre: String?
    @State private var length: LengthFilter?
    @State private var taste = ReaderTaste()
    @State private var rounds: [OpenRound] = []
    @State private var tuning = false
    @State private var rating: Suggestion?
    @State private var newKeys: Set<String> = []

    private var genreChips: [String] {
        var slugs: [String] = []
        for g in [genre].compactMap({ $0 }) + taste.genres + Genres.popular where !slugs.contains(g) && !taste.avoidGenres.contains(g) {
            slugs.append(g)
        }
        return slugs
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 28) {
            if like == nil {
                VStack(alignment: .leading, spacing: 12) {
                    HStack(alignment: .top) {
                        Text("Picks from your friends and clubs, the next book in your series, more of what you loved, and what's trending.")
                            .font(.subheadline)
                            .foregroundStyle(Theme.inkMuted)
                        Spacer(minLength: 8)
                        Button("Tune your picks") { tuning = true }
                            .buttonStyle(.smallPill)
                    }
                    filters
                }
            } else {
                Text("The same author first, then well-rated books in the same genre.")
                    .font(.subheadline)
                    .foregroundStyle(Theme.inkMuted)
            }

            if let notice {
                Text(notice)
                    .font(.footnote.weight(.medium))
                    .foregroundStyle(Theme.accent)
                    .transition(.opacity)
            }

            if let rows {
                if rows.isEmpty {
                    if genre != nil || length != nil {
                        EmptyNote("Nothing matches yet", detail: "Try another genre or length.").glassPanel()
                    } else if like != nil {
                        EmptyNote("Nothing similar found", detail: "Open Library didn't have close matches for this one.").glassPanel()
                    } else {
                        EmptyNote("No suggestions yet", detail: "Rate a few books you've loved, tune your picks, or add friends, and suggestions will start showing up here.")
                            .glassPanel()
                    }
                } else {
                    ForEach(rows, id: \.rowKey) { row in rowView(row) }
                    Text("Ratings and trending books come from Open Library. Friends' picks only include people whose library you can already see.")
                        .font(.caption)
                        .foregroundStyle(Theme.inkFaint)
                }
            } else if failed {
                EmptyNote("Couldn't load suggestions", detail: "Pull down to try again.")
                    .glassPanel()
            } else {
                ProgressView("Finding books…")
                    .frame(maxWidth: .infinity)
                    .padding(.top, 40)
            }
        }
        .task { if rows == nil { await load() } }
        .navigationDestination(item: $opened) { route in
            BookRouteView(api: api, bookId: route.bookId)
        }
        .navigationDestination(item: $moreLike) { item in
            MoreLikeView(api: api, item: item)
        }
        .sheet(isPresented: $tuning) {
            TastePickerView(api: api, initial: taste) { saved in
                taste = saved
                Task { await reload() }
            }
        }
        .sheet(item: $rating) { item in
            QuickRatingSheet(title: item.candidate.title) { value in
                rating = nil
                markRead(item, rating: value)
            }
            .presentationDetents([.height(260)])
        }
        .errorAlert($error)
    }

    private var filters: some View {
        VStack(alignment: .leading, spacing: 8) {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    chip("All genres", on: genre == nil) { genre = nil }
                    ForEach(genreChips, id: \.self) { g in
                        chip(Genres.label(g), on: genre == g) { genre = genre == g ? nil : g }
                    }
                }
                .padding(.horizontal, 20)
            }
            .padding(.horizontal, -20)
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    chip("Any length", on: length == nil) { length = nil }
                    ForEach(LengthFilter.allCases) { l in
                        chip(l.label, on: length == l) { length = length == l ? nil : l }
                            .accessibilityHint(l.note)
                    }
                }
                .padding(.horizontal, 20)
            }
            .padding(.horizontal, -20)
        }
        .onChange(of: genre) { Task { await reload() } }
        .onChange(of: length) { Task { await reload() } }
    }

    private func chip(_ label: String, on: Bool, action: @escaping () -> Void) -> some View {
        Button(label, action: action)
            .buttonStyle(.smallPill(selected: on))
            .accessibilityAddTraits(on ? .isSelected : [])
    }

    func load() async {
        do {
            if let like {
                rows = try await api.moreLike(like)
            } else {
                async let t = try? api.taste()
                async let r = api.discover(genre: genre, length: length)
                let loaded = try await r
                taste = await t ?? ReaderTaste()
                rows = loaded
            }
            newKeys = SeenSuggestions.markNew(rows?.flatMap { $0.items.map(\.key) } ?? [])
            failed = false
        } catch {
            failed = rows == nil
        }
        rounds = (try? await api.openRounds()) ?? []
    }

    private func reload() async {
        rows = nil
        await load()
    }

    private func rowView(_ row: SuggestionRow) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            VStack(alignment: .leading, spacing: 2) {
                Text(row.title).font(Theme.display(22)).foregroundStyle(Theme.ink)
                if let note = row.note {
                    Text(note).font(.footnote).foregroundStyle(Theme.inkFaint)
                }
            }
            ScrollView(.horizontal, showsIndicators: false) {
                LazyHStack(alignment: .top, spacing: 14) {
                    ForEach(row.items) { item in
                        SuggestionCardView(
                            item: item,
                            isNew: newKeys.contains(item.key),
                            busy: busy.contains(item.key),
                            added: added.contains(item.key),
                            rounds: rounds,
                            onOpen: { open(item) },
                            onWant: { item.onShelf ? startReading(item) : want(item) },
                            onRead: { rating = item },
                            onMoreLike: { moreLike = item },
                            onSuggest: { suggest(item, to: $0) },
                            onDismiss: { dismiss(item, later: $0) }
                        )
                    }
                }
                .padding(.horizontal, 20)
                .scrollTargetLayout()
            }
            .scrollTargetBehavior(.viewAligned)
            .padding(.horizontal, -20)
        }
    }

    private func open(_ item: Suggestion) {
        Task {
            await perform($error) { opened = BookRoute(bookId: try await api.bookId(for: item)) }
        }
    }

    private func want(_ item: Suggestion) {
        busy.insert(item.key)
        Task {
            await perform($error) {
                try await api.wantToRead(item)
                added.insert(item.key)
            }
            busy.remove(item.key)
            await shelf.refresh()
        }
    }

    private func startReading(_ item: Suggestion) {
        busy.insert(item.key)
        Task {
            await perform($error) {
                try await api.startReading(item)
                withAnimation { remove(item) }
                show("Moved \(item.candidate.title) to Reading.")
            }
            busy.remove(item.key)
            await shelf.refresh()
        }
    }

    private func markRead(_ item: Suggestion, rating value: Int?) {
        Task {
            await perform($error) {
                try await api.alreadyRead(item, rating: value)
                withAnimation { remove(item) }
                show("Added \(item.candidate.title) to your read books.")
            }
            await shelf.refresh()
        }
    }

    private func suggest(_ item: Suggestion, to round: OpenRound) {
        Task {
            await perform($error) {
                try await api.nominate(roundId: round.id, candidate: item.candidate, pitch: "Found in Discover")
                show("Suggested \(item.candidate.title) to \(round.clubName).")
            }
        }
    }

    private func dismiss(_ item: Suggestion, later: Bool) {
        withAnimation { remove(item) }
        Task { await perform($error) { try await api.dismissSuggestion(item, later: later) } }
    }

    private func show(_ text: String) {
        withAnimation { notice = text }
        Task {
            try? await Task.sleep(for: .seconds(4))
            withAnimation { if notice == text { notice = nil } }
        }
    }

    private func remove(_ item: Suggestion) {
        rows = rows?.compactMap { row in
            let items = row.items.filter { $0.key != item.key }
            return items.isEmpty ? nil : SuggestionRow(id: row.id, title: row.title, note: row.note, items: items)
        }
    }
}

/// "More like <book>": its own page, so Back returns to Discover where you were.
struct MoreLikeView: View {
    let api: AuroraAPI
    let item: Suggestion

    var body: some View {
        ScrollView {
            DiscoverSection(api: api, like: item)
                .padding(.horizontal, 20)
                .padding(.bottom, 32)
                .frame(maxWidth: 900)
                .frame(maxWidth: .infinity)
        }
        .scrollContentBackground(.hidden)
        .background(AmbientBackground())
        .navigationTitle("More like \(item.candidate.title)")
        .navigationBarTitleDisplayMode(.inline)
    }
}

/// Which suggestions this iPhone has shown before, for the "New" badge. The very first time
/// nothing is new, since everything would be.
enum SeenSuggestions {
    private static let key = "discover.seen"
    private static let limit = 1500

    /// Records `keys` as seen and returns the ones that weren't before.
    static func markNew(_ keys: [String]) -> Set<String> {
        let defaults = UserDefaults.standard
        let stored = defaults.stringArray(forKey: key)
        let seen = Set(stored ?? [])
        let fresh = keys.filter { !seen.contains($0) }
        if !fresh.isEmpty {
            defaults.set(Array(((stored ?? []) + fresh).suffix(limit)), forKey: key)
        }
        return stored == nil ? [] : Set(fresh)
    }
}

/// One suggestion: cover, why it's here, friends who want or loved it, its rating, and what to do.
struct SuggestionCardView: View {
    let item: Suggestion
    var isNew = false
    var busy = false
    var added = false
    var rounds: [OpenRound] = []
    let onOpen: () -> Void
    let onWant: () -> Void
    var onRead: () -> Void = {}
    var onMoreLike: () -> Void = {}
    var onSuggest: (OpenRound) -> Void = { _ in }
    let onDismiss: (_ later: Bool) -> Void

    private var c: BookCandidate { item.candidate }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Button(action: onOpen) {
                BookCoverView(title: c.title, author: c.authors.first, url: c.coverUrl.flatMap(URL.init), width: 140)
                    .overlay(alignment: .topTrailing) {
                        if isNew {
                            Text("NEW")
                                .font(.caption2.weight(.bold))
                                .foregroundStyle(Theme.primaryInk)
                                .padding(.horizontal, 6)
                                .padding(.vertical, 2)
                                .background(Capsule().fill(Theme.accent))
                                .padding(6)
                                .accessibilityLabel("New suggestion")
                        }
                    }
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Open \(c.title)")

            Text(c.title)
                .font(Theme.display(16))
                .foregroundStyle(Theme.ink)
                .lineLimit(2)
            if !c.authors.isEmpty {
                Text(c.authors.joined(separator: ", "))
                    .font(.footnote)
                    .foregroundStyle(Theme.inkMuted)
                    .lineLimit(1)
            }
            Text(item.reason)
                .font(.caption.weight(.medium))
                .foregroundStyle(Theme.accent)
                .lineLimit(2)
            if let social = item.social {
                Text(social).font(.caption).foregroundStyle(Theme.inkMuted).lineLimit(2)
            }
            if let rating = item.rating {
                Text(rating.summary).font(.caption).foregroundStyle(Theme.inkMuted).lineLimit(1)
            }
            if let detail = item.detail {
                Text(detail).font(.caption).foregroundStyle(Theme.inkFaint).lineLimit(1)
            }
            Spacer(minLength: 2)
            Button(action: onWant) {
                if busy {
                    ProgressView().controlSize(.small)
                } else {
                    Text(added ? "On your list" : item.onShelf ? "Start reading" : "Want to read")
                }
            }
            .buttonStyle(.smallPill(selected: !added))
            .disabled(busy || added)
            HStack(spacing: 14) {
                Menu {
                    Button("Not interested", systemImage: "hand.thumbsdown") { onDismiss(false) }
                    Button("Not now (hide for a month)", systemImage: "clock") { onDismiss(true) }
                } label: {
                    Text("Not for me")
                }
                .accessibilityLabel("Not for me: \(c.title)")
                Menu {
                    if !item.onShelf {
                        Button("I've read it", systemImage: "checkmark.circle", action: onRead)
                    }
                    Button("More like this", systemImage: "sparkles", action: onMoreLike)
                    if !rounds.isEmpty {
                        Section("Suggest to a club") {
                            ForEach(rounds) { r in
                                Button(r.clubName, systemImage: "person.3") { onSuggest(r) }
                            }
                        }
                    }
                } label: {
                    Image(systemName: "ellipsis.circle")
                        .imageScale(.large)
                        .frame(minWidth: 28, minHeight: 28)
                }
                .accessibilityLabel("More options for \(c.title)")
            }
            .font(.footnote)
            .foregroundStyle(Theme.inkMuted)
            .padding(.leading, 4)
        }
        .frame(width: 140, alignment: .leading)
    }
}

/// After "I've read it": how was it? Stars are optional.
struct QuickRatingSheet: View {
    let title: String
    let onDone: (Int?) -> Void
    @State private var stars = 0

    var body: some View {
        VStack(spacing: 18) {
            Text("How was \(title)?")
                .font(Theme.display(20))
                .foregroundStyle(Theme.ink)
                .multilineTextAlignment(.center)
                .lineLimit(2)
            HStack(spacing: 10) {
                ForEach(1...5, id: \.self) { n in
                    Button {
                        stars = n
                    } label: {
                        Image(systemName: n <= stars ? "star.fill" : "star")
                            .font(.title)
                            .foregroundStyle(n <= stars ? Theme.accent : Theme.inkFaint)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("\(n) star\(n == 1 ? "" : "s")")
                }
            }
            HStack(spacing: 12) {
                Button("Skip") { onDone(nil) }.buttonStyle(.smallPill)
                Button("Save") { onDone(stars * 2) }
                    .buttonStyle(.smallPill(selected: true))
                    .disabled(stars == 0)
            }
            Text("It's added to your read books, with no date and no reading time.")
                .font(.caption)
                .foregroundStyle(Theme.inkFaint)
                .multilineTextAlignment(.center)
        }
        .padding(24)
    }
}

/// "Tune your picks": favourite genres, genres to skip, a length limit, and a few loved
/// books (kept apart from the library, so stats and goals don't change).
struct TastePickerView: View {
    let api: AuroraAPI
    let initial: ReaderTaste
    let onSave: (ReaderTaste) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var taste = ReaderTaste()
    @State private var query = ""
    @State private var results: [BookCandidate] = []
    @State private var saving = false
    @State private var error: String?

    private static let lengths: [(Int?, String)] = [(nil, "Any length"), (300, "Up to 300 pages"), (450, "Up to 450 pages"), (600, "Up to 600 pages")]

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    genreChips(selected: taste.genres, tint: Theme.primary) { toggle($0, in: \.genres, other: \.avoidGenres) }
                } header: {
                    Text("Genres you love")
                }
                Section {
                    genreChips(selected: taste.avoidGenres, tint: Theme.danger) { toggle($0, in: \.avoidGenres, other: \.genres) }
                } header: {
                    Text("Not for you")
                } footer: {
                    Text("We'll skip these genres everywhere in Discover.")
                }
                Section("How long?") {
                    Picker("Longest book", selection: $taste.maxPages) {
                        ForEach(Self.lengths, id: \.1) { Text($0.1).tag($0.0) }
                        if let p = initial.maxPages, !Self.lengths.contains(where: { $0.0 == p }) {
                            Text("Up to \(p) pages").tag(Optional(p))
                        }
                    }
                }
                Section {
                    ForEach(taste.loved, id: \.id) { b in
                        Text(b.title).foregroundStyle(Theme.ink)
                    }
                    .onDelete { taste.loved.remove(atOffsets: $0) }
                    if taste.loved.count < 12 {
                        TextField("Search for a book you loved", text: $query)
                            .textInputAutocapitalization(.never)
                        ForEach(results, id: \.id) { b in
                            Button {
                                if !taste.loved.contains(where: { $0.title == b.title && $0.authors.first == b.authors.first }) {
                                    taste.loved.append(b)
                                }
                                query = ""
                                results = []
                            } label: {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(b.title).foregroundStyle(Theme.ink).lineLimit(1)
                                    Text(b.authors.joined(separator: ", ")).font(.caption).foregroundStyle(Theme.inkMuted).lineLimit(1)
                                }
                            }
                        }
                    }
                } header: {
                    Text("A few books you loved")
                } footer: {
                    Text("Used for \u{201C}Because you loved\u{201D}. They aren't added to your library, so they don't count toward stats or goals.")
                }
            }
            .navigationTitle("Tune your picks")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") { save() }.disabled(saving)
                }
            }
            .task(id: query) {
                let q = query.trimmingCharacters(in: .whitespaces)
                guard q.count >= 2 else { results = []; return }
                try? await Task.sleep(for: .milliseconds(300))
                guard !Task.isCancelled else { return }
                results = Array(((try? await api.searchBooks(q)) ?? []).prefix(6))
            }
            .onAppear { taste = initial }
            .errorAlert($error)
        }
    }

    private func genreChips(selected: [String], tint: Color, toggle: @escaping (String) -> Void) -> some View {
        FlowLayout(spacing: 8) {
            ForEach(Genres.all, id: \.slug) { g in
                let on = selected.contains(g.slug)
                Button(g.label) { toggle(g.slug) }
                    .font(.footnote.weight(.semibold))
                    .padding(.horizontal, 12)
                    .padding(.vertical, 6)
                    .foregroundStyle(on ? Theme.primaryInk : Theme.ink)
                    .background(Capsule().fill(on ? AnyShapeStyle(tint) : AnyShapeStyle(Theme.surface)))
                    .overlay { if !on { Capsule().stroke(Theme.line) } }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(on ? .isSelected : [])
            }
        }
        .padding(.vertical, 4)
    }

    private func toggle(_ slug: String, in list: WritableKeyPath<ReaderTaste, [String]>, other: WritableKeyPath<ReaderTaste, [String]>) {
        if let i = taste[keyPath: list].firstIndex(of: slug) {
            taste[keyPath: list].remove(at: i)
        } else if taste[keyPath: list].count < 12 {
            taste[keyPath: list].append(slug)
            taste[keyPath: other].removeAll { $0 == slug }
        }
    }

    private func save() {
        saving = true
        Task {
            await perform($error) {
                try await api.saveTaste(taste)
                onSave(taste)
                dismiss()
            }
            saving = false
        }
    }
}

/// Home, between books: three picks from Discover, with a way to see more.
struct NextReadCard: View {
    let api: AuroraAPI
    @Environment(ShelfModel.self) private var shelf
    @Environment(DeepLinks.self) private var links
    @State private var picks: [Suggestion] = []
    @State private var busy: Set<String> = []
    @State private var error: String?
    @State private var opened: BookRoute?

    var body: some View {
        Group {
            if !picks.isEmpty {
                VStack(alignment: .leading, spacing: 12) {
                    HStack {
                        Text("Find your next read").font(Theme.display(22)).foregroundStyle(Theme.ink)
                        Spacer()
                        Button("See more") { links.pending = .discover }
                            .font(.subheadline)
                            .foregroundStyle(Theme.inkMuted)
                    }
                    VStack(spacing: 0) {
                        ForEach(picks) { item in
                            row(item)
                            if item.key != picks.last?.key { RowDivider() }
                        }
                    }
                }
                .glassPanel()
            }
        }
        .task { await load() }
        .navigationDestination(item: $opened) { route in
            BookRouteView(api: api, bookId: route.bookId)
        }
        .errorAlert($error)
    }

    private func load() async {
        guard let rows = try? await api.discover(quick: true) else { return }
        picks = Array(rows.flatMap(\.items).prefix(3))
    }

    private func row(_ item: Suggestion) -> some View {
        HStack(spacing: 12) {
            Button {
                Task { await perform($error) { opened = BookRoute(bookId: try await api.bookId(for: item)) } }
            } label: {
                HStack(spacing: 12) {
                    BookCoverView(title: item.candidate.title, author: item.candidate.authors.first,
                                  url: item.candidate.coverUrl.flatMap(URL.init), width: 46)
                    VStack(alignment: .leading, spacing: 3) {
                        Text(item.candidate.title).font(Theme.display(16)).foregroundStyle(Theme.ink).lineLimit(1)
                        Text(item.reason).font(.caption.weight(.medium)).foregroundStyle(Theme.accent).lineLimit(1)
                        if let rating = item.rating {
                            Text(rating.summary).font(.caption).foregroundStyle(Theme.inkMuted).lineLimit(1)
                        }
                    }
                    Spacer(minLength: 0)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            Button {
                busy.insert(item.key)
                Task {
                    await perform($error) { try await api.wantToRead(item) }
                    busy.remove(item.key)
                    withAnimation { picks.removeAll { $0.key == item.key } }
                    await shelf.refresh()
                }
            } label: {
                if busy.contains(item.key) { ProgressView().controlSize(.small) } else { Text("Want to read") }
            }
            .buttonStyle(.smallPill)
            .disabled(busy.contains(item.key))
        }
        .padding(.vertical, 8)
    }
}

/// "What readers say": Book Worms readers (numbers only), Open Library and Google Books,
/// each source named. Shows nothing when no source knows the book.
struct WhatReadersSayView: View {
    let api: AuroraAPI
    let bookId: UUID
    @State private var ratings: BookRatings?

    private static let pace = ["slow": "slow-paced", "medium": "medium-paced", "fast": "fast-paced"]

    var body: some View {
        Group {
            if let ratings, !ratings.isEmpty {
                VStack(alignment: .leading, spacing: 12) {
                    Text("What readers say").font(Theme.display(20)).foregroundStyle(Theme.ink)
                    VStack(alignment: .leading, spacing: 0) {
                        if let bw = ratings.bookWorms {
                            line(
                                value: bw.average.map { String(format: "%.1f★", $0) } ?? "\(bw.readers)",
                                label: bw.average != nil
                                    ? "from \(bw.ratingsCount) Book Worms \(bw.ratingsCount == 1 ? "rating" : "ratings")"
                                    : "Book Worms \(bw.readers == 1 ? "reader" : "readers")",
                                detail: describe(bw)
                            )
                        }
                        if let ol = ratings.openLibrary {
                            if ratings.bookWorms != nil { RowDivider() }
                            line(
                                value: ol.count > 0 ? String(format: "%.1f★", ol.average) : (ol.wantToRead ?? 0).formatted(),
                                label: ol.count > 0 ? "from \(ol.count.formatted()) ratings" : "want to read it",
                                detail: ol.count > 0 && (ol.wantToRead ?? 0) > 0 ? "\((ol.wantToRead ?? 0).formatted()) want to read it" : nil,
                                source: "Open Library",
                                link: URL(string: ol.url)
                            )
                        }
                        if let g = ratings.google {
                            if ratings.bookWorms != nil || ratings.openLibrary != nil { RowDivider() }
                            line(
                                value: String(format: "%.1f★", g.average),
                                label: "from \(g.count.formatted()) ratings",
                                detail: "Powered by Google",
                                source: "Google Books",
                                link: g.url.flatMap(URL.init)
                            )
                        }
                    }
                }
                .glassPanel()
            }
        }
        .task(id: bookId) { ratings = try? await api.bookRatings(bookId: bookId) }
    }

    private func describe(_ bw: BookRatings.BookWorms) -> String? {
        let words = bw.moods + [bw.pace.flatMap { Self.pace[$0] }].compactMap { $0 }
        return words.isEmpty ? nil : "Readers call it " + words.joined(separator: ", ")
    }

    private func line(value: String, label: String, detail: String?, source: String? = nil, link: URL? = nil) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text(value).font(Theme.display(24)).foregroundStyle(Theme.ink)
                Text(label).font(.subheadline).foregroundStyle(Theme.inkMuted)
            }
            HStack(spacing: 4) {
                if let detail { Text(detail) }
                if detail != nil && source != nil { Text("·") }
                if let source {
                    if let link { Link(source, destination: link).underline() } else { Text(source) }
                }
            }
            .font(.caption)
            .foregroundStyle(Theme.inkFaint)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.vertical, 10)
    }
}
