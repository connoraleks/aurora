import SwiftUI

/// The Library's two option buttons and the sheets they open, the same on a profile's bookcase:
///
/// - **Filter** is which books show: a status, only books or only comics, one of your tags.
///   While something is on, its button turns cream and names it.
/// - **View** is how they look: covers, spines or a list, Group by, Sort by, Stack series and
///   the bookcase's look, and Select books last.
///
/// Matches the website's Filter and View menus (src/components/library-filter-menu.tsx and
/// library-view-menu.tsx). Adding books is the + beside My books and Discover.
enum LibraryOptions {
    /// What the Filter button says while something is on ("Read, Comics"); nil when nothing is.
    static func filterName(status: String? = nil, kind: BookcaseKind? = nil, tag: String? = nil) -> String? {
        let names = [status.flatMap { Bookcase.statusTitles[$0] }, kind?.label, tag].compactMap { $0 }
        return names.isEmpty ? nil : names.joined(separator: ", ")
    }

    /// The name cut to fit the button; the sheet shows all of it.
    static func short(_ name: String, limit: Int) -> String {
        name.count <= limit ? name : name.prefix(limit - 1).trimmingCharacters(in: .whitespaces) + "…"
    }

    /// The sorts of one shelf opened on its own: your own order first where books can be moved.
    static func sorts(ownOrder: Bool) -> [BookcaseSort] {
        (ownOrder ? [.custom] : []) + BookcaseSort.general
    }
}

/// The Filter button: cream, and named after what's on, while the bookcase is narrowed.
struct FilterPill: View {
    /// What's on (LibraryOptions.filterName); nil when every book shows.
    let name: String?
    /// Just the icon, while the search box beside it needs the room.
    var iconOnly = false
    var tall = false
    /// The most letters of the name to show (14 keeps "Didn't finish" whole beside the search box).
    var limit = 14
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 6) {
                Image(systemName: "line.3.horizontal.decrease").accessibilityHidden(true)
                if !iconOnly { Text(name.map { LibraryOptions.short($0, limit: limit) } ?? "Filter").fixedSize() }
            }
            .modifier(OptionPillLook(selected: name != nil, tall: tall))
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Filter")
        .accessibilityValue(name ?? "All books")
    }
}

/// The View button.
struct ViewPill: View {
    var iconOnly = false
    var tall = false
    /// Said by VoiceOver: "Covers, grouped by status".
    var value = ""
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 6) {
                Image(systemName: "slider.horizontal.3").accessibilityHidden(true)
                if !iconOnly { Text("View").fixedSize() }
            }
            .modifier(OptionPillLook(tall: tall))
        }
        .buttonStyle(.plain)
        .accessibilityLabel("View")
        .accessibilityValue(value)
    }
}

/// The small pill's look, or `tall` (44pt) beside the Library's search box.
private struct OptionPillLook: ViewModifier {
    var selected = false
    var tall = false

    func body(content: Content) -> some View {
        if tall {
            content
                .font(.subheadline.weight(.semibold))
                .lineLimit(1)
                .dynamicTypeSize(...DynamicTypeSize.accessibility2)
                .padding(.horizontal, 13)
                .frame(minWidth: 44, minHeight: 44)
                .foregroundStyle(selected ? AnyShapeStyle(.pagePrimaryInk) : AnyShapeStyle(Theme.ink))
                .background(Capsule().fill(selected ? AnyShapeStyle(.pagePrimary) : AnyShapeStyle(Theme.surface)))
                .overlay { if !selected { Capsule().stroke(Theme.line) } }
                .contentShape(Capsule())
        } else {
            content.modifier(SmallPillLook(selected: selected))
        }
    }
}

/// Which books show. Every tap applies at once, behind the sheet.
struct LibraryFilterSheet: View {
    /// Your own Library: narrow to one status (nil = any).
    var status: Binding<String?>? = nil
    /// Only books or only comics (nil = both); offered when the bookcase holds both.
    var kind: Binding<BookcaseKind?>? = nil
    /// One of your own tags (nil = any); offered once you have one.
    var tag: Binding<String?>? = nil
    var tags: [BookTags.Count] = []

    private var narrowed: Bool { status?.wrappedValue != nil || kind?.wrappedValue != nil || tag?.wrappedValue != nil }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 24) {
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
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(20)
            }
            .navigationTitle("Filter")
            .navigationBarTitleDisplayMode(.inline)
            .sheetCloseToolbarItem(placement: .confirmationAction)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    if narrowed {
                        Button("Clear") {
                            status?.wrappedValue = nil
                            kind?.wrappedValue = nil
                            tag?.wrappedValue = nil
                        }
                    }
                }
            }
        }
        .sheetClose("Done")
        .presentationDetents([.medium, .large])
        .followsAppTheme()
    }
}

/// How the books look. Only the rows that apply show: a shelf opened on its own has its own
/// sorts, and someone's profile is grouped by its owner.
struct LibraryViewSheet: View {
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
    @Environment(\.dismiss) private var dismiss

    private var isShort: Bool { arrangement == nil && sort == nil && bookcaseLook == nil && selectBooks == nil }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 24) {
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
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(20)
            }
            .navigationTitle("View")
            .navigationBarTitleDisplayMode(.inline)
            .sheetCloseToolbarItem(placement: .confirmationAction)
        }
        .sheetClose("Done")
        .presentationDetents(isShort ? [.height(220), .medium] : [.fraction(0.8), .large])
        .followsAppTheme()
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
