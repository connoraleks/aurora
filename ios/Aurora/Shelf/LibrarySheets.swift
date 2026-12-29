import SwiftUI

/// The Library's one options button and the sheet it opens, the same on a profile's bookcase.
/// Everything is on one page, no taller than what's in it (Connor, 2026-12-23: as two tabs, the
/// Filter one was mostly empty):
///
/// - Which books show: a status, only books or only comics, one of your tags. While something
///   is on, the button turns cream and a line under it names what.
/// - How they look: covers, spines or a list, the shelf style and the way to the rest of the
///   bookcase's look, Group by, Sort by, Stack series, and Select books last.
///
/// Matches the website's options panel (src/components/library-options.tsx, with
/// library-filter-panel.tsx and library-view-panel.tsx). Shelves are in the menu under the open
/// shelf's name (ShelfNameMenu); adding books is the + beside My books and Discover.
enum LibraryOptions {
    /// What's narrowing the bookcase, by name ("Read, Comics"); nil when nothing is.
    static func filterName(status: String? = nil, kind: BookcaseKind? = nil, tag: String? = nil) -> String? {
        let names = [status.flatMap { Bookcase.statusTitles[$0] }, kind?.label, tag].compactMap { $0 }
        return names.isEmpty ? nil : names.joined(separator: ", ")
    }

    /// The line over a narrowed bookcase: "Read, Comics: 3 of 52 books", with what was searched
    /// for first. Without a `total` (a profile) it's only how many show.
    static func note(query: String = "", filter: String?, shown: Int, total: Int? = nil) -> String {
        let words = query.trimmingCharacters(in: .whitespacesAndNewlines)
        let names = [words.isEmpty ? nil : "“\(words)”", filter].compactMap { $0 }.joined(separator: ", ")
        let count = total.map { "\(shown) of \(Bookcase.countLabel($0))" } ?? Bookcase.countLabel(shown)
        return names.isEmpty ? count : "\(names): \(count)"
    }

    /// The sorts of one shelf opened on its own: your own order first where books can be moved.
    static func sorts(ownOrder: Bool) -> [BookcaseSort] {
        (ownOrder ? [.custom] : []) + BookcaseSort.general
    }
}

/// The options button: cream while the bookcase is narrowed.
struct OptionsButton: View {
    /// What's on (LibraryOptions.filterName); nil when every book shows.
    var filter: String? = nil
    /// False where there's nothing to filter (a profile with only books).
    var filters = true
    /// Said by VoiceOver: "Covers, grouped by status".
    var value = ""
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: "slider.horizontal.3").modifier(RoundToolLook(selected: filter != nil))
        }
        .buttonStyle(.plain)
        .accessibilityLabel(filters ? "Filter and view" : "View")
        .accessibilityValue([filter.map { "Showing \($0)" }, value].compactMap { $0 }.joined(separator: ". "))
    }
}

/// A round 44pt button on the Library's own rows: search and options.
struct RoundToolLook: ViewModifier {
    var selected = false

    func body(content: Content) -> some View {
        content
            .font(.body.weight(.medium))
            .dynamicTypeSize(...DynamicTypeSize.accessibility1)
            .frame(width: 44, height: 44)
            .foregroundStyle(selected ? AnyShapeStyle(.pagePrimaryInk) : AnyShapeStyle(Theme.ink))
            .background(Circle().fill(selected ? AnyShapeStyle(.pagePrimary) : AnyShapeStyle(Theme.surface)))
            .overlay { if !selected { Circle().stroke(Theme.line) } }
            .modifier(OnCardWhen(filled: !selected))
            .contentShape(Circle())
    }
}

