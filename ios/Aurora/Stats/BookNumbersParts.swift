import SwiftUI

/// "★ 4.1": an average, small, beside a count.
struct NumbersAverage: View {
    let stars: Double?
    var color: Color = Theme.inkMuted

    var body: some View {
        if let stars {
            HStack(spacing: 3) {
                Image(systemName: "star.fill").font(.caption2).foregroundStyle(Theme.accent)
                Text(NumbersWords.average(stars)).monospacedDigit().foregroundStyle(color)
            }
            .accessibilityElement()
            .accessibilityLabel("average \(NumbersWords.average(stars)) stars")
        }
    }
}

/// Where a row of the page leads: the books behind a number, or one book's own page.
enum NumbersLink: Hashable {
    case books(NumbersBooksRoute)
    case book(UUID)
}

/// A row of a card: what it is on the left, its answer on the right. With a link, the whole
/// row opens it.
struct NumbersFactRow: View {
    let label: String
    let value: String
    var average: Double? = nil
    /// Words in the accent color after the answer: "Rate them".
    var action: String? = nil
    var link: NumbersLink? = nil
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        switch link {
        case .books(let route)?:
            NavigationLink(value: route) { row(opens: true) }.buttonStyle(.plain)
        case .book(let id)?:
            NavigationLink(value: BookRoute(bookId: id)) { row(opens: true) }.buttonStyle(.plain)
        case nil:
            row(opens: false)
        }
    }

    private func row(opens: Bool) -> some View {
        // The answer goes under its label at the largest text sizes, where side by side both broke mid-word.
        let stacked = typeSize.isAccessibilitySize
        let layout = stacked
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 2))
            : AnyLayout(HStackLayout(alignment: .firstTextBaseline, spacing: 16))
        return layout {
            Text(label).font(.subheadline).foregroundStyle(Theme.inkMuted).layoutPriority(1)
            if !stacked { Spacer(minLength: 0) }
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                if !value.isEmpty {
                    Text(value)
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(Theme.ink)
                        .multilineTextAlignment(stacked ? .leading : .trailing)
                }
                // An average that is the answer itself reads like one; beside an answer it is quieter.
                NumbersAverage(stars: average, color: value.isEmpty ? Theme.ink : Theme.inkMuted)
                    .font(.subheadline.weight(value.isEmpty ? .semibold : .regular))
                if let action {
                    Text(action).font(.subheadline).foregroundStyle(Theme.accent).accentWords()
                }
                if opens {
                    Image(systemName: "chevron.right")
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(Theme.inkFaint)
                        .accessibilityHidden(true)
                }
            }
        }
        // Room from the lines around it once a long title wraps; one line is as tall as before.
        .padding(.vertical, 10)
        .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }
}

/// Upright bars, one for each rating or decade, tallest for the most books. A bar with books
/// behind it opens them; `mark` is the one the card talks about.
struct NumbersColumns: View {
    let groups: [NumbersGroup]
    /// What VoiceOver calls the chart.
    let label: String
    var mark: String? = nil
    /// What goes under a bar.
    let axis: (Int, NumbersGroup) -> String
    let route: (NumbersGroup) -> NumbersBooksRoute

    private let height: CGFloat = 144
    private let countSpace: CGFloat = 16

    var body: some View {
        HStack(alignment: .bottom, spacing: 0) {
            ForEach(Array(groups.enumerated()), id: \.element.key) { index, group in
                if group.books > 0 {
                    NavigationLink(value: route(group)) { column(index, group) }
                        .buttonStyle(.plain)
                        .accessibilityLabel("\(group.label): \(Words.counted(group.books, "book"))")
                        .accessibilityHint("Opens these books")
                } else {
                    column(index, group)
                        .accessibilityElement()
                        .accessibilityLabel("\(group.label): no books")
                }
            }
        }
        .frame(height: height)
        // A bar grows to its height when the year changes instead of jumping there.
        .fills(groups.map(\.books))
        .accessibilityElement(children: .contain)
        .accessibilityLabel(label)
    }

