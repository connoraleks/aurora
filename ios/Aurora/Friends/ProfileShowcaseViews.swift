import SwiftUI

// Showcases and favorites on a profile, and their sections of Customize your page.
// The rules are in Domain/ProfileShowcase.swift; the website's are src/components/profile-showcase.tsx
// and src/app/(app)/profile/customize/showcase-editor.tsx.

/// Chips that wrap onto new lines; a chip wider than the row is held to the row's width.
private struct ChipRows: Layout {
    var spacing: CGFloat = 8

    private func rows(width: CGFloat, subviews: Subviews) -> (frames: [CGRect], height: CGFloat) {
        var frames: [CGRect] = []
        var x: CGFloat = 0, y: CGFloat = 0, rowHeight: CGFloat = 0
        for view in subviews {
            let size = view.sizeThatFits(ProposedViewSize(width: width, height: nil))
            let w = min(size.width, width)
            if x + w > width, x > 0 {
                x = 0
                y += rowHeight + spacing
                rowHeight = 0
            }
            frames.append(CGRect(x: x, y: y, width: w, height: size.height))
            x += w + spacing
            rowHeight = max(rowHeight, size.height)
        }
        return (frames, y + rowHeight)
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let width = proposal.width ?? 320
        return CGSize(width: width, height: rows(width: width, subviews: subviews).height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let frames = rows(width: bounds.width, subviews: subviews).frames
        for (view, frame) in zip(subviews, frames) {
            view.place(at: CGPoint(x: bounds.minX + frame.minX, y: bounds.minY + frame.minY),
                       proposal: ProposedViewSize(width: frame.width, height: frame.height))
        }
    }
}

/// Covers in even columns: four across, six when there's room. Laid out eagerly, because a
/// lazy grid inside the profile's stack sizes its rows from estimates and throws the page off.
private struct ShelfCoverGrid: Layout {
    var spacing: CGFloat = 12
    var rowSpacing: CGFloat = 14

    private func columns(_ width: CGFloat) -> (count: Int, width: CGFloat) {
        let count = width >= 520 ? 6 : 4
        return (count, min(140, (width - spacing * CGFloat(count - 1)) / CGFloat(count)))
    }

    private func rowHeights(_ subviews: Subviews, count: Int, columnWidth: CGFloat) -> [CGFloat] {
        stride(from: 0, to: subviews.count, by: count).map { start in
            subviews[start..<min(start + count, subviews.count)]
                .map { $0.sizeThatFits(ProposedViewSize(width: columnWidth, height: nil)).height }
                .max() ?? 0
        }
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let width = proposal.width ?? 320
        let grid = columns(width)
        let heights = rowHeights(subviews, count: grid.count, columnWidth: grid.width)
        return CGSize(width: width, height: heights.reduce(0, +) + rowSpacing * CGFloat(max(0, heights.count - 1)))
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let grid = columns(bounds.width)
        let heights = rowHeights(subviews, count: grid.count, columnWidth: grid.width)
        var y = bounds.minY
        for (row, height) in heights.enumerated() {
            for column in 0..<grid.count {
                let index = row * grid.count + column
                guard index < subviews.count else { break }
                subviews[index].place(
                    at: CGPoint(x: bounds.minX + CGFloat(column) * (grid.width + spacing), y: y),
                    anchor: .topLeading,
                    proposal: ProposedViewSize(width: grid.width, height: nil)
                )
            }
            y += height + rowSpacing
        }
    }
}

/// The answer cards: one under another on a phone, side by side at equal height when the
/// page is wide (an iPad), like the website.
private struct PromptCards: Layout {
    var spacing: CGFloat = 12

    private func sideBySide(_ width: CGFloat, _ subviews: Subviews) -> Bool { width >= 600 && subviews.count > 1 }

    private func columnWidth(_ width: CGFloat, _ subviews: Subviews) -> CGFloat {
        (width - spacing * CGFloat(subviews.count - 1)) / CGFloat(subviews.count)
    }