/// A line over the bookcase, with one way back: what a search or filter left (Clear), or how
/// your own books are sorted while that isn't My order (Use My order).
struct FilterNote: View {
    let text: String
    var button = "Clear"
    let clear: () -> Void

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            Text(text).foregroundStyle(Theme.inkMuted)
            Button(action: clear) {
                Text(button).fontWeight(.semibold).underline().foregroundStyle(Theme.ink)
                    // One line of text, with a full-size target around it.
                    .padding(12)
                    .contentShape(Rectangle())
                    .padding(-12)
            }
            .buttonStyle(.plain)
            Spacer(minLength: 0)
        }
        .font(.subheadline)
    }
}

/// The open shelf's name and count, a pill that is also the way to your other shelves: tap it for all
/// of them and, in your own Library, for making, ordering, renaming and deleting them. On a
/// profile without shelves it's only a name. Matches the website (src/components/shelf-menu.tsx).
struct ShelfNameMenu: View {
    /// "All books", or "All comics" while a profile shows only those.
    var allLabel = "All books"
    let total: Int
    let collections: [ShelfCollection]
    /// Entry ids that exist, so counts skip books since removed.
    let present: Set<UUID>
    @Binding var selected: UUID?
    /// Your own Library: the Lending and Borrowed shelves, which fill themselves, while they
    /// hold something. Opening one closes the shelf of yours that was open.
    var loans: [LoanShelf] = []
    var openLoan: Binding<LoanShelf.Kind?> = .constant(nil)
    /// Your own Library only.
    var actions: Actions? = nil
    /// Opens the open shelf's own page: who can see it, its link, its order and notes; on a
    /// friend's, cheers, replies and a copy.
    var openPage: ((ShelfCollection) -> Void)? = nil

    struct Actions {
        let new: () -> Void
        let reorder: () -> Void
        let rename: (ShelfCollection) -> Void
        let delete: () -> Void
    }

    /// What the menu's list has a check beside.
    private enum Choice: Hashable { case all, shelf(UUID), loan(LoanShelf.Kind) }
    private var choice: Binding<Choice> {
        Binding {
            if let loan { return .loan(loan.id) }
            return open.map { .shelf($0.id) } ?? .all
        } set: { new in
            switch new {
            case .all: (selected, openLoan.wrappedValue) = (nil, nil)
            case .shelf(let id): (selected, openLoan.wrappedValue) = (id, nil)
            case .loan(let kind): (selected, openLoan.wrappedValue) = (nil, kind)
            }
        }
    }

    private var loan: LoanShelf? { loans.first { $0.id == openLoan.wrappedValue } }
    private var openName: String { loan?.name ?? open?.name ?? allLabel }
    private var openCount: Int { loan.map(count) ?? open.map(count) ?? total }
    private func count(_ l: LoanShelf) -> Int { l.entryIds.filter(present.contains).count }
    private var open: ShelfCollection? { selected.flatMap { id in collections.first { $0.id == id } } }
    private func count(_ c: ShelfCollection) -> Int { c.entryIds.filter(present.contains).count }

    var body: some View {
        if collections.isEmpty && actions == nil {
            name(menu: false)
        } else {
            Menu {
                Picker("Shelf", selection: choice) {
                    Text("\(allLabel) (\(total))").tag(Choice.all)
                    ForEach(collections) { Text("\($0.name) (\(count($0)))").tag(Choice.shelf($0.id)) }
                }
                .pickerStyle(.inline)
                .labelsHidden()
                if !loans.isEmpty {
                    Picker("With friends", selection: choice) {
                        ForEach(loans) { Text("\($0.name) (\(count($0)))").tag(Choice.loan($0.id)) }
                    }
                    .pickerStyle(.inline)
                    .labelsHidden()
                }
                if let open, let openPage {
                    Section {
                        if actions != nil {
                            Button("Share this shelf", systemImage: "square.and.arrow.up") { openPage(open) }
                        } else {
                            Button("Open this shelf's page", systemImage: "books.vertical") { openPage(open) }
                        }
                    }
                }
                if let actions {
                    Section {
                        Button("New shelf", systemImage: "plus", action: actions.new)
                        if collections.count > 1 {
                            Button("Reorder shelves", systemImage: "arrow.up.arrow.down", action: actions.reorder)
                        }
                    }
                    if let open {
                        Section {
                            Button("Rename this shelf", systemImage: "pencil") { actions.rename(open) }
                            // Asks first.
                            Button("Delete this shelf", systemImage: "trash", role: .destructive, action: actions.delete)
                        }
                    }
                }
            } label: {
                name(menu: true)
            }
            // Shelves in their own order, wherever the menu opens.
            .menuOrder(.fixed)
            .buttonStyle(.plain)
            .accessibilityLabel("Shelf")
            .accessibilityValue("\(openName), \(Bookcase.countLabel(openCount))")
        }
    }

