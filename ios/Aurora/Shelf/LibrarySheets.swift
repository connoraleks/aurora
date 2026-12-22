import SwiftUI

/// The Library's one options button and the sheet it opens, the same on a profile's bookcase.
/// Two tabs:
///
/// - **Filter** is which books show: a status, only books or only comics, one of your tags.
///   While something is on, the button turns cream and a line under it names what.
/// - **View** is how they look: covers, spines or a list, Group by, Sort by, Stack series and
///   the bookcase's look, and Select books last.
///
/// Matches the website's options panel (src/components/library-options.tsx, with
/// library-filter-panel.tsx and library-view-panel.tsx). Shelves are in the menu under the open
/// shelf's name (ShelfNameMenu); adding books is the + beside My books and Discover.
enum LibraryOptions {
    enum Tab: String, CaseIterable, Identifiable {
        case filter = "Filter"
        case view = "View"
        var id: Self { self }
    }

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
    /// False where there's nothing to filter (a profile with only books): the sheet is View alone.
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
            .contentShape(Circle())
    }
}

/// What a search or filter left, with a way back to everything.
struct FilterNote: View {
    let text: String
    let clear: () -> Void

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            Text(text).foregroundStyle(Theme.inkMuted)
            Button(action: clear) {
                Text("Clear").fontWeight(.semibold).underline().foregroundStyle(Theme.ink)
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

/// The open shelf's name and count, which is also the way to your other shelves: tap it for all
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
    /// Your own Library only.
    var actions: Actions? = nil

    struct Actions {
        let new: () -> Void
        let reorder: () -> Void
        let rename: (ShelfCollection) -> Void
        let delete: () -> Void
    }

    private var open: ShelfCollection? { selected.flatMap { id in collections.first { $0.id == id } } }
    private func count(_ c: ShelfCollection) -> Int { c.entryIds.filter(present.contains).count }

    var body: some View {
        if collections.isEmpty && actions == nil {
            name(menu: false)
        } else {
            Menu {
                Picker("Shelf", selection: $selected) {
                    Text("\(allLabel) (\(total))").tag(UUID?.none)
                    ForEach(collections) { Text("\($0.name) (\(count($0)))").tag(UUID?.some($0.id)) }
                }
                .pickerStyle(.inline)
                .labelsHidden()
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
            .accessibilityValue("\(open?.name ?? allLabel), \(Bookcase.countLabel(open.map(count) ?? total))")
        }
    }

    private func name(menu: Bool) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 7) {
            Text(open?.name ?? allLabel).font(.title3.weight(.semibold)).foregroundStyle(Theme.ink)
            Text("\(open.map(count) ?? total)").font(.title3).monospacedDigit().foregroundStyle(Theme.inkFaint)
            if menu {
                Image(systemName: "chevron.down").font(.footnote.weight(.semibold)).foregroundStyle(Theme.inkFaint)
                    .accessibilityHidden(true)
            }
        }
        .lineLimit(1)
        .dynamicTypeSize(...DynamicTypeSize.accessibility1)
        .frame(minHeight: 44)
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
                            Text(c.name).modifier(SmallPillLook()).modifier(ShelfDropTarget(collection: c))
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

/// The Library's options: Filter and View as two tabs of one sheet, or View alone where there
/// is nothing to filter.
struct LibraryOptionsSheet: View {
    @Binding var tab: LibraryOptions.Tab
    var filter: LibraryFilterOptions? = nil
    let view: LibraryViewOptions

    var body: some View {
        NavigationStack {
            ScrollView {
                Group {
                    if let filter, tab == .filter { filter } else { view }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 20)
                .padding(.top, 12)
                .padding(.bottom, 20)
            }
            .navigationTitle(filter == nil ? "View" : "")
            .navigationBarTitleDisplayMode(.inline)
            .sheetCloseToolbarItem(placement: .confirmationAction)
            .toolbar {
                if filter != nil {
                    ToolbarItem(placement: .principal) {
                        Picker("Options", selection: $tab) {
                            ForEach(LibraryOptions.Tab.allCases) { Text($0.rawValue).tag($0) }
                        }
                        .pickerStyle(.segmented)
                        .frame(width: 220)
                    }
                }
            }
        }
        .sheetClose("Done")
        // One height for both tabs, so switching doesn't move the sheet.
        .presentationDetents(filter == nil && view.isShort ? [.height(240), .medium] : [.fraction(0.8), .large])
        .followsAppTheme()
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

    private var narrowed: Bool { status?.wrappedValue != nil || kind?.wrappedValue != nil || tag?.wrappedValue != nil }

    var body: some View {
        VStack(alignment: .leading, spacing: 22) {
            if let status {
                ChipGroup("Status") {
                    ChoiceChip("Any", value: nil, selection: status)
                    ForEach(Bookcase.statusFilters, id: \.self) { s in
                        ChoiceChip(Bookcase.statusTitles[s] ?? s, value: s, selection: status)
                    }
                }
            }
            if let kind {
                ChipGroup("Books or comics") {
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
            if narrowed {
                Button("Clear filter") {
                    status?.wrappedValue = nil
                    kind?.wrappedValue = nil
                    tag?.wrappedValue = nil
                }
                .buttonStyle(.smallPill)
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
    /// Opens Bookcase look (shelf style and keepsakes) once this sheet is away.
    var bookcaseLook: (() -> Void)? = nil
    /// Starts picking several books once this sheet is away.
    var selectBooks: (() -> Void)? = nil
    /// Someone's profile: how they arranged it ("Grouped by year").
    var note: String? = nil
    @Environment(\.dismiss) private var dismiss

    var isShort: Bool { arrangement == nil && sort == nil && bookcaseLook == nil && selectBooks == nil }

    var body: some View {
        VStack(alignment: .leading, spacing: 22) {
            ChipGroup("Show as", wraps: false) {
                Picker("Show as", selection: $layout) {
                    ForEach(BookcaseLayout.allCases) { Text($0.label).tag($0) }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .frame(maxWidth: 480)
            }
            if let arrangement { groupAndSort(arrangement) }
            if let sort {
                ChipGroup("Sort by") {
                    ForEach(LibraryOptions.sorts(ownOrder: ownOrder)) { ChoiceChip($0.label, value: $0, selection: sort) }
                }
            }
            if arrangement != nil || bookcaseLook != nil || selectBooks != nil { rows }
            if let note { Text(note).font(.footnote).foregroundStyle(Theme.inkMuted) }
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
            }
            if let bookcaseLook {
                if arrangement != nil { RowDivider() }
                linkRow("Bookcase look", detail: "Shelf style and keepsakes", action: bookcaseLook)
            }
            if let selectBooks {
                if arrangement != nil || bookcaseLook != nil { RowDivider() }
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

/// A small heading over chips that wrap (or one wide control).
private struct ChipGroup<Content: View>: View {
    let title: String
    let wraps: Bool
    let content: Content

    init(_ title: String, wraps: Bool = true, @ViewBuilder content: () -> Content) {
        self.title = title
        self.wraps = wraps
        self.content = content()
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(title.uppercased())
                .font(.caption.weight(.semibold))
                .tracking(1)
                .foregroundStyle(Theme.inkFaint)
                .accessibilityLabel(title)
                .accessibilityAddTraits(.isHeader)
            if wraps {
                FlowLayout(spacing: 10) { content }
            } else {
                content
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel(title)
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
            UISelectionFeedbackGenerator().selectionChanged()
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