    private func heights(_ subviews: Subviews, width: CGFloat) -> [CGFloat] {
        subviews.map { $0.sizeThatFits(ProposedViewSize(width: width, height: nil)).height }
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let width = proposal.width ?? 320
        guard !subviews.isEmpty else { return CGSize(width: width, height: 0) }
        if sideBySide(width, subviews) {
            return CGSize(width: width, height: heights(subviews, width: columnWidth(width, subviews)).max() ?? 0)
        }
        return CGSize(width: width, height: heights(subviews, width: width).reduce(0, +) + spacing * CGFloat(subviews.count - 1))
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        guard !subviews.isEmpty else { return }
        if sideBySide(bounds.width, subviews) {
            let w = columnWidth(bounds.width, subviews)
            let tallest = heights(subviews, width: w).max() ?? 0
            for (index, view) in subviews.enumerated() {
                view.place(at: CGPoint(x: bounds.minX + CGFloat(index) * (w + spacing), y: bounds.minY), anchor: .topLeading,
                           proposal: ProposedViewSize(width: w, height: tallest))
            }
        } else {
            var y = bounds.minY
            for (view, height) in zip(subviews, heights(subviews, width: bounds.width)) {
                view.place(at: CGPoint(x: bounds.minX, y: y), anchor: .topLeading, proposal: ProposedViewSize(width: bounds.width, height: height))
                y += height + spacing
            }
        }
    }
}

/// The small capital label over a group ("AUTHORS", "FEATURED REVIEW"), in the page's accent.
private struct Eyebrow: View {
    let text: String
    let theme: PageTheme

    var body: some View {
        Text(text.uppercased()).font(.caption2.weight(.semibold)).tracking(1.2).foregroundStyle(theme.tint)
    }
}

// MARK: - On the profile

/// A favorite's books leaning on each other, the first in front. The name beside it says what
/// they are.
private struct CoverStack: View {
    let books: [SpaceBook]
    let width: CGFloat
    /// How much of each book shows past the one in front of it.
    let step: CGFloat

    var body: some View {
        ZStack(alignment: .leading) {
            ForEach(Array(books.enumerated()), id: \.element.id) { index, book in
                BookCoverView(title: book.title, author: book.authors.first, url: book.coverURL, width: width, lit: true,
                              shadowStrength: index == 0 ? 1 : 0.4)
                    .offset(x: CGFloat(index) * step)
                    .zIndex(Double(-index))
            }
        }
        .padding(.trailing, CGFloat(books.count - 1) * step)
        .accessibilityHidden(true)
    }
}

/// A favorite author's portrait, or their books when the catalog has no photo of them. Both are as
/// tall, so a row with some of each lines up.
private struct AuthorPortrait: View {
    let author: FavoriteBooks.Stack
    let answer: AuthorPortraits.Answer
    @State private var photo: UIImage?
    @State private var failed = false

    private static let size: CGFloat = 84
    private var url: URL? { if case .photo(let url) = answer { url } else { nil } }
    private var showsBooks: Bool { answer == .noPhoto || failed }

    var body: some View {
        // Smaller where the column can't hold four books at full size.
        ViewThatFits(in: .horizontal) {
            piece(cover: 56, step: 14)
            piece(cover: 48, step: 12)
        }
        .task(id: url) {
            guard let url else { return }
            let pixels = CoverImages.maxPixels(forWidth: Self.size)
            failed = false
            photo = CoverImages.cached(url, maxPixels: pixels, detail: .catalog)
            guard photo == nil else { return }
            let loaded = await CoverImages.image(for: url, maxPixels: pixels, detail: .catalog)
            guard !Task.isCancelled else { return }
            photo = loaded
            failed = loaded == nil
        }
    }