    private func name(menu: Bool) -> some View {
        PickOneLabel(symbol: "books.vertical", name: openName, count: openCount, menu: menu)
    }
}

/// What's picked in a menu over some shelves (one of yours, one friend's), with how many books
/// it holds. With something to pick from it's a pill like the round buttons beside it, with up
/// and down arrows for "pick one": a bare name with a down arrow read as one more heading that
/// folds.
struct PickOneLabel: View {
    let symbol: String
    let name: String
    let count: Int
    var menu = true
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: menu ? 8 : 7) {
            // The name needs the room at the largest text sizes.
            if menu && !typeSize.isAccessibilitySize {
                Image(systemName: symbol).font(.subheadline.weight(.medium)).foregroundStyle(Theme.inkMuted)
                    .accessibilityHidden(true)
            }
            Text(name).font(menu ? .body.weight(.semibold) : .title3.weight(.semibold)).foregroundStyle(Theme.ink)
            Text("\(count)").font(menu ? .body : .title3).monospacedDigit().foregroundStyle(Theme.inkFaint)
                .layoutPriority(1)
            if menu {
                Image(systemName: "chevron.up.chevron.down").font(.footnote.weight(.semibold)).foregroundStyle(Theme.inkMuted)
                    .accessibilityHidden(true)
            }
        }
        .lineLimit(1)
        .dynamicTypeSize(...DynamicTypeSize.accessibility1)
        .padding(.horizontal, menu ? 14 : 0)
        .frame(minHeight: 44)
        .background { if menu { Capsule().fill(Theme.surface) } }
        .overlay { if menu { Capsule().stroke(Theme.lineStrong) } }
        .modifier(OnCardWhen(filled: menu))
        // Not a Capsule: the closing menu clips its button to this shape at the old name's
        // width, which cut a longer name off for a second.
        .contentShape(Rectangle())
    }
}

/// Swaps your Library's shelf row for your shelves' names while a book is being dragged, each
/// taking the book. Its own view, so only this row redraws as a drag starts and ends.
struct ShelfDropRow<Content: View>: View {
    let collections: [ShelfCollection]
    @ViewBuilder let content: Content
    @Environment(BookActions.self) private var actions

    var body: some View {
        let dropping = actions.dragging != nil && !collections.isEmpty
        ZStack(alignment: .leading) {
            content
                .opacity(dropping ? 0 : 1)
                .allowsHitTesting(!dropping)
                .accessibilityHidden(dropping)
            if dropping {
                PageRow {
                    HStack(spacing: 8) {
                        Text("Add to").font(.footnote).foregroundStyle(Theme.inkMuted)
                        ForEach(collections) { c in
                            Text(c.name).modifier(SmallPillLook()).modifier(BookDropPill { actions.drop($0, onShelf: c) })
                        }
                    }
                    .padding(.vertical, 2)
                    .dynamicTypeSize(...DynamicTypeSize.accessibility1)
                }
                // The row bleeds 20pt past its frame, so it then ends at the crease.
                .beforeCrease(margin: 20)
                .transition(.opacity)
            }
        }
    }
}

