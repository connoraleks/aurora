import SwiftUI

/// Library → Discover: a Filter button (genre and length in a sheet), "Tune your picks", a
/// large swipeable "Picked for you" card, and rows of suggestions, each saying why it's here.
/// Matches the website's /shelf/discover. With `like` set it shows "More like this" for that
/// book instead (the website's /shelf/discover/like); `embedded` is the quiet version at the
/// foot of a book's page (the website's MoreLikeBook). With `club` set it's the rows on that
/// club's wishlists: what suits you from the others' lists, then what each of them wants. With
/// `award` set it's that award's books, year by year (AwardView has the choices above them).
struct DiscoverSection: View {
    let api: AuroraAPI
    var like: MoreLikeRef?
    var embedded = false
    var club: UUID?
    /// The club's page came in, with the words about your own list.
    var onClubPage: (ClubWishlistPage) -> Void = { _ in }
    var award: AwardQuery?
    /// The award's page came in, with its prizes, decades and how many you've read.
    var onAwardPage: (AwardPage) -> Void = { _ in }
    /// "Want to read" went through.
    var onWanted: () -> Void = {}
    /// The genre it opens on (a genre chip on a book's page).
    var startsOn: String? = nil
    @Environment(ShelfModel.self) private var shelf
    @Environment(DeepLinks.self) private var links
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
    @State private var filtering = false
    @State private var showInfo = false
    /// The account's "Picked for you" switch as this phone last heard it (Settings → Privacy).
    @AppStorage(AppearancePrefs.weeklyPicksKey) private var weeklyPicks = true
    @State private var rating: Suggestion?
    @State private var newKeys: Set<String> = []
    /// Rows opened with "See all".
    @State private var expanded: Set<String> = []
    @State private var featuredKey: String?
    @State private var width: CGFloat = 0
    /// Small print under a club's rows.
    @State private var clubNote: String?

    /// Cards a row shows before "See all" (the website's ROW_PREVIEW).
    private static let preview = 8
    /// Big cards to swipe through at the top.
    private static let featuredLimit = 10
    /// From this width (the unfolded Duo, iPad) the big card sits beside the first two rows.
    private static let sideBySide: CGFloat = 640

