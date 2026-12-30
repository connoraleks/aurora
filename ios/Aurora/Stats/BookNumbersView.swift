import SwiftUI

/// The answers already loaded, so the page of the books behind a number (and the page itself,
/// on the way back) is there at once and then catches up with the website.
@MainActor
enum NumbersMemory {
    private static var pages: [String: ReaderNumbers] = [:]

    /// By who is signed in as well: what one account may see of a reader is not another's.
    private static func key(_ api: AuroraAPI, _ route: NumbersRoute, _ scope: String?) -> String {
        "\(api.placeOwner ?? "") \(route.reader?.id.uuidString ?? "me") \(scope ?? "")"
    }

    static func page(_ api: AuroraAPI, _ route: NumbersRoute, scope: String?) -> ReaderNumbers? {
        pages[key(api, route, scope)]
    }

    /// Under what was asked for and under what was answered: no scope asks for the website's pick.
    static func keep(_ page: ReaderNumbers, _ api: AuroraAPI, _ route: NumbersRoute, asked scope: String?) {
        pages[key(api, route, scope)] = page
        pages[key(api, route, page.numbers.scope.param)] = page
    }
}

/// Your books in numbers, or a friend's: one reader's finished books by rating, genre, author,
/// decade and length, for a year or for all time. The website's /stats/numbers is the same page
/// from the same answer (`/api/v1/numbers`); nothing is counted here.
struct BookNumbersView: View {
    let api: AuroraAPI
    let route: NumbersRoute
    /// "all" or a year. Nil until the reader picks one: the website's own pick.
    @State private var scope: String?
    @State private var page: ReaderNumbers?
    @State private var failed = false
    @Environment(DeepLinks.self) private var links
    @Environment(\.dynamicTypeSize) private var typeSize

    init(api: AuroraAPI, route: NumbersRoute) {
        self.api = api
        self.route = route
        _scope = State(initialValue: route.scope)
        _page = State(initialValue: NumbersMemory.page(api, route, scope: route.scope))
    }

    private var words: NumbersWords { NumbersWords(route) }

    var body: some View {
        ScrollView {
            Group {
                if let page {
                    if page.numbers.all.books == 0, page.numbers.years.isEmpty {
                        nothingFinished
                    } else {
                        content(page)
                    }
                } else if failed {
                    TryAgainView(message: "Couldn't load \(words.mine ? "your" : "these") books in numbers.") { await load() }
                        .frame(maxWidth: .infinity)
                        .padding(.top, 60)
                } else {
                    LoadingPanels(heights: [96, 96, 260, 260])
                }
            }
            .padding(.horizontal, 20)
            .padding(.bottom, 32)
            .readableColumn(splitsAtCrease: true)
        }
        .ambientBackground()
        .scrollContentBackground(.hidden)
        .navigationTitle(words.title)
        .usageScreen("Books in numbers")
        .floatingNavigationBar()
        .refreshable { await load() }
        // Again each time the page comes back, and for each year picked: a book just rated counts.
        .task(id: scope) { await load() }
    }

    private func load() async {
        let asked = scope
        do {
            let fresh = try await api.bookNumbers(reader: route.reader?.id, scope: asked)
            NumbersMemory.keep(fresh, api, route, asked: asked)
            guard asked == scope, !Task.isCancelled else { return }
            Motion.run { page = fresh }
            failed = false
        } catch {
            // What is showing stays; only a page with nothing to show says it failed.
            if !Task.isCancelled { failed = page == nil }
        }
    }

    private func books(_ page: ReaderNumbers, _ chart: BookNumbers.Chart, _ key: String = "") -> NumbersBooksRoute {
        NumbersBooksRoute(numbers: NumbersRoute(reader: route.reader, scope: page.numbers.scope.param), chart: chart, key: key)
    }

    // MARK: The page

    /// One column when flat. Half open like a book: the year, the totals, ratings and genres on
    /// the left; authors, decades and length on the right.
    private func content(_ page: ReaderNumbers) -> some View {
        PageColumns(flat: .stacked(spacing: 20)) {
            VStack(alignment: .leading, spacing: 20) {
                scopeRow(page)
                totals(page)
                ratings(page).boxed()
                genres(page).boxed()
            }
        } trailing: {
            VStack(alignment: .leading, spacing: 20) {
                authors(page).boxed()
                if !page.numbers.decades.bars.isEmpty { decades(page).boxed() }
                length(page).boxed()
            }
        }
    }

    private var nothingFinished: some View {
        ContentUnavailableView {
            Label("Nothing finished yet", systemImage: "books.vertical")
        } description: {
            Text(words.nothingFinished).foregroundStyle(Theme.secondaryText)
        } actions: {
            if words.mine {
                Button("Go to your library") { links.go(.shelf) }.buttonStyle(.pill)
            }
        }
        .padding(.top, 60)
    }