/// The Library's options on one page: which books show, then how they look. The sheet is as tall
/// as its rows. Where there's room (the Duo unfolded, an iPad) each row's name sits beside its
/// choices instead of over them, so everything fits without scrolling.
struct LibraryOptionsSheet: View {
    var filter: LibraryFilterOptions? = nil
    let view: LibraryViewOptions
    @State private var rows = CGSize.zero
    /// The navigation bar, over the rows.
    @State private var top: CGFloat = 0
    @Environment(\.dynamicTypeSize) private var typeSize

    private var wide: Bool { isWide(rows.width) }
    /// Enough for the five statuses in a line beside their name.
    private func isWide(_ width: CGFloat) -> Bool { width >= 560 && !typeSize.isAccessibilitySize }

    /// The sheet's height follows its rows. It only grows while they're laid out the same way: a
    /// choice that swaps a row of chips for a line of text shouldn't move the sheet under your finger.
    private func measured(_ size: CGSize) {
        guard isWide(size.width) == wide else {
            // About to be laid out the other way; that height comes next.
            rows = CGSize(width: size.width, height: 0)
            return
        }
        rows = CGSize(width: size.width, height: size.width == rows.width ? max(rows.height, size.height) : size.height)
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: wide ? 16 : 22) {
                    if let filter {
                        filter
                        RowDivider()
                    }
                    view
                }
                .environment(\.optionRowsAreWide, wide)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 20)
                .padding(.top, 8)
                .padding(.bottom, 16)
                .onGeometryChange(for: CGSize.self, of: { $0.size }) { measured($0) }
            }
            .onGeometryChange(for: CGFloat.self, of: { $0.safeAreaInsets.top }) { top = $0 }
            .scrollBounceBehavior(.basedOnSize)
            .themedSheet()
            .navigationTitle(filter == nil ? "View" : "Filter and view")
            .navigationBarTitleDisplayMode(.inline)
            .sheetCloseToolbarItem(.trailing)
            .toolbar {
                // In the bar, so it can come and go without moving the rows.
                if let filter, filter.narrowed {
                    ToolbarItem(placement: .topBarLeading) { Button("Clear filter", action: filter.clear) }
                }
            }
        }
        .sheetClose("Done")
        .presentationDetents(rows.height > 0 ? [.height((rows.height + top).rounded(.up))] : [.medium])
        .followsAppTheme()
    }
}

private struct OptionRowsAreWideKey: EnvironmentKey {
    static let defaultValue = false
}

private extension EnvironmentValues {
    /// The options have room for each row's name beside its choices (LibraryOptionsSheet).
    var optionRowsAreWide: Bool {
        get { self[OptionRowsAreWideKey.self] }
        set { self[OptionRowsAreWideKey.self] = newValue }
    }
}

/// Which books show. Every tap applies at once, behind the sheet.
struct LibraryFilterOptions: View {
    /// Your own Library: narrow to one status (nil = any).
    var status: Binding<String?>? = nil
    /// Only books or only comics (nil = both); offered when the bookcase holds both.
    var kind: Binding<BookcaseKind?>? = nil
    /// One of your own tags (nil = any); offered once you have one.
    var tag: Binding<String?>? = nil
    var tags: [BookTags.Count] = []
    @Environment(\.optionRowsAreWide) private var wide

    var narrowed: Bool { status?.wrappedValue != nil || kind?.wrappedValue != nil || tag?.wrappedValue != nil }

    func clear() {
        status?.wrappedValue = nil
        kind?.wrappedValue = nil
        tag?.wrappedValue = nil
    }