    private func piece(cover: CGFloat, step: CGFloat) -> some View {
        Group {
            if showsBooks {
                CoverStack(books: author.books, width: cover, step: step)
            } else {
                Color.clear
                    .frame(width: cover * 1.5, height: cover * 1.5)
                    .background { Circle().fill(Theme.accentSoft) }
                    // A tall photo is cut at the bottom: the face is near the top.
                    .overlay(alignment: .top) {
                        if let photo { Image(uiImage: photo).resizable().scaledToFill() }
                    }
                    .pictureCircle()
                    .accessibilityHidden(true)
            }
        }
        // As wide as four books whatever it shows, so everyone in a row gets the same size.
        .frame(width: cover + 3 * step, alignment: .leading)
    }
}

/// Favorite authors as portraits (or a stack of the reader's own books by them), series as
/// stacks of the reader's own books, then the genres as one quiet line. A favorite with no book on the shelf (or a shelf you can't see) is a name.
struct FavoritesPanelView: View {
    let api: AuroraAPI
    let favorites: Favorites
    /// The books behind them.
    let books: FavoriteBooks
    let genres: [String]
    let isMe: Bool
    let theme: PageTheme
    let filterProfanity: Bool
    /// A series' books in the bookcase below; nil when the bookcase isn't on the page.
    var seriesPage: ((String) -> ProfileStackRoute)?
    var onEdit: () -> Void = {}
    @Environment(\.dynamicTypeSize) private var typeSize
    /// What the catalog said about the authors' photos.
    @State private var portraits = AuthorPortraits.known

    private var hasAny: Bool { !(favorites.authors.isEmpty && favorites.series.isEmpty && genres.isEmpty) }

    private func shown(_ text: String) -> String { DiscussionCopy.display(text, filter: filterProfanity) }