    private var genreChips: [String] {
        var slugs: [String] = []
        for g in [genre].compactMap({ $0 }) + taste.genres + Genres.popular where !slugs.contains(g) && !taste.avoidGenres.contains(g) {
            slugs.append(g)
        }
        return slugs
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 28) {
            if club != nil || award != nil {
                EmptyView()
            } else if like == nil {
                VStack(alignment: .leading, spacing: 0) {
                    toolbar
                    // While looking around, not while narrowing down by genre or length.
                    if genre == nil, length == nil { PickVoteCallout(api: api) { opened = BookRoute(bookId: $0) } }
                }
            } else if !embedded {
                Text("Books about the same things, then more by the same author.")
                    .font(.subheadline)
                    .foregroundStyle(Theme.inkMuted)
            }

            if let notice {
                Text(notice)
                    .font(.footnote.weight(.medium))
                    .foregroundStyle(Theme.accent)
                    .transition(.opacity)
            }

            if club != nil {
                clubRows
            } else if embedded {
                // On a book's page: just the rows, or nothing at all.
                ForEach(Array((rows ?? []).enumerated()), id: \.element.rowKey) { i, row in
                    rowView(i == 0 && !row.title.hasPrefix("More by")
                        ? SuggestionRow(id: row.id, title: "More like this", note: row.note, items: row.items)
                        : row)
                }
            } else if let rows {
                if rows.isEmpty {
                    if genre != nil || length != nil {
                        VStack(alignment: .leading, spacing: 14) {
                            EmptyNote("Nothing matches yet", detail: "Try another genre or length.")
                            FlowLayout(spacing: 10) {
                                Button("Clear filters") {
                                    genre = nil
                                    length = nil
                                }
                                .buttonStyle(.pill)
                                Button("Find a book") { links.pending = .findBook }
                                    .buttonStyle(.pillSecondary)
                            }
                        }
                        .glassPanel()
                    } else if like != nil {
                        EmptyNote("Nothing similar found", detail: "Open Library didn't have close matches for this one.").glassPanel()
                    } else {
                        VStack(spacing: 14) {
                            EmptyNote("No suggestions yet", detail: "Rate a few books you've loved, tune your picks, or add friends, and suggestions will start showing up here.")
                            Button("Find a book") { links.pending = .findBook }
                                .buttonStyle(.pill)
                        }
                        .frame(maxWidth: .infinity)
                        .glassPanel()
                    }
                } else {
                    rowsView(rows)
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
        .onGeometryChange(for: CGFloat.self, of: { $0.size.width }) { width = $0 }
        .task {
            guard rows == nil else { return }
            if let startsOn, genre == nil {
                // Setting it reloads.
                genre = startsOn
            } else {
                await load()
            }
        }
        .onChange(of: genre) { Task { await reload() } }
        .onChange(of: length) { Task { await reload() } }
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
        .sheet(isPresented: $filtering) {
            DiscoverFilterSheet(genre: $genre, length: $length, genres: genreChips)
        }
        .sheet(item: $rating) { item in
            QuickRatingSheet(title: item.candidate.title) { value in
                rating = nil
                markRead(item, rating: value)
            }
            .presentationDetents([.height(260)])
            // Swiping down leaves without marking it read ("Skip" still marks it): show the grabber.
            .presentationDragIndicator(.visible)
        }
        .errorAlert($error)
    }

    /// One Filter button and the filters in use, in place of two sideways rows of chips
    /// (which ran under the iPhone Duo's side status column). Wraps when it doesn't fit.
    private var toolbar: some View {
        let active = (genre == nil ? 0 : 1) + (length == nil ? 0 : 1)
        return FlowLayout(spacing: 8) {
            Button { filtering = true } label: {
                HStack(spacing: 6) {
                    Image(systemName: "line.3.horizontal.decrease")
                    Text("Filter")
                    if active > 0 {
                        Text("\(active)")
                            .font(.caption2.weight(.bold))
                            .foregroundStyle(Theme.primaryInk)
                            .frame(minWidth: 18, minHeight: 18)
                            .background(Circle().fill(Theme.primary))
                    }
                }
            }
            .buttonStyle(.smallPill)
            .accessibilityLabel(active > 0 ? "Filter, \(active) on" : "Filter")
            if let g = genre {
                activePill(Genres.label(g)) { genre = nil }
            }
            if let l = length {
                activePill(l.label) { length = nil }
            }
            Button("Tune your picks") { tuning = true }
                .buttonStyle(.smallPill)
            NavigationLink("Awards", value: AwardsRoute())
                .buttonStyle(.smallPill)
            Button { showInfo = true } label: {
                Image(systemName: "info.circle")
                    .imageScale(.large)
                    // Grows with the pills beside it, but no further (it overflowed its frame).
                    .dynamicTypeSize(...DynamicTypeSize.accessibility1)
                    .frame(minWidth: 32, minHeight: 32)
            }
            .foregroundStyle(Theme.inkFaint)
            .accessibilityLabel("Where suggestions come from")
            .popover(isPresented: $showInfo) {
                Text("Ratings and popular books come from Open Library. Friends' picks only include people whose library you can already see. " + Self.picksNote(on: weeklyPicks))
                    .font(.footnote)
                    .foregroundStyle(Theme.inkMuted)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(16)
                    .frame(width: 280)
                    .presentationCompactAdaptation(.popover)
            }
        }
    }

    /// The last line of the "Where suggestions come from" note. The website says the same.
    static func picksNote(on: Bool) -> String {
        on
            ? "Picked for you is chosen by Claude from your library each week. You can switch it off in Settings, under Privacy."
            : "Picked for you is off. Turn it on in Settings, under Privacy."
    }

    private func activePill(_ label: String, clear: @escaping () -> Void) -> some View {
        Button(action: clear) {
            HStack(spacing: 6) {
                Text(label)
                Image(systemName: "xmark").font(.caption2.weight(.bold))
            }
        }
        .buttonStyle(.smallPill(selected: true))
        .accessibilityLabel("Remove filter: \(label)")
    }

    func load() async {
        do {
            if let club {
                let page = try await api.clubWishlistPage(clubId: club)
                rows = page.rows
                clubNote = page.note
                onClubPage(page)
            } else if let award {
                let page = try await api.award(award)
                rows = page.rows
                onAwardPage(page)
            } else if let like {
                rows = try await api.moreLike(like)
            } else {
                async let t = try? api.taste()
                async let r = api.discover(genre: genre, length: length)
                let loaded = try await r
                taste = await t ?? ReaderTaste()
                rows = loaded
            }
            // An award's list is the same for everyone: nothing on it is news.
            newKeys = award != nil ? [] : SeenSuggestions.markNew(rows?.flatMap { $0.items.map(\.key) } ?? [])
            failed = false
        } catch {
            failed = rows == nil
        }
        let everyRound = (try? await api.openRounds()) ?? []
        // On a club's page, only that club's vote.
        rounds = everyRound.filter { club == nil || $0.clubId == club }
    }

    @ViewBuilder private var clubRows: some View {
        if let rows {
            ForEach(rows, id: \.rowKey) { rowView($0) }
            if let clubNote {
                Text(clubNote).font(.footnote).foregroundStyle(Theme.inkMuted)
                    .fixedSize(horizontal: false, vertical: true)
            }
        } else if failed {
            Text("Couldn't load what the others want to read. Pull down to try again.")
                .font(.footnote).foregroundStyle(Theme.inkMuted)
        } else {
            ProgressView("Finding books you might like…").frame(maxWidth: .infinity)
        }
    }

    private func reload() async {
        rows = nil
        await load()
    }

    /// The big card on top: Claude's picks, or until there are some, friends' favourites.
    @ViewBuilder private func rowsView(_ rows: [SuggestionRow]) -> some View {
        let featured = like == nil ? (rows.first { $0.id == "picked" } ?? rows.first { $0.id == "friends" }) : nil
        let rest = rows.filter { $0.rowKey != featured?.rowKey }
        if let featured, width >= Self.sideBySide {
            HStack(alignment: .top, spacing: 24) {
                featuredView(featured)
                    .frame(width: min(400, width * 0.42))
                VStack(alignment: .leading, spacing: 28) {
                    ForEach(rest.prefix(2), id: \.rowKey) { rowView($0, bleed: false) }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            ForEach(rest.dropFirst(2), id: \.rowKey) { rowView($0) }
        } else {
            if let featured { featuredView(featured) }
            ForEach(rest, id: \.rowKey) { rowView($0) }
        }
    }

    private func featuredView(_ row: SuggestionRow) -> some View {
        let items = Array(row.items.prefix(Self.featuredLimit))
        let current = items.firstIndex { $0.key == featuredKey } ?? 0
        return VStack(alignment: .leading, spacing: 10) {
            Text(row.title).font(Theme.display(22)).foregroundStyle(Theme.ink)
                .accessibilityAddTraits(.isHeader)
            // Stays inside the page's margins: no bleed into the Duo's status column.
            ScrollView(.horizontal, showsIndicators: false) {
                // On iOS 17 `scrollPosition(id:)` only follows a lazy stack: with a plain HStack
                // the page dots stayed on the first card. iOS 18 keeps the plain stack, which
                // stays the tallest card's height instead of resizing as you page.
                if #available(iOS 18.0, *) {
                    HStack(alignment: .top, spacing: 12) { featuredCards(items, row: row) }
                        .scrollTargetLayout()
                } else {
                    LazyHStack(alignment: .top, spacing: 12) { featuredCards(items, row: row) }
                        .scrollTargetLayout()
                }
            }
            .scrollTargetBehavior(.viewAligned)
            .scrollPosition(id: $featuredKey)
            if items.count > 1 {
                HStack(spacing: 6) {
                    ForEach(items.indices, id: \.self) { i in
                        Circle()
                            .fill(i == current ? Theme.ink : Theme.inkFaint.opacity(0.4))
                            .frame(width: 6, height: 6)
                    }
                }
                .frame(maxWidth: .infinity)
                .accessibilityHidden(true)
            }
            if let note = row.note {
                Text(note).font(.caption).foregroundStyle(Theme.inkFaint)
            }
        }
    }

    /// The big cards, one per page of the Picked for you carousel.
    private func featuredCards(_ items: [Suggestion], row: SuggestionRow) -> some View {
        ForEach(Array(items.enumerated()), id: \.element.key) { i, item in
            FeaturedSuggestionCard(
                item: item,
                eyebrow: items.count > 1 ? "\(i + 1) of \(items.count)" : row.title,
                busy: busy.contains(item.key),
                added: added.contains(item.key),
                rounds: rounds,
                onOpen: { open(item) },
                onWant: { item.onShelf ? startReading(item) : want(item) },
                onRead: { rating = item },
                onMoreLike: { moreLike = item },
                onSuggest: { suggest(item, to: $0) },
                onDismiss: { dismiss(item, as: $0) }
            )
            .containerRelativeFrame(.horizontal)
            .id(item.key)
        }
    }

    /// A row: a sideways strip of the first few cards, or every card in a grid after "See all".
    /// `bleed` lets the strip run to the screen's left edge (never the right: on the iPhone Duo
    /// that's the status column); off beside the big card, where it would run under it.
    private func rowView(_ row: SuggestionRow, bleed: Bool = true) -> some View {
        let all = expanded.contains(row.rowKey)
        return VStack(alignment: .leading, spacing: 10) {
            SectionHeaderRow(alignment: .lastTextBaseline) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(row.title).font(Theme.display(22)).foregroundStyle(Theme.ink)
                        .accessibilityAddTraits(.isHeader)
                    if let note = row.note {
                        Text(note).font(.footnote).foregroundStyle(Theme.inkFaint).lineLimit(1)
                    }
                }
            } trailing: {
                if row.id == "awards" {
                    // The row is a taste of a page of its own.
                    NavigationLink("All awards", value: AwardsRoute())
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(Theme.accent)
                } else if row.items.count > Self.preview {
                    Button(all ? "Show less" : "See all \(row.items.count)") {
                        Motion.run {
                            if all { expanded.remove(row.rowKey) } else { expanded.insert(row.rowKey) }
                        }
                    }
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(Theme.accent)
                }
            }
            if all {
                // Laid out up front (not lazy), so the page knows its real height.
                CoverGrid(minimum: 130, maximum: 180, eager: true) {
                    ForEach(row.items) { card($0, width: nil) }
                }
            } else {
                ScrollView(.horizontal, showsIndicators: false) {
                    strip(row)
                        .padding(.leading, bleed ? 20 : 0)
                        .scrollTargetLayout()
                }
                .scrollTargetBehavior(.viewAligned)
                .padding(.leading, bleed ? -20 : 0)
            }
        }
    }

    /// A lazy strip is as tall as the first cards it draws. On a club's lists only some books have a
    /// reason, so one further along can be taller: those are laid out up front.
    @ViewBuilder private func strip(_ row: SuggestionRow) -> some View {
        let cards = ForEach(row.items.prefix(row.id == "awards" ? row.items.count : Self.preview)) { card($0, width: 140) }
        if club != nil {
            HStack(alignment: .top, spacing: 14) { cards }
        } else {
            LazyHStack(alignment: .top, spacing: 14) { cards }
        }
    }

    private func card(_ item: Suggestion, width: CGFloat?) -> some View {
        SuggestionCardView(
            item: item,
            isNew: newKeys.contains(item.key),
            busy: busy.contains(item.key),
            added: added.contains(item.key),
            rounds: rounds,
            width: width,
            onOpen: { open(item) },
            onWant: { item.onShelf ? startReading(item) : want(item) },
            onRead: { rating = item },
            onMoreLike: { moreLike = item },
            onSuggest: { suggest(item, to: $0) },
            onDismiss: { dismiss(item, as: $0) }
        )
        // Cards are a cover's width: past xxxLarge the title, author and reason were each cut
        // to a few letters ("Trea-sure-…").
        .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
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
                if let club {
                    try await api.wantToRead(item, inClub: club)
                } else {
                    try await api.wantToRead(item)
                }
                added.insert(item.key)
                Haptics.success()
                onWanted()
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
                await settle(item)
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
                await settle(item)
                show("Added \(item.candidate.title) to your read books.")
            }
            await shelf.refresh()
        }
    }

    private func suggest(_ item: Suggestion, to round: OpenRound) {
        Task {
            await perform($error) {
                try await api.nominate(roundId: round.id, candidate: item.candidate, pitch: club == nil ? "Found in Discover" : "From our wishlists")
                show("Suggested \(item.candidate.title) to \(round.clubName).")
            }
        }
    }

    private func dismiss(_ item: Suggestion, as choice: DismissChoice) {
        let before = rows ?? []
        Motion.run { remove(item) }
        Task {
            guard await performed($error, { try await api.dismissSuggestion(item, as: choice) }) else {
                Motion.run { rows = rows?.puttingBack(item, as: before) }
                return
            }
            ShelfUndo.shared.show(choice.note(pages: item.pageCount, author: item.candidate.authors.first)) {
                try await api.undoDismissSuggestion(item)
                Motion.run { rows = rows?.puttingBack(item, as: before) }
            }
        }
    }

    private func show(_ text: String) {
        Motion.run { notice = text }
        Task {
            try? await Task.sleep(for: .seconds(4))
            Motion.run { if notice == text { notice = nil } }
        }
    }

    /// A book that went on the shelf leaves the suggestions. An award's list stays whole, and
    /// says where you have it.
    private func settle(_ item: Suggestion) async {
        if award != nil { await load() } else { Motion.run { remove(item) } }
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
            DiscoverSection(api: api, like: MoreLikeRef(item))
                .padding(.horizontal, 20)
                .padding(.bottom, 32)
                .frame(maxWidth: 900)
                .frame(maxWidth: .infinity)
        }
        .scrollContentBackground(.hidden)
        .ambientBackground()
        .navigationTitle("More like \(item.candidate.title)")
        .usageScreen("Discover")
        .navigationBarTitleDisplayMode(.inline)
    }
}

