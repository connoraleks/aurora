import SwiftUI

// Forms and lists over your theme's color. The system draws a form's section titles, footers and
// values in its own gray, which is too faint on a color (under 3:1 on some cards). Here they take
// Theme.secondaryText instead. Without a theme's color nothing changes: every form looks as iOS
// draws it. The reader keeps its own Paper and Night (`keepsReaderLook`).

/// SwiftUI's `Section`, with its title, footer and `LabeledContent` values readable on your
/// theme's color. It has the same name on purpose: every `Section` in the app gets this, new ones
/// too. `SwiftUI.Section` is still the plain one.
///
/// Coloring the whole form would be shorter, but it also recolors its buttons.
struct Section<Header: View, Content: View, Footer: View>: View {
    private let header: Header
    private let content: Content
    private let footer: Footer
    @Environment(\.readerLook) private var readerLook
    @Environment(\.fillsRows) private var fillsRows

    init(@ViewBuilder content: () -> Content, @ViewBuilder header: () -> Header, @ViewBuilder footer: () -> Footer) {
        self.header = header()
        self.content = content()
        self.footer = footer()
    }

    var body: some View {
        let tone = readerLook || !AppThemeStore.shared.fillsForms ? nil : Theme.secondaryText
        let section = SwiftUI.Section {
            content.labeledContentStyle(ReadableValues(tone: tone))
        } header: {
            header.modifier(ReadableTone(tone: tone))
        } footer: {
            footer.modifier(ReadableTone(tone: tone))
        }
        if fillsRows { section.themedRows() } else { section }
    }
}

extension Section where Header == EmptyView {
    init(@ViewBuilder content: () -> Content, @ViewBuilder footer: () -> Footer) {
        self.init(content: content, header: { EmptyView() }, footer: footer)
    }
}

extension Section where Footer == EmptyView {
    init(@ViewBuilder content: () -> Content, @ViewBuilder header: () -> Header) {
        self.init(content: content, header: header, footer: { EmptyView() })
    }
}

extension Section where Header == EmptyView, Footer == EmptyView {
    init(@ViewBuilder content: () -> Content) {
        self.init(content: content, header: { EmptyView() }, footer: { EmptyView() })
    }
}

extension Section where Header == Text, Footer == EmptyView {
    init(_ title: LocalizedStringKey, @ViewBuilder content: () -> Content) {
        self.init(content: content, header: { Text(title) }, footer: { EmptyView() })
    }

    @_disfavoredOverload
    init(_ title: some StringProtocol, @ViewBuilder content: () -> Content) {
        self.init(content: content, header: { Text(title) }, footer: { EmptyView() })
    }
}

/// SwiftUI's `TextField`, with its hint ("Add a note (optional)") readable on your theme's color.
/// The system draws hints paler than the gray above. `SwiftUI.TextField` is still the plain one.
struct TextField: View {
    private let title: Text
    @Binding private var text: String
    private let axis: Axis
    @Environment(\.readerLook) private var readerLook

    init(_ title: LocalizedStringKey, text: Binding<String>, axis: Axis = .horizontal) {
        self.title = Text(title)
        _text = text
        self.axis = axis
    }

    @_disfavoredOverload
    init(_ title: some StringProtocol, text: Binding<String>, axis: Axis = .horizontal) {
        self.title = Text(title)
        _text = text
        self.axis = axis
    }

    var body: some View {
        let hint = readerLook ? nil : Theme.hintText.map { title.foregroundStyle($0) }
        // One line stays the system's one-line field, as it is without an axis.
        if axis == .horizontal {
            SwiftUI.TextField(text: $text, prompt: hint) { title }
        } else {
            SwiftUI.TextField(text: $text, prompt: hint, axis: axis) { title }
        }
    }
}

/// A red button in a form or on a card ("Delete account…"). The system's red is about 3:1 on a
/// theme's color, so there it takes Theme.danger, which reads. Without a theme, and while
/// disabled, it looks as iOS draws it. Menus and "Are you sure?" pop-ups draw their own red on
/// their own background: use a plain `Button(role: .destructive)` in those.
struct DestructiveButton: View {
    private let title: Text
    private let systemImage: String?
    private let action: () -> Void
    @Environment(\.isEnabled) private var isEnabled

    init(_ title: LocalizedStringKey, systemImage: String? = nil, action: @escaping () -> Void) {
        self.title = Text(title)
        self.systemImage = systemImage
        self.action = action
    }

    @_disfavoredOverload
    init(_ title: some StringProtocol, systemImage: String? = nil, action: @escaping () -> Void) {
        self.title = Text(title)
        self.systemImage = systemImage
        self.action = action
    }

    var body: some View {
        Button(role: .destructive, action: action) {
            label.modifier(ReadableTone(tone: isEnabled ? Theme.dangerText : nil))
        }
    }

    @ViewBuilder private var label: some View {
        if let systemImage {
            Label { title } icon: { Image(systemName: systemImage) }
        } else {
            title
        }
    }
}

private struct ReadableTone: ViewModifier {
    let tone: Color?

    func body(content: Content) -> some View {
        if let tone { content.foregroundStyle(tone) } else { content }
    }
}

private struct ReadableValues: LabeledContentStyle {
    let tone: Color?

    func makeBody(configuration: Configuration) -> some View {
        if let tone {
            LabeledContent { configuration.content.foregroundStyle(tone) } label: { configuration.label }
        } else {
            LabeledContent(configuration)
        }
    }
}

private struct ReaderLookKey: EnvironmentKey {
    static let defaultValue = false
}

private struct FillsRowsKey: EnvironmentKey {
    static let defaultValue = false
}

