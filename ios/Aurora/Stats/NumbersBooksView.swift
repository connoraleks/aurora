import SwiftUI

/// The books behind one number of Your books in numbers ("Fantasy in 2026"), best rated first
/// unless asked otherwise. The website's …/numbers/books is the same list from the same answer.
struct NumbersBooksView: View {
    let api: AuroraAPI
    let route: NumbersBooksRoute
    @State private var page: ReaderNumbers?
    @State private var failed = false
    @State private var order = NumbersOrder.rating

    init(api: AuroraAPI, route: NumbersBooksRoute) {
        self.api = api
        self.route = route
        _page = State(initialValue: NumbersMemory.page(api, route.numbers, scope: route.numbers.scope))
    }

    var body: some View {
        ScrollView {
            Group {
                if let page, let group = page.numbers.group(route.chart, route.key) {
                    list(page, group)
                } else if page != nil {
                    // A book re-rated or re-filed since: the number this page was opened from is gone.
                    EmptyNote("Nothing here now", detail: "These books are counted somewhere else now. Go back to see where.").glassPanel()
                } else if failed {
                    TryAgainView(message: "Couldn't load these books.") { await load() }
                        .frame(maxWidth: .infinity)
                        .padding(.top, 60)
                } else {
                    LoadingPanels(heights: [320])
                }
            }
            .padding(.horizontal, 20)
            .padding(.bottom, 32)
            .readableColumn()
        }
        .ambientBackground()
        .scrollContentBackground(.hidden)
        .navigationTitle(page?.numbers.group(route.chart, route.key)?.heading ?? "")
        .navigationBarTitleDisplayMode(.inline)
        .usageScreen("Books in numbers")
        .refreshable { await load() }
        // Again each time the page comes back, so a book just rated moves to its place.
        .task { await load() }
    }

    private func load() async {
        do {
            let fresh = try await api.bookNumbers(reader: route.numbers.reader?.id, scope: route.numbers.scope)
            NumbersMemory.keep(fresh, api, route.numbers, asked: route.numbers.scope)
            guard !Task.isCancelled else { return }
            Motion.run { page = fresh }
            failed = false
        } catch {
            if !Task.isCancelled { failed = page == nil }
        }
    }

    private func list(_ page: ReaderNumbers, _ group: NumbersGroup) -> some View {
        let books = page.books(of: group, by: order)
        // One author's books lead on to everything they wrote.
        let author = route.chart == .author && route.key != "new" ? group.label : nil
        return VStack(alignment: .leading, spacing: 16) {
            Text(group.line).font(.subheadline).foregroundStyle(Theme.inkMuted)
            VStack(alignment: .leading, spacing: 0) {
                SectionHeaderRow {
                    Text(Words.counted(books.count, "book")).font(Theme.display(20)).foregroundStyle(Theme.ink)
                        .accessibilityAddTraits(.isHeader)
                } trailing: {
                    orderMenu
                }
                .padding(.bottom, 8)
                ForEach(Array(books.enumerated()), id: \.element.id) { index, book in
                    if index > 0 { RowDivider() }
                    NumbersBookRow(book: book, showsYear: page.numbers.scope.isAll)
                }
                if let author {
                    RowDivider()
                    NavigationLink(value: AuthorRoute(name: author)) {
                        MoreLabel("Everything by \(author)")
                            .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .glassPanel()
        }
    }

    /// A pill with the order chosen, opening the others.
    private var orderMenu: some View {
        Menu {
            Picker("Order", selection: $order) {
                ForEach(NumbersOrder.allCases) { Text($0.label).tag($0) }
            }
            .pickerStyle(.inline)
            .labelsHidden()
        } label: {
            HStack(spacing: 6) {
                Text(order.label)
                Image(systemName: "chevron.up.chevron.down").font(.caption2.weight(.semibold))
            }
            .modifier(SmallPillLook())
        }
        .accessibilityLabel("Order: \(order.label)")
    }
}

/// One finished book in such a list: its cover and title (both open its page), who wrote it,
/// its stars and the day it was finished.
private struct NumbersBookRow: View {
    let book: NumbersBook
    /// All time names the year too: "Finished Mar 2, 2025".
    let showsYear: Bool

    private var finished: String? {
        guard let day = book.finishedOn, let text = DateFormatting.monthDay(day) else { return nil }
        return showsYear ? "Finished \(text), \(day.prefix(4))" : "Finished \(text)"
    }

    var body: some View {
        if let bookId = book.bookId {
            // Held, the row opens the book's menu, as it does wherever a row stands for a book.
            row(bookId).bookMenu(bookId: bookId, title: book.title, author: book.authors.first, coverURL: book.coverURL)
        }
    }

    private func row(_ bookId: UUID) -> some View {
        HStack(alignment: .center, spacing: 14) {
            // The title beside it says the book and opens the same page, so VoiceOver skips the cover.
            BookPageLink(bookId: bookId, fromCover: true) {
                BookCoverView(title: book.title, author: book.authors.first, url: book.coverURL, width: 48)
            }
            .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 3) {
                BookTitleLink(bookId: bookId, title: book.title, size: 17)
                if !book.authors.isEmpty { AuthorLinks(authors: book.authors, font: .footnote) }
                FlowLayout(spacing: 10) {
                    if let stars = book.stars {
                        Stars(rating: stars, size: 12)
                    } else {
                        Text("Not rated")
                    }
                    if let when = finished { Text(when) }
                }
                .font(.footnote)
                .foregroundStyle(Theme.inkMuted)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(.vertical, 10)
    }
}