/// Discover narrowed to a genre: its own page, so Back returns to the book whose genre you
/// tapped. The website's is /shelf/discover?genre=…
struct GenreDiscoverView: View {
    let api: AuroraAPI
    let genre: String

    var body: some View {
        ScrollView {
            DiscoverSection(api: api, startsOn: genre)
                .padding(.horizontal, 20)
                .padding(.bottom, 32)
                .frame(maxWidth: 900)
                .frame(maxWidth: .infinity)
        }
        .scrollContentBackground(.hidden)
        .ambientBackground()
        .navigationTitle("Discover")
        .usageScreen("Discover")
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

/// One suggestion: cover with a "+" for Want to read, the title, why it's here, and a faint
/// line of facts. Long-press for the rest (I've read it, More like this, Not for me...).
struct SuggestionCardView: View {
    let item: Suggestion
    var isNew = false
    var busy = false
    var added = false
    var rounds: [OpenRound] = []
    /// Fixed in a sideways row; nil fills a grid column.
    var width: CGFloat? = 140
    let onOpen: () -> Void
    let onWant: () -> Void
    var onRead: () -> Void = {}
    var onMoreLike: () -> Void = {}
    var onSuggest: (OpenRound) -> Void = { _ in }
    let onDismiss: (DismissChoice) -> Void

    private var c: BookCandidate { item.candidate }

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            Button(action: onOpen) {
                BookCoverView(title: c.title, author: c.authors.first, url: c.coverUrl.flatMap(URL.init), width: width)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Open \(c.title)")
            .overlay(alignment: .topLeading) {
                if isNew {
                    Text("NEW")
                        .font(.caption2.weight(.bold))
                        .foregroundStyle(Theme.accentInk)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(Capsule().fill(Theme.accent))
                        .padding(6)
                        .allowsHitTesting(false)
                        .accessibilityLabel("New suggestion")
                }
            }
            .overlay(alignment: .topTrailing) {
                if let place = item.shelfLabel {
                    Text(place)
                        .font(.caption2.weight(.bold))
                        .foregroundStyle(Theme.ink)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 4)
                        .background(Theme.frost, in: Capsule())
                        .overlay(Capsule().stroke(.white.opacity(0.25), lineWidth: 1))
                        .onCard()
                        .padding(6)
                        .allowsHitTesting(false)
                } else {
                    CoverAddButton(symbol: item.onShelf ? "play.fill" : "plus", busy: busy, added: added,
                                   spoken: added ? "On your list" : item.onShelf ? "Start reading \(item.candidate.title)" : "Want to read \(item.candidate.title)",
                                   action: onWant)
                }
            }
            // The rest behind a ⋯ you can see, in the same corner as on the website. Holding
            // the card still opens the same menu.
            .overlay(alignment: .bottomTrailing) {
                Menu {
                    SuggestionMenuItems(item: item, rounds: rounds, onRead: onRead, onMoreLike: onMoreLike, onSuggest: onSuggest, onDismiss: onDismiss)
                } label: {
                    Image(systemName: "ellipsis")
                        .font(.system(size: 13, weight: .bold))
                        .foregroundStyle(Theme.ink)
                        .frame(width: 30, height: 30)
                        .background(Theme.frost, in: Circle())
                        .overlay(Circle().stroke(.white.opacity(0.25), lineWidth: 1))
                        .onCard()
                        // A 44pt tap target around the 30pt circle, as for the "+" above it.
                        .padding(7)
                        .contentShape(Rectangle())
                        .padding(-1)
                }
                .accessibilityLabel("More options for \(c.title)")
            }

            Text(c.title)
                // Display sizes follow the app-wide text size, not the card's cap, so it is capped here too.
                .font(Theme.display(16, upTo: .extraExtraExtraLarge))
                .foregroundStyle(Theme.ink)
                .lineLimit(2)
                .padding(.top, 3)
            if !c.authors.isEmpty {
                Text(c.authors.joined(separator: ", "))
                    .font(.footnote)
                    .foregroundStyle(Theme.inkMuted)
                    .lineLimit(1)
            }
            if !item.reason.isEmpty {
                Text(item.reason)
                    .font(.caption.weight(.medium))
                    .foregroundStyle(item.runnerUp ? Theme.inkMuted : Theme.accent)
                    .lineLimit(2)
            }
            if let social = item.social {
                Text(social).font(.caption).foregroundStyle(Theme.inkMuted).lineLimit(2)
            }
            if let meta = item.meta {
                Text(meta).font(.caption).foregroundStyle(Theme.inkFaint).lineLimit(1)
            }
        }
        .frame(width: width, alignment: .leading)
        .frame(maxWidth: width == nil ? .infinity : nil, alignment: .leading)
        .contentShape(.contextMenuPreview, RoundedRectangle(cornerRadius: 12, style: .continuous))
        .contextMenu {
            SuggestionMenuItems(item: item, rounds: rounds, onRead: onRead, onMoreLike: onMoreLike, onSuggest: onSuggest, onDismiss: onDismiss)
        }
    }
}