    private func column(_ index: Int, _ group: NumbersGroup) -> some View {
        VStack(spacing: 6) {
            GeometryReader { geo in
                let usable = max(0, geo.size.height - countSpace)
                VStack(spacing: 3) {
                    Spacer(minLength: 0)
                    if group.books > 0 {
                        Text("\(group.books)")
                            .font(.system(size: 11).monospacedDigit())
                            .foregroundStyle(Theme.inkMuted)
                            .lineLimit(1)
                            .fixedSize()
                    }
                    bar(group).frame(height: group.books > 0 ? max(6, usable * group.bar) : 3)
                }
                // Every bar stands on the same line.
                .frame(width: geo.size.width, height: geo.size.height, alignment: .bottom)
            }
            Text(axis(index, group))
                .font(.system(size: 11))
                .foregroundStyle(Theme.inkFaint)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
                .frame(height: 14)
        }
        // The bars keep a gap; a finger gets the whole column.
        .padding(.horizontal, 2)
        .frame(maxWidth: .infinity)
        .contentShape(Rectangle())
    }

    @ViewBuilder private func bar(_ group: NumbersGroup) -> some View {
        let shape = UnevenRoundedRectangle(topLeadingRadius: 6, bottomLeadingRadius: 3, bottomTrailingRadius: 3, topTrailingRadius: 6)
        if group.books == 0 {
            shape.fill(Theme.surfaceSunken)
        } else if group.key == mark {
            shape.fill(Theme.auroraVertical)
        } else {
            shape.fill(Theme.accent.opacity(0.45))
        }
    }
}

/// A row with a bar under it: a genre, a length. Opens its books.
struct NumbersBarRow: View {
    let group: NumbersGroup
    var showsAverage = true
    let route: NumbersBooksRoute

    var body: some View {
        if group.books > 0 {
            NavigationLink(value: route) { row }
                .buttonStyle(.plain)
                .accessibilityHint("Opens these books")
        } else {
            row
        }
    }

    private var row: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .firstTextBaseline, spacing: 10) {
                Text(group.label)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(Theme.ink)
                    .lineLimit(2)
                    .multilineTextAlignment(.leading)
                Spacer(minLength: 8)
                Text(Words.counted(group.books, "book"))
                    .font(.subheadline)
                    .monospacedDigit()
                    .foregroundStyle(Theme.inkMuted)
                    .fixedSize()
                if showsAverage { NumbersAverage(stars: group.average).font(.subheadline) }
            }
            // The count beside it says the same to VoiceOver.
            AuroraProgressBar(fraction: group.bar).accessibilityHidden(true)
        }
        .padding(.vertical, 12)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }
}

/// An author's row: their name and count, and the covers of what was read.
struct NumbersAuthorRow: View {
    let group: NumbersGroup
    let library: [String: NumbersBook]
    let route: NumbersBooksRoute

    var body: some View {
        let covers = Array(group.ids.compactMap { library[$0] }.prefix(4))
        NavigationLink(value: route) {
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(group.label)
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(Theme.ink)
                        .lineLimit(2)
                        .multilineTextAlignment(.leading)
                    HStack(spacing: 10) {
                        Text(Words.counted(group.books, "book")).monospacedDigit().foregroundStyle(Theme.inkMuted)
                        NumbersAverage(stars: group.average)
                    }
                    .font(.subheadline)
                }
                Spacer(minLength: 8)
                HStack(spacing: 4) {
                    ForEach(covers) { book in
                        BookCoverView(title: book.title, author: book.authors.first, url: book.coverURL, width: 24)
                    }
                }
                .accessibilityHidden(true)
            }
            .padding(.vertical, 10)
            .contentShape(Rectangle())
            .accessibilityElement(children: .combine)
        }
        .buttonStyle(.plain)
        .accessibilityHint("Opens these books")
    }
}

/// A card that ranks the same things two ways: genres or authors, most read or highest rated.
/// It shows the first five rows, and the rest once asked.
struct NumbersRankedCard<Row: View, Footer: View>: View {
    let title: String
    let most: [NumbersGroup]
    let best: [NumbersGroup]
    /// What to say when nothing was read, and when nothing has enough rated books yet.
    let mostEmpty: String?
    let bestEmpty: String
    /// The button that shows the rest, for a list of this many.
    let more: (Int) -> String
    let row: (NumbersGroup) -> Row
    let footer: Footer