extension EnvironmentValues {
    /// Inside the reader, whose sheets follow its own Paper and Night, not your theme.
    fileprivate(set) var readerLook: Bool {
        get { self[ReaderLookKey.self] }
        set { self[ReaderLookKey.self] = newValue }
    }

    /// Inside `themedForm()`: each `Section` fills its own rows.
    fileprivate var fillsRows: Bool {
        get { self[FillsRowsKey.self] }
        set { self[FillsRowsKey.self] = newValue }
    }
}

private struct ThemedForm: ViewModifier {
    let plain: Color?
    @Environment(\.readerLook) private var readerLook

    func body(content: Content) -> some View {
        let themed = !readerLook && AppThemeStore.shared.fillsForms
        content
            .environment(\.fillsRows, themed)
            .scrollContentBackground(themed ? .hidden : .automatic)
            .background {
                if themed { AmbientBackground() } else if let plain { plain.ignoresSafeArea() }
            }
    }
}

extension View {
    /// A sheet's Form or List in your theme: your color behind it and your cards for rows, or
    /// the system's own look without one. Rows outside a `Section` need `themedRows()` as well.
    /// `plain` is what shows beside a form narrower than its sheet when there's no theme.
    func themedForm(plain: Color? = nil) -> some View {
        modifier(ThemedForm(plain: plain))
    }

    /// Rows of a Form that sits on the app's backdrop: filled like your cards, tinted by your
    /// theme's color when those are see-through, or the system's own gray without either. Put it
    /// on the sections.
    func themedRows() -> some View {
        let store = AppThemeStore.shared
        return listRowBackground(store.fillsForms ? store.card ?? Theme.baseSurface : nil)
    }

    /// Keeps the reader's sheets in its own Paper and Night: your theme's color stays out.
    func keepsReaderLook() -> some View {
        environment(\.readerLook, true)
    }

    /// A bar floating over the page (the reading timer, the audiobook, Undo): frosted glass, or
    /// your theme's color, which the gray frosting would hide. Solid there, because the page
    /// scrolls under it.
    func floatingBar(in shape: some Shape) -> some View {
        let store = AppThemeStore.shared
        // On a friend's page with no color the text has the app's own tones, made for the glass.
        let color = store.onWash ? store.wash?.bar : nil
        return background(color.map { AnyShapeStyle($0) } ?? AnyShapeStyle(.regularMaterial), in: shape)
    }
}

extension View {
    /// Keeps the hint of the `.searchable` above it readable on your theme's color: SwiftUI
    /// ignores a color on the prompt, so it's set on the search field. Pass the same words, and
    /// what's typed, so the hint is colored again when the box is emptied.
    func searchHint(_ hint: String, typed: String) -> some View {
        modifier(SearchHint(hint: hint, typed: typed))
    }
}

private struct SearchHint: ViewModifier {
    let hint: String
    let typed: String
    @Environment(\.readerLook) private var readerLook

    func body(content: Content) -> some View {
        content.background { SearchHintColor(hint: hint, typed: typed, color: readerLook ? nil : Theme.searchHint).accessibilityHidden(true) }
    }
}

/// Finds the search field of the page it's on and colors its hint. Does nothing without a color.
private struct SearchHintColor: UIViewControllerRepresentable {
    let hint: String
    let typed: String
    let color: UIColor?

    func makeUIViewController(context: Context) -> Finder { Finder() }

    func updateUIViewController(_ finder: Finder, context: Context) {
        finder.hint = hint
        finder.color = color
        finder.apply()
    }

    final class Finder: UIViewController {
        var hint = ""
        var color: UIColor?
        private var colored = false

        override func viewDidLoad() {
            super.viewDidLoad()
            view.isUserInteractionEnabled = false
            view.backgroundColor = .clear
        }

        override func viewDidAppear(_ animated: Bool) {
            super.viewDidAppear(animated)
            apply()
        }

        /// After SwiftUI has set the search field up, or its own hint would replace this one.
        func apply() {
            guard color != nil || colored else { return }
            Task { @MainActor [weak self] in
                guard let self, let field = searchField else { return }
                if let color {
                    field.attributedPlaceholder = NSAttributedString(string: hint, attributes: [.foregroundColor: color])
                } else {
                    field.placeholder = hint
                }
                colored = color != nil
            }
        }

        private var searchField: UITextField? {
            var page: UIViewController? = self
            while let current = page {
                if let search = current.navigationItem.searchController { return search.searchBar.searchTextField }
                page = current.parent
            }
            return nil
        }
    }
}

/// A picker for a form row whose question and choices are both long ("Who can see my
/// reading" / "Friends and clubmates"). The system's row puts the choice on the question's
/// line and, when the two don't fit, drops it to a second line indented from nowhere. Here
/// the question is the first line and the choice the second, both starting at the row's edge.
/// A short question keeps the plain `Picker`.
struct StackedPicker: View {
    let title: String
    @Binding var selection: String
    let options: [(value: String, label: String)]

    private var current: String { options.first { $0.value == selection }?.label ?? "" }

    var body: some View {
        Menu {
            Picker(title, selection: $selection) {
                ForEach(options, id: \.value) { Text($0.label).tag($0.value) }
            }
        } label: {
            VStack(alignment: .leading, spacing: 3) {
                Text(title).foregroundStyle(Theme.ink).multilineTextAlignment(.leading)
                HStack(spacing: 5) {
                    Text(current).multilineTextAlignment(.leading)
                    Image(systemName: "chevron.up.chevron.down").font(.footnote.weight(.medium)).accessibilityHidden(true)
                }
                // Gold like the value in every other menu row here.
                .foregroundStyle(Theme.accent)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .contentShape(Rectangle())
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(title)
        .accessibilityValue(current)
        .accessibilityAddTraits(.isButton)
    }
}