/// The round button on a cover, in Discover and on an author's page: "+" for Want to read, or
/// ▶ Start reading for a book already on the list.
struct CoverAddButton: View {
    var symbol = "plus"
    let busy: Bool
    var added = false
    let spoken: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            // The plus shrinks away under the spinner, and the check grows in where it was.
            ZStack {
                if busy {
                    ProgressView().controlSize(.small).tint(Theme.primaryInk)
                } else {
                    Image(systemName: added ? "checkmark" : symbol)
                        .font(.system(size: 13, weight: .bold))
                        .transition(.scale(scale: 0.4).combined(with: .opacity))
                }
            }
            .settles(on: busy)
            .foregroundStyle(added ? Theme.accentInk : Theme.primaryInk)
            .frame(width: 30, height: 30)
            .background(Circle().fill(added ? Theme.accent : Theme.primary))
            .shadow(color: .black.opacity(0.25), radius: 3, y: 1)
            // A 44pt tap target around the 30pt circle (drawn where the 42pt one was).
            .padding(7)
            .contentShape(Rectangle())
            .padding(-1)
        }
        .buttonStyle(.plain)
        .disabled(busy || added)
        .accessibilityLabel(spoken)
    }
}

/// "Picked for you" (or a friend's favourite) large, with room for the whole reason.
struct FeaturedSuggestionCard: View {
    let item: Suggestion
    let eyebrow: String
    var busy = false
    var added = false
    var rounds: [OpenRound] = []
    let onOpen: () -> Void
    let onWant: () -> Void
    var onRead: () -> Void = {}
    var onMoreLike: () -> Void = {}
    var onSuggest: (OpenRound) -> Void = { _ in }
    let onDismiss: (DismissChoice) -> Void