    /// The latest year, all time, or an earlier year. The first two are pills; the years before
    /// sit in a menu, so ten years of reading don't make ten pills.
    @ViewBuilder private func scopeRow(_ page: ReaderNumbers) -> some View {
        let numbers = page.numbers
        if page.datesShown, let latest = numbers.years.first {
            let earlier = Array(numbers.years.dropFirst())
            let onEarlier = numbers.scope.year.map { $0 != latest } ?? false
            FlowLayout(spacing: 8) {
                Button(String(latest)) { scope = String(latest) }
                    .buttonStyle(.smallPill(selected: numbers.scope.year == latest))
                    .accessibilityAddTraits(numbers.scope.year == latest ? .isSelected : [])
                Button("All time") { scope = "all" }
                    .buttonStyle(.smallPill(selected: numbers.scope.isAll))
                    .accessibilityAddTraits(numbers.scope.isAll ? .isSelected : [])
                if !earlier.isEmpty {
                    Menu {
                        Picker("Earlier years", selection: Binding<Int?> {
                            onEarlier ? numbers.scope.year : nil
                        } set: { year in
                            if let year { scope = String(year) }
                        }) {
                            ForEach(earlier, id: \.self) { Text(String($0)).tag(Int?.some($0)) }
                        }
                        .pickerStyle(.inline)
                        .labelsHidden()
                    } label: {
                        HStack(spacing: 6) {
                            Text(onEarlier ? numbers.scope.label : "Earlier years")
                            Image(systemName: "chevron.up.chevron.down").font(.caption2.weight(.semibold))
                        }
                        .modifier(SmallPillLook(selected: onEarlier))
                    }
                    .accessibilityLabel(onEarlier ? "\(numbers.scope.label). Choose another year" : "Earlier years")
                }
            }
            .accessibilityElement(children: .contain)
            .accessibilityLabel("Which books")
        } else if let name = words.name {
            Text("All time. \(name) keeps when they read each book to themselves.")
                .font(.subheadline)
                .foregroundStyle(Theme.inkMuted)
        }
    }