    var body: some View {
        VStack(alignment: .leading, spacing: wide ? 16 : 22) {
            if let status {
                ChipGroup("Status") {
                    ChoiceChip("Any", value: nil, selection: status)
                    ForEach(Bookcase.statusFilters, id: \.self) { s in
                        ChoiceChip(Bookcase.statusTitles[s] ?? s, value: s, selection: status)
                    }
                }
            }
            if let kind {
                ChipGroup("Type") {
                    ChoiceChip("Both", value: nil, selection: kind)
                    ForEach(BookcaseKind.allCases) { ChoiceChip($0.label, value: $0, selection: kind) }
                }
            }
            if let tag {
                ChipGroup("Your tags") {
                    ChoiceChip("Any", value: nil, selection: tag)
                    // Most used first.
                    ForEach(tags) { ChoiceChip($0.tag, count: $0.books, value: $0.tag, selection: tag) }
                }
            }
        }
    }
}

/// How the books look. Only the rows that apply show: a shelf opened on its own has its own
/// sorts, and someone's profile is grouped by its owner.
struct LibraryViewOptions: View {
    @Binding var layout: BookcaseLayout
    /// Your whole Library: how it's grouped and sorted, and series as stacks.
    var arrangement: Binding<LibraryArrangement>? = nil
    /// One shelf opened on its own: its sort.
    var sort: Binding<BookcaseSort>? = nil
    /// One of your own shelves: offer My order (drag covers to move them).
    var ownOrder = false
    /// Your own Library: the boards your books stand on, changed at once behind this sheet.
    var shelfStyle: Binding<ShelfLook.Style>? = nil
    /// Why the shelf style went back to what it was.
    var shelfStyleError: String? = nil
    /// Opens Bookcase look (the shelf style, what's behind it and keepsakes) once this sheet is away.
    var bookcaseLook: (() -> Void)? = nil
    /// Starts picking several books once this sheet is away.
    var selectBooks: (() -> Void)? = nil
    /// Someone's profile: how they arranged it ("Grouped by year").
    var note: String? = nil
    @Environment(\.dismiss) private var dismiss
    @Environment(\.optionRowsAreWide) private var wide

    var body: some View {
        VStack(alignment: .leading, spacing: wide ? 16 : 22) {
            ChipGroup("Show as", wraps: false) {
                Picker("Show as", selection: $layout) {
                    ForEach(BookcaseLayout.allCases) { Text($0.label).tag($0) }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .frame(maxWidth: 480)
            }
            if shelfStyle != nil || bookcaseLook != nil { look }
            if let arrangement { groupAndSort(arrangement) }
            if let sort {
                ChipGroup("Sort by") {
                    ForEach(LibraryOptions.sorts(ownOrder: ownOrder)) { ChoiceChip($0.label, value: $0, selection: sort) }
                }
            }
            if arrangement != nil || selectBooks != nil { rows }
            if let note { Text(note).font(.footnote).foregroundStyle(Theme.inkMuted) }
        }
    }

    /// How your bookcase is built: a tap on a shelf style changes it at once, and the row under them
    /// opens the rest. A list has no boards to change.
    private var look: some View {
        VStack(alignment: .leading, spacing: 4) {
            if let shelfStyle, layout != .list {
                ChipGroup("Shelf style", wraps: false) {
                    VStack(alignment: .leading, spacing: 8) {
                        ShelfStyleTiles(style: shelfStyle, across: 5).frame(maxWidth: 480)
                        if let shelfStyleError { Text(shelfStyleError).font(.footnote).foregroundStyle(Theme.danger) }
                    }
                }
            }
            if let bookcaseLook {
                linkRow("Bookcase look", detail: shelfStyle == nil || layout == .list ? "Shelf style and keepsakes" : "Shelf edge, back and keepsakes", action: bookcaseLook)
            }
        }
    }

    @ViewBuilder
    private func groupAndSort(_ arrangement: Binding<LibraryArrangement>) -> some View {
        let now = arrangement.wrappedValue
        ChipGroup("Group by") {
            ForEach(ArrangeBy.allCases) { by in
                ChoiceChip(by.label, value: by, selection: Binding(
                    get: { now.by },
                    set: { arrangement.wrappedValue = LibraryArrangement(by: $0, order: now.order, stackSeries: now.stackSeries).normalized }
                ))
            }
        }
        ChipGroup("Sort by", wraps: !now.by.orders.isEmpty) {
            if now.by.orders.isEmpty {
                Text("Each series is in reading order.").font(.subheadline).foregroundStyle(Theme.inkMuted)
                    // On the line of its name, where that's beside it.
                    .padding(.vertical, wide ? 6 : 0)
            } else {
                ForEach(now.by.orders) { ChoiceChip($0.label, value: $0, selection: arrangement.order) }
            }
        }
    }

    private var rows: some View {
        VStack(spacing: 0) {
            if let arrangement {
                Toggle(isOn: arrangement.stackSeries) {
                    OptionRowText(title: "Stack series", detail: "Each series shows as one stack")
                }
                .padding(.vertical, 10)
                .frame(minHeight: 44)
                if selectBooks != nil { RowDivider() }
            }
            if let selectBooks {
                linkRow("Select books", detail: "Move, shelve or stack several at once", action: selectBooks)
            }
        }
    }

    /// Closes the sheet; the screen behind carries on when it's gone (its `onDismiss`).
    private func linkRow(_ title: String, detail: String, action: @escaping () -> Void) -> some View {
        Button {
            action()
            dismiss()
        } label: {
            HStack {
                OptionRowText(title: title, detail: detail)
                Spacer(minLength: 8)
                Image(systemName: "chevron.right").font(.footnote.weight(.semibold)).foregroundStyle(Theme.inkFaint)
                    .accessibilityHidden(true)
            }
            .padding(.vertical, 10)
            .frame(minHeight: 44)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

private struct OptionRowText: View {
    let title: String
    let detail: String

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title).foregroundStyle(Theme.ink)
            Text(detail).font(.caption).foregroundStyle(Theme.inkFaint)
        }
        .multilineTextAlignment(.leading)
    }
}

/// A small heading over chips that wrap (or one wide control), or beside them where there's room.
private struct ChipGroup<Content: View>: View {
    let title: String
    let wraps: Bool
    let content: Content
    @Environment(\.optionRowsAreWide) private var wide