    init(
        title: String, most: [NumbersGroup], best: [NumbersGroup], mostEmpty: String? = nil, bestEmpty: String,
        more: @escaping (Int) -> String, @ViewBuilder row: @escaping (NumbersGroup) -> Row, @ViewBuilder footer: () -> Footer
    ) {
        self.title = title
        self.most = most
        self.best = best
        self.mostEmpty = mostEmpty
        self.bestEmpty = bestEmpty
        self.more = more
        self.row = row
        self.footer = footer()
    }

    private enum Order: String, CaseIterable, Identifiable {
        case most, best
        var id: String { rawValue }
        var label: String { self == .most ? "Most read" : "Highest rated" }
    }

    private let first = 5
    @State private var order = Order.most
    /// The lists opened in full.
    @State private var opened: Set<Order> = []

    var body: some View {
        let list = order == .most ? most : best
        let shown = opened.contains(order) ? list : Array(list.prefix(first))
        VStack(alignment: .leading, spacing: 12) {
            // The picker keeps its own width and the row its smallest gap, so "Authors" has the room
            // on the folded Duo that "Genres" has: a few points decided which sat beside its picker.
            SectionHeaderRow(spacing: 0) {
                Text(title).font(Theme.display(20)).foregroundStyle(Theme.ink).accessibilityAddTraits(.isHeader)
            } trailing: {
                Picker("\(title) by", selection: $order) {
                    ForEach(Order.allCases) { Text($0.label).tag($0) }
                }
                .pickerStyle(.segmented)
                .fixedSize()
            }
            if list.isEmpty {
                if let empty = order == .most ? mostEmpty : bestEmpty {
                    Text(empty).font(.subheadline).foregroundStyle(Theme.inkMuted)
                }
            } else {
                VStack(alignment: .leading, spacing: 0) {
                    ForEach(Array(shown.enumerated()), id: \.element.key) { index, group in
                        if index > 0 { RowDivider() }
                        row(group)
                    }
                }
                if list.count > first, !opened.contains(order) {
                    Button {
                        Motion.run { _ = opened.insert(order) }
                    } label: {
                        Text(more(list.count)).font(.footnote).foregroundStyle(Theme.accent).accentWords()
                            .frame(minHeight: 44)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
            }
            footer
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .glassPanel()
    }
}

/// The few lines that lead to the page: on Stats, and in the Reading panel of a profile.
/// Rows only, so each place gives them its own card and its own link.
struct NumbersTeaserRows: View {
    let teaser: NumbersTeaser
    let words: NumbersWords

    /// "You read most in 2026", "Reads most" for all time.
    private var readsMost: String {
        guard let year = teaser.scope.year else { return words.readsMost }
        return "\(words.readsMost) in \(String(year))"
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            if !teaser.genres.isEmpty {
                VStack(alignment: .leading, spacing: 8) {
                    Text(readsMost)
                        .font(.subheadline)
                        .foregroundStyle(Theme.inkMuted)
                    FlowLayout(spacing: 6) {
                        ForEach(teaser.genres) { genre in
                            HStack(spacing: 6) {
                                Text(genre.label).fontWeight(.semibold).foregroundStyle(Theme.ink)
                                Text("\(genre.books)").monospacedDigit().foregroundStyle(Theme.inkMuted)
                            }
                            .font(.subheadline)
                            .padding(.horizontal, 12)
                            .padding(.vertical, 5)
                            .overlay(Capsule().stroke(Theme.line))
                            .accessibilityElement()
                            .accessibilityLabel("\(genre.label): \(Words.counted(genre.books, "book"))")
                        }
                    }
                }
                .padding(.vertical, 10)
            }
            if let author = teaser.author {
                if !teaser.genres.isEmpty { RowDivider() }
                NumbersFactRow(label: "Most read author", value: author.name)
            }
            if let average = teaser.average {
                if !teaser.genres.isEmpty || teaser.author != nil { RowDivider() }
                NumbersFactRow(label: "Average rating", value: "", average: average)
            }
        }
    }
}