    private var c: BookCandidate { item.candidate }

    var body: some View {
        HStack(alignment: .top, spacing: 16) {
            Button(action: onOpen) {
                BookCoverView(title: c.title, author: c.authors.first, url: c.coverUrl.flatMap(URL.init), width: 96)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Open \(c.title)")
            VStack(alignment: .leading, spacing: 4) {
                Text(eyebrow.uppercased())
                    .font(.caption2.weight(.semibold))
                    .tracking(1)
                    .foregroundStyle(Theme.accent)
                Text(c.title)
                    .font(Theme.display(20))
                    .foregroundStyle(Theme.ink)
                    .lineLimit(3)
                if let line = ([c.authors.joined(separator: ", ")].filter { !$0.isEmpty } + [item.meta].compactMap { $0 })
                    .joined(separator: " · ").nilIfEmpty {
                    Text(line).font(.caption).foregroundStyle(Theme.inkFaint).lineLimit(1)
                }
                Text(item.reason)
                    .font(.subheadline)
                    .foregroundStyle(Theme.ink)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.top, 2)
                if let social = item.social {
                    Text(social).font(.caption).foregroundStyle(Theme.inkMuted)
                }
                HStack(spacing: 10) {
                    Button(action: onWant) {
                        if busy {
                            ProgressView().controlSize(.small)
                        } else {
                            Text(added ? "On your list" : item.onShelf ? "Start reading" : "Want to read")
                        }
                    }
                    .buttonStyle(.smallPill(selected: !added))
                    .disabled(busy || added)
                    Menu {
                        SuggestionMenuItems(item: item, rounds: rounds, onRead: onRead, onMoreLike: onMoreLike, onSuggest: onSuggest, onDismiss: onDismiss)
                    } label: {
                        Image(systemName: "ellipsis.circle")
                            .imageScale(.large)
                            .frame(minWidth: 32, minHeight: 32)
                    }
                    .foregroundStyle(Theme.inkMuted)
                    .accessibilityLabel("More options for \(c.title)")
                }
                .padding(.top, 6)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .glassPanel(padding: 16)
        // Holding the big card opens the same menu as its ⋯, as on the small cards. The lifted
        // copy is the cover and title only: with the whole card lifted the menu ran off the
        // bottom of a folded screen.
        .contentShape(.contextMenuPreview, RoundedRectangle(cornerRadius: 14, style: .continuous))
        .contextMenu {
            SuggestionMenuItems(item: item, rounds: rounds, onRead: onRead, onMoreLike: onMoreLike, onSuggest: onSuggest, onDismiss: onDismiss)
        } preview: {
            AddBookMenuPreview(title: c.title, author: c.authors.first, coverURL: c.coverUrl.flatMap(URL.init))
        }
    }
}

/// What a suggestion's ⋯ offers, and holding its card: everything in
/// one list, as on the website (src/components/suggestion-menu.tsx), never a menu in a menu.
struct SuggestionMenuItems: View {
    let item: Suggestion
    var rounds: [OpenRound] = []
    var onRead: () -> Void = {}
    var onMoreLike: () -> Void = {}
    var onSuggest: (OpenRound) -> Void = { _ in }
    let onDismiss: (DismissChoice) -> Void

    var body: some View {
        if !item.onShelf, item.shelfLabel == nil {
            Button("I've read it", systemImage: "checkmark.circle", action: onRead)
        }
        Button("More like this", systemImage: "sparkles", action: onMoreLike)
        ForEach(rounds) { r in
            Button("Suggest to \(r.clubName)", systemImage: "person.3") { onSuggest(r) }
        }
        if !item.whole {
            Section("Not for me") {
                Button("Not interested", systemImage: "hand.thumbsdown") { onDismiss(.notInterested) }
                if !item.genres.isEmpty {
                    Button("Not my kind of book", systemImage: "books.vertical") { onDismiss(.notMyKind) }
                }
                if let pages = item.pageCount, pages >= 300 {
                    Button("Too long (under \(pages) pages)", systemImage: "ruler") { onDismiss(.tooLong) }
                }
                if let author = item.candidate.authors.first {
                    Button("Not \(author)", systemImage: "person.slash") { onDismiss(.notThisAuthor) }
                }
                Button("Not now", systemImage: "clock") { onDismiss(.notNow) }
            }
        }
    }
}

/// Discover's filters: genre and length chips that wrap, in a sheet.
struct DiscoverFilterSheet: View {
    @Binding var genre: String?
    @Binding var length: LengthFilter?
    let genres: [String]
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 24) {
                    group("Genre") {
                        FlowLayout(spacing: 8) {
                            chip("All genres", on: genre == nil) { genre = nil }
                            ForEach(genres, id: \.self) { g in
                                chip(Genres.label(g), on: genre == g) { genre = genre == g ? nil : g }
                            }
                        }
                    }
                    group("Length") {
                        FlowLayout(spacing: 8) {
                            chip("Any length", on: length == nil) { length = nil }
                            ForEach(LengthFilter.allCases) { l in
                                chip(l.label, on: length == l) { length = length == l ? nil : l }
                                    .accessibilityHint(l.note)
                            }
                        }
                    }
                }
                .padding(20)
            }
            .themedSheet()
            .navigationTitle("Filter")
            .navigationBarTitleDisplayMode(.inline)
            .sheetCloseToolbarItem(.trailing)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    if genre != nil || length != nil {
                        Button("Clear") {
                            genre = nil
                            length = nil
                        }
                    }
                }
            }
        }
        .sheetClose("Done")
        .presentationDetents([.medium, .large])
        .followsAppTheme()
    }

    private func group(_ title: String, @ViewBuilder content: () -> some View) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(title.uppercased())
                .font(.caption.weight(.semibold))
                .tracking(1)
                .foregroundStyle(Theme.inkFaint)
            content()
        }
    }

    private func chip(_ label: String, on: Bool, action: @escaping () -> Void) -> some View {
        Button(label, action: action)
            .buttonStyle(.smallPill(selected: on))
            .accessibilityAddTraits(on ? .isSelected : [])
    }
}