    var body: some View {
        if hasAny || isMe {
            VStack(alignment: .leading, spacing: 14) {
                HStack(alignment: .firstTextBaseline) {
                    Text("Favorites").font(theme.font.font(22)).foregroundStyle(Theme.ink).accessibilityAddTraits(.isHeader)
                    Spacer()
                    if isMe {
                        Button(hasAny ? "Change" : "Add", action: onEdit)
                            .font(.footnote.weight(.semibold))
                            .foregroundStyle(.pageAccent)
                            .frame(minHeight: 44)
                            .accessibilityLabel(hasAny ? "Change favorites" : "Add favorites")
                    }
                }
                if hasAny {
                    // A thin line between authors, series and genres, whichever of them there are.
                    ForEach(Array(groups.enumerated()), id: \.offset) { index, group in
                        if index > 0 { Divider().overlay(Theme.line) }
                        group
                    }
                } else {
                    Text("The authors, series and genres you love. You can also answer a few questions, feature a review or a shelf, and put it all in your own order.")
                        .font(.footnote).foregroundStyle(Theme.inkMuted)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .glassPanel()
            .task(id: books.authors.map(\.name)) {
                await AuthorPortraits.look(for: books.authors.map(\.name), api: api)
                if !Task.isCancelled { portraits = AuthorPortraits.known }
            }
        }
    }

    private var groups: [AnyView] {
        var out: [AnyView] = []
        if !books.authors.isEmpty { out.append(authorStacks.boxed()) }
        if !books.series.isEmpty { out.append(seriesStacks.boxed()) }
        if !(books.otherAuthors.isEmpty && books.otherSeries.isEmpty) { out.append(others.boxed()) }
        if !genres.isEmpty {
            out.append(Text(genres.map(shown).joined(separator: ", "))
                .font(.subheadline).foregroundStyle(Theme.inkMuted)
                .accessibilityLabel("Favorite genres: \(genres.map(shown).joined(separator: ", "))")
                .boxed())
        }
        return out
    }

    /// Three across on a phone, all five when there's room; one under another at accessibility
    /// sizes. Each opens the author's page, as on the website.
    private var authorStacks: some View {
        CoverGridLayout(minimum: typeSize.isAccessibilitySize ? 10_000 : 89, maximum: .infinity, spacing: 12, rowSpacing: 18) {
            ForEach(books.authors) { author in
                NavigationLink(value: AuthorRoute(name: author.name)) {
                    VStack(alignment: .leading, spacing: 8) {
                        AuthorPortrait(author: author, answer: portraits[author.name] ?? .waiting)
                        VStack(alignment: .leading, spacing: 1) {
                            Text(shown(author.name)).font(.subheadline.weight(.semibold)).foregroundStyle(Theme.ink)
                                .multilineTextAlignment(.leading)
                                .fixedSize(horizontal: false, vertical: true)
                            Text(author.detail).font(.caption).foregroundStyle(Theme.inkMuted)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityHint("Opens this author's books")
            }
        }
    }

    /// One to a row on a phone, two when there's room.
    private var seriesStacks: some View {
        CoverGridLayout(minimum: 250, maximum: .infinity, spacing: 16, rowSpacing: 16) {
            ForEach(books.series) { series in
                if let seriesPage {
                    NavigationLink(value: seriesPage(series.key)) { seriesRow(series) }
                        .buttonStyle(.plain)
                        .accessibilityHint("Opens this series")
                } else {
                    seriesRow(series)
                }
            }
        }
    }

    private func seriesRow(_ series: FavoriteBooks.Stack) -> some View {
        // Beside each other, or one over the other at accessibility sizes.
        let row = typeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 10))
            : AnyLayout(HStackLayout(spacing: 16))
        return row {
            CoverStack(books: series.books, width: 46, step: series.books.count > 3 ? 22 : 28)
            VStack(alignment: .leading, spacing: 2) {
                Eyebrow(text: "Series", theme: theme)
                Text(shown(series.name)).font(.callout.weight(.semibold)).foregroundStyle(Theme.ink)
                    .multilineTextAlignment(.leading)
                    .fixedSize(horizontal: false, vertical: true)
                Text(series.detail).font(.caption).foregroundStyle(Theme.inkMuted)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }

    private var others: some View {
        VStack(alignment: .leading, spacing: 14) {
            if !books.otherAuthors.isEmpty { otherAuthors }
            if !books.otherSeries.isEmpty {
                VStack(alignment: .leading, spacing: 8) {
                    Eyebrow(text: "Series", theme: theme)
                    ChipRows {
                        ForEach(books.otherSeries, id: \.self) { Chip(text: shown($0)) }
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("Series: \(books.otherSeries.map(shown).joined(separator: ", "))")
            }
        }
    }

    private var otherAuthors: some View {
        VStack(alignment: .leading, spacing: 8) {
            Eyebrow(text: books.authors.isEmpty ? "Authors" : "Also", theme: theme)
            ChipRows {
                ForEach(books.otherAuthors, id: \.self) { name in
                    NavigationLink(value: AuthorRoute(name: name)) {
                        Chip(text: shown(name))
                            .padding(.vertical, 8)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    // A 44 pt tap area. Half its extra room stays, so lines of chips sit far
                    // enough apart not to share a tap.
                    .padding(.vertical, -4)
                    .accessibilityHint("Opens this author's books")
                }
            }
            .padding(.vertical, -4)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// The owner's answers to the questions they picked.
struct PromptsPanelView: View {
    let prompts: [PromptAnswer]
    let theme: PageTheme
    let filterProfanity: Bool

    var body: some View {
        if !prompts.isEmpty {
            PromptCards {
                ForEach(prompts) { prompt in
                    VStack(alignment: .leading, spacing: 6) {
                        Eyebrow(text: prompt.key.label, theme: theme)
                        Text(DiscussionCopy.display(prompt.answer, filter: filterProfanity))
                            .font(theme.font.font(18, weight: .medium))
                            .foregroundStyle(Theme.ink)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                    .glassPanel()
                    .accessibilityElement(children: .combine)
                }
            }
        }
    }
}

/// One review the owner chose to show, with the rest on the book's page when it's long.
/// The cover and title lead; the words run the card's full width underneath.
struct FeaturedReviewView: View {
    let review: FeaturedReview
    /// The owner looking at their own page: "Change" instead of "Report review".
    let isMe: Bool
    let theme: PageTheme
    let filterProfanity: Bool
    /// Off on your own page wherever it can't be edited either (nothing to report on yourself).
    var showsReport = true
    var onEdit: () -> Void = {}
    var onReport: () -> Void = {}
    @State private var revealed = false

    var body: some View {
        let excerpt = ProfileShowcaseRules.reviewExcerpt(review.review)
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .center, spacing: 14) {
                NavigationLink(value: BookRoute(bookId: review.book.id)) {
                    BookCoverView(title: review.book.title, author: review.book.authors.first,
                                  url: review.book.coverURL, width: 64, lit: true)
                }
                .zoomsFromCover(of: review.book.id)
                .bookMenu(bookId: review.book.id, title: review.book.title, author: review.book.authors.first,
                          coverURL: review.book.coverURL)
                .accessibilityLabel(review.book.title)
                VStack(alignment: .leading, spacing: 5) {
                    Eyebrow(text: "Featured review", theme: theme)
                    Text(review.book.title).font(theme.font.font(22)).foregroundStyle(Theme.ink).lineLimit(3)
                        .accessibilityAddTraits(.isHeader)
                    if !review.book.authors.isEmpty {
                        Text(review.book.authors.joined(separator: ", ")).font(.subheadline).foregroundStyle(Theme.inkMuted)
                    }
                    if let rating = review.rating { Stars(rating: rating) }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            if review.hasSpoilers && !revealed {
                Button("Contains spoilers. Show review") { revealed = true }
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(.pageAccent)
                    .frame(minHeight: 44)
            } else {
                Text(DiscussionCopy.display(excerpt.text, filter: filterProfanity))
                    .foregroundStyle(Theme.ink)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
                if excerpt.cut {
                    NavigationLink(value: BookRoute(bookId: review.book.id)) {
                        Text("Read the full review").font(.footnote.weight(.semibold)).foregroundStyle(.pageAccent).frame(minHeight: 44)
                    }
                    .buttonStyle(.plain)
                }
            }
            if isMe {
                Button("Change", action: onEdit)
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(.pageAccent)
                    .frame(minHeight: 44)
                    .accessibilityLabel("Change featured review")
            } else if showsReport {
                Button("Report review", action: onReport)
                    .font(.footnote)
                    .foregroundStyle(Theme.inkFaint)
                    .frame(minHeight: 44)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .glassPanel()
    }
}

/// One of the owner's shelves, covers out: four to a row, six where there's room.
struct FeaturedShelfView: View {
    let shelf: FeaturedShelf
    let isMe: Bool
    let theme: PageTheme
    let filterProfanity: Bool
    /// Opens the whole shelf in the bookcase below; nil when the bookcase isn't on the page.
    var onSeeAll: (() -> Void)?
    var onEdit: () -> Void = {}

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            SectionHeaderRow {
                PageSectionTitle(text: DiscussionCopy.display(shelf.name, filter: filterProfanity), theme: theme)
            } trailing: {
                if let onSeeAll, shelf.count > 0 {
                    Button("See all \(shelf.count)", action: onSeeAll)
                        .font(.footnote.weight(.semibold))
                        .foregroundStyle(.pageAccent)
                        .frame(minHeight: 44)
                }
                if isMe {
                    Button("Change", action: onEdit)
                        .font(.footnote.weight(.semibold))
                        .foregroundStyle(.pageAccent)
                        .frame(minHeight: 44)
                        .accessibilityLabel("Change featured shelf")
                }
            }
            if let description = shelf.description {
                Text(DiscussionCopy.display(description, filter: filterProfanity)).font(.subheadline).foregroundStyle(Theme.inkMuted)
            }
            if shelf.books.isEmpty {
                Text(isMe ? "This shelf is empty. Add books to it in your Library." : "Nothing on this shelf yet.")
                    .font(.footnote).foregroundStyle(Theme.inkMuted)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .glassPanel()
            } else {
                ShelfCoverGrid {
                    ForEach(shelf.books) { book in
                        NavigationLink(value: BookRoute(bookId: book.id)) {
                            BookCoverView(title: book.title, author: book.authors.first, url: book.coverURL, lit: true)
                        }
                        .zoomsFromCover(of: book.id)
                        .bookMenu(bookId: book.id, title: book.title, author: book.authors.first, coverURL: book.coverURL)
                        .accessibilityLabel(book.title)
                    }
                }
            }
        }
    }
}

// MARK: - In Customize your page

/// A review of yours that can be featured: the shelf entry it lives on, and its book.
struct ReviewChoice: Identifiable, Equatable {
    /// The shelf entry (user_books id).
    let id: UUID
    let book: SpaceBook
    let rating: Int?
    let review: String
}

/// A shelf of yours that can be featured.
struct ShelfChoice: Identifiable, Equatable {
    let id: UUID
    let name: String
    let count: Int
}

/// Names you type (authors or series), with ones from your library a tap away. Rows of a Form.
struct FavoriteNamesEditor: View {
    let title: String
    let placeholder: String
    @Binding var names: [String]
    /// Every name of this kind across your library, repeats included.
    let library: [String]
    @State private var draft = ""

    private var full: Bool { names.count >= ProfileShowcaseRules.favoritesMax }

    var body: some View {
        ForEach(names, id: \.self) { name in
            HStack {
                Text(name).foregroundStyle(Theme.ink)
                Spacer()
                Button {
                    names.removeAll { $0 == name }
                } label: {
                    // The mark ends on the row's edge; its tap area reaches inward.
                    Image(systemName: "minus.circle").foregroundStyle(Theme.inkMuted).frame(width: 44, height: 44, alignment: .trailing)
                }
                .buttonStyle(.borderless)
                .accessibilityLabel("Remove \(name)")
            }
        }
        if !full {
            HStack {
                TextField(placeholder, text: $draft)
                    .onSubmit(add)
                    .onChange(of: draft) { _, new in
                        if new.count > ProfileShowcaseRules.favoriteNameMax { draft = String(new.prefix(ProfileShowcaseRules.favoriteNameMax)) }
                    }
                    .accessibilityLabel("Add to \(title.lowercased())")
                AccentButton("Add", action: add)
                    .buttonStyle(.borderless)
                    .disabled(draft.trimmingCharacters(in: .whitespaces).isEmpty)
            }
            // A row's line starts under its first Text, and a text field isn't one, so the
            // line sat under the word "Add" alone. Start it where the row starts.
            .alignmentGuide(.listRowSeparatorLeading) { _ in 0 }
            let suggestions = ProfileShowcaseRules.suggestNames(library, chosen: names, limit: 6)
            if !suggestions.isEmpty {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        ForEach(suggestions, id: \.self) { name in
                            Button {
                                names = ProfileShowcaseRules.cleanNames(names + [name])
                            } label: {
                                Text("+ \(name)")
                            }
                            .buttonStyle(.smallPill)
                            .accessibilityLabel("\(name), add")
                        }
                    }
                }
                .accessibilityElement(children: .contain)
                .accessibilityLabel("From your library")
            }
        }
    }

    private func add() {
        names = ProfileShowcaseRules.cleanNames(names + [draft])
        draft = ""
    }
}

/// The page's panels in order: drag one by its handle, or switch it off. Rows of a Form in
/// edit mode, which is what shows the handles.
struct ArrangePanelsEditor: View {
    @Binding var panels: PagePanels

    var body: some View {
        ForEach(Array(panels.order.enumerated()), id: \.element) { index, panel in
            let hidden = panels.isHidden(panel)
            HStack(spacing: 10) {
                HStack(spacing: 10) {
                    Text("\(index + 1)").font(.subheadline.weight(.semibold).monospacedDigit()).foregroundStyle(Theme.inkMuted).frame(width: 22)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(panel.label).foregroundStyle(Theme.ink)
                        Text(hidden ? "Hidden from your page" : panel.hint).font(.caption).foregroundStyle(Theme.inkMuted)
                    }
                    .opacity(hidden ? 0.6 : 1)
                }
                .accessibilityElement(children: .combine)
                .moveActions(at: index, of: panels.order.count) { panels.order = panels.order.moving(from: index, to: $0) }
                Spacer(minLength: 4)
                Toggle("Show \(panel.label)", isOn: Binding(
                    get: { !panels.isHidden(panel) },
                    set: { show in
                        if show { panels.hidden.removeAll { $0 == panel } } else if !panels.hidden.contains(panel) { panels.hidden.append(panel) }
                    }
                ))
                .labelsHidden()
            }
        }
        .onMove { panels.order.move(fromOffsets: $0, toOffset: $1) }
    }
}