    /// Four totals, two to a row; one to a row at the largest text sizes.
    private func totals(_ page: ReaderNumbers) -> some View {
        let numbers = page.numbers
        let row = typeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 12))
            : AnyLayout(HStackLayout(spacing: 12))
        return VStack(spacing: 12) {
            row {
                NavigationLink(value: books(page, .all)) {
                    StatTile(label: "Books finished", value: Words.formatCount(numbers.all.books), hint: "See them")
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Books finished: \(Words.formatCount(numbers.all.books))")
                .accessibilityHint("Opens these books")
                StatTile(label: "Average rating", value: numbers.all.average.map(NumbersWords.average) ?? "None")
            }
            // Equal-height tiles: each fills the row's tallest.
            .fixedSize(horizontal: false, vertical: true)
            row {
                StatTile(label: "Pages in those books", value: Words.formatCount(numbers.pages))
                StatTile(label: "Listened", value: DateFormatting.hours(numbers.seconds))
            }
            .fixedSize(horizontal: false, vertical: true)
        }
    }

    private func heading(_ title: String, _ note: String? = nil) -> some View {
        SectionHeaderRow {
            Text(title).font(Theme.display(20)).foregroundStyle(Theme.ink).accessibilityAddTraits(.isHeader)
        } trailing: {
            if let note { Text(note).font(.footnote).foregroundStyle(Theme.inkMuted) }
        }
    }

    // MARK: The cards

    private func ratings(_ page: ReaderNumbers) -> some View {
        let ratings = page.numbers.ratings
        return VStack(alignment: .leading, spacing: 12) {
            heading("Ratings", "\(Words.formatCount(ratings.rated)) rated")
            if ratings.rated > 0 {
                NumbersColumns(groups: ratings.bars, label: "Books by rating, half a star to five stars", mark: ratings.most?.key) { index, _ in
                    // Whole stars only under the bars: ten labels don't fit a phone.
                    index == 0 ? "½" : index % 2 == 1 ? String((index + 1) / 2) : ""
                } route: { books(page, .rating, $0.key) }
            } else {
                Text(words.nothingRated).font(.subheadline).foregroundStyle(Theme.inkMuted)
            }
            VStack(spacing: 0) {
                if let most = ratings.most {
                    RowDivider()
                    NumbersFactRow(label: words.givesMost, value: most.label, link: .books(books(page, .rating, most.key)))
                }
                if ratings.rated > 0 {
                    RowDivider()
                    NumbersFactRow(label: "Five stars", value: ratings.five.books > 0 ? Words.counted(ratings.five.books, "book") : "None yet",
                                   link: ratings.five.books > 0 ? .books(books(page, .rating, ratings.five.key)) : nil)
                }
                if ratings.unrated.books > 0 {
                    RowDivider()
                    NumbersFactRow(label: "Not rated yet", value: Words.counted(ratings.unrated.books, "book"),
                                   action: words.mine ? "Rate them" : nil, link: .books(books(page, .rating, ratings.unrated.key)))
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .glassPanel()
    }

    private func genres(_ page: ReaderNumbers) -> some View {
        let genres = page.numbers.genres
        return NumbersRankedCard(
            title: "Genres", most: genres.most, best: genres.best,
            mostEmpty: "No genres known yet.", bestEmpty: "A genre is ranked here once three of its books are rated.",
            more: { "Show all \($0) genres" }
        ) { group in
            NumbersBarRow(group: group, route: books(page, .genre, group.key))
        } footer: {
            if let none = genres.none {
                NavigationLink(value: books(page, .genre, none.key)) {
                    (Text("\(Words.counted(none.books, "book has", "books have")) no genre yet. ").foregroundStyle(Theme.inkMuted)
                        + Text(words.mine ? "Sort them" : "See them").foregroundStyle(Theme.accent).fontWeight(.semibold))
                        .font(.subheadline)
                        .multilineTextAlignment(.leading)
                        .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }
    }

    private func authors(_ page: ReaderNumbers) -> some View {
        let authors = page.numbers.authors
        return NumbersRankedCard(
            title: "Authors", most: authors.most, best: authors.best,
            bestEmpty: "An author is ranked here once two of their books are rated.",
            more: { _ in "Show more authors" }
        ) { group in
            NumbersAuthorRow(group: group, library: page.numbers.library, route: books(page, .author, group.key))
        } footer: {
            VStack(spacing: 0) {
                RowDivider()
                NumbersFactRow(label: words.authorsRead, value: Words.formatCount(authors.count))
                if let fresh = authors.fresh, fresh.books > 0 {
                    RowDivider()
                    NumbersFactRow(label: words.newAuthors, value: Words.formatCount(fresh.books), link: .books(books(page, .author, fresh.key)))
                }
            }
        }
    }

    private func decades(_ page: ReaderNumbers) -> some View {
        let decades = page.numbers.decades
        // The decade with the most books is the one in the aurora.
        let most = decades.bars.max { $0.books < $1.books }
        return VStack(alignment: .leading, spacing: 12) {
            heading("Decades", "when the books first came out")
            NumbersColumns(groups: decades.bars, label: "Books by the decade they first came out", mark: most?.key) { _, group in
                group.label
            } route: { books(page, .decade, $0.key) }
            VStack(spacing: 0) {
                if let best = decades.best {
                    RowDivider()
                    NumbersFactRow(label: words.ratedHighest, value: best.label, average: best.average, link: .books(books(page, .decade, best.key)))
                }
                if let oldest = decades.oldest {
                    RowDivider()
                    fact("Oldest", oldest)
                }
                if let newest = decades.newest, newest.id != decades.oldest?.id {
                    RowDivider()
                    fact("Newest", newest)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .glassPanel()
    }

    private func length(_ page: ReaderNumbers) -> some View {
        let length = page.numbers.length
        return VStack(alignment: .leading, spacing: 12) {
            heading("Length", length.averagePages.map { "average \(Words.formatCount($0)) pages" })
            VStack(alignment: .leading, spacing: 0) {
                ForEach(Array(length.bars.enumerated()), id: \.element.key) { index, group in
                    if index > 0 { RowDivider() }
                    NumbersBarRow(group: group, showsAverage: false, route: books(page, .length, group.key))
                }
                if let longest = length.longest {
                    RowDivider()
                    fact("Longest", longest)
                }
                if !length.formats.isEmpty {
                    RowDivider()
                    formats(page, length.formats)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .glassPanel()
    }

    /// A book named as an answer ("Frankenstein, 1818"), opening its page.
    private func fact(_ label: String, _ fact: NumbersFact) -> some View {
        NumbersFactRow(label: label, value: "\(fact.title), \(fact.detail)", link: fact.bookId.map(NumbersLink.book))
    }

    /// "18 paper · 14 ebook · 10 audiobook", each opening its books.
    private func formats(_ page: ReaderNumbers, _ formats: [NumbersGroup]) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(words.howRead).font(.subheadline).foregroundStyle(Theme.inkMuted)
            FlowLayout(spacing: 8) {
                ForEach(formats) { format in
                    NavigationLink(value: books(page, .format, format.key)) {
                        Text("\(Words.formatCount(format.books)) \(format.label.lowercased())")
                    }
                    .buttonStyle(.smallPill)
                    .accessibilityHint("Opens these books")
                }
            }
        }
        .padding(.vertical, 10)
    }
}