private extension String {
    var nilIfEmpty: String? { isEmpty ? nil : self }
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
            .themedForm()
            .navigationTitle("Tune your picks")
            .navigationBarTitleDisplayMode(.inline)
            .sheetCloseToolbarItem()
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    ConfirmButton("Save") { save() }.disabled(saving)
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
        .sheetClose("Cancel")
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
                    .modifier(OnCardWhen(filled: !on))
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
    @State private var asking = false

    var body: some View {
        Group {
            if !picks.isEmpty {
                VStack(alignment: .leading, spacing: 12) {
                    HStack {
                        Text("Find your next read").font(Theme.display(22)).foregroundStyle(Theme.ink)
                        Spacer()
                        Button("See more") { links.go(.discover) }
                            .font(.subheadline)
                            .foregroundStyle(Theme.inkMuted)
                    }
                    VStack(spacing: 0) {
                        ForEach(picks) { item in
                            row(item)
                            if item.key != picks.last?.key { RowDivider() }
                        }
                    }
                    RowDivider()
                    Button("Let friends pick") { asking = true }
                        .buttonStyle(.smallPill)
                }
                .glassPanel()
            }
        }
        .task { await load() }
        .navigationDestination(item: $opened) { route in
            BookRouteView(api: api, bookId: route.bookId)
        }
        .sheet(isPresented: $asking) { PickVoteSheet(api: api) { opened = BookRoute(bookId: $0) } }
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
                    Motion.run { picks.removeAll { $0.key == item.key } }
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