    init(_ title: String, wraps: Bool = true, @ViewBuilder content: () -> Content) {
        self.title = title
        self.wraps = wraps
        self.content = content()
    }

    var body: some View {
        Group {
            if wide {
                HStack(alignment: .top, spacing: 12) {
                    Text(title)
                        .font(.footnote.weight(.medium))
                        .foregroundStyle(Theme.inkMuted)
                        // As tall as a chip, so the two share a line.
                        .padding(.vertical, 7)
                        .frame(width: 80, alignment: .leading)
                        .accessibilityAddTraits(.isHeader)
                    choices
                }
            } else {
                VStack(alignment: .leading, spacing: 10) {
                    Text(title.uppercased())
                        .font(.caption.weight(.semibold))
                        .tracking(1)
                        .foregroundStyle(Theme.inkFaint)
                        .accessibilityLabel(title)
                        .accessibilityAddTraits(.isHeader)
                    choices
                }
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel(title)
    }

    @ViewBuilder private var choices: some View {
        if wraps {
            FlowLayout(spacing: 10) { content }
        } else {
            content
        }
    }
}

/// One choice of several, cream while it's the one picked.
private struct ChoiceChip<Value: Equatable>: View {
    let label: String
    let count: Int?
    let value: Value
    @Binding var selection: Value

    init(_ label: String, count: Int? = nil, value: Value, selection: Binding<Value>) {
        self.label = label
        self.count = count
        self.value = value
        _selection = selection
    }

    private var on: Bool { selection == value }

    var body: some View {
        Button {
            guard !on else { return }
            Haptics.select()
            selection = value
        } label: {
            HStack(spacing: 6) {
                Text(label)
                if let count { Text("\(count)").opacity(0.6).monospacedDigit() }
            }
        }
        .buttonStyle(.smallPill(selected: on))
        .accessibilityAddTraits(on ? .isSelected : [])
    }
}
