import SwiftUI

// Forms and lists over your theme's color, and on Paper. The system draws a form's section titles,
// footers and values in its own gray, which is too faint on a color (under 3:1 on some cards), and
// its rows in pure white, which glares on Paper's warm page. Here they take Theme.secondaryText and
// your cards. At Night without a theme's color every form looks as iOS draws it, except the
// hints in its fields. The readers' sheets and controls take your theme too (`themedInk`,
// `readerGlass`); the page itself keeps its own Paper, Sepia or Night, and they are drawn dark or
// light to match it.

/// SwiftUI's `Section`, with its title, footer and `LabeledContent` values readable on your
/// theme's color. It has the same name on purpose: every `Section` in the app gets this, new ones
/// too. `SwiftUI.Section` is still the plain one.
///
/// Coloring the whole form would be shorter, but it also recolors its buttons.
struct Section<Header: View, Content: View, Footer: View>: View {
    private let header: Header
    private let content: Content
    private let footer: Footer
    @Environment(\.fillsRows) private var fillsRows
    @Environment(\.widensRows) private var widensRows
    @Environment(\.pageSide) private var pageSide
    @Environment(\.colorScheme) private var scheme

    init(@ViewBuilder content: () -> Content, @ViewBuilder header: () -> Header, @ViewBuilder footer: () -> Footer) {
        self.header = header()
        self.content = content()
        self.footer = footer()
    }

    var body: some View {
        let tone = AppThemeStore.shared.fillsForms(in: scheme) ? Theme.secondaryText : nil
        let section = SwiftUI.Section {
            content.labeledContentStyle(ReadableValues(tone: tone)).rowIconsOnCard().onCard()
        } header: {
            // Between the cards, straight on the page.
            header.modifier(ReadableTone(tone: tone)).onPage(side: pageSide)
        } footer: {
            footer.modifier(ReadableTone(tone: tone)).onPage(side: pageSide)
        }
        if fillsRows { section.themedRows(edgeToEdge: widensRows) } else { section }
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

/// SwiftUI's `TextField`, with its hint ("Add a note (optional)") readable everywhere. The system
/// draws hints paler than the gray above: under 3:1 at Night too. `SwiftUI.TextField` is still the
/// plain one.
struct TextField: View {
    private let title: Text
    @Binding private var text: String
    private let axis: Axis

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
        let hint = title.foregroundStyle(Theme.hint)
        // One line stays the system's one-line field, as it is without an axis.
        if axis == .horizontal {
            SwiftUI.TextField(text: $text, prompt: hint) { title }
        } else {
            SwiftUI.TextField(text: $text, prompt: hint, axis: axis) { title }
        }
    }
}

/// The same for passwords.
struct SecureField: View {
    private let title: String
    @Binding private var text: String

    init(_ title: String, text: Binding<String>) {
        self.title = title
        _text = text
    }

    var body: some View {
        SwiftUI.SecureField(text: $text, prompt: Text(title).foregroundStyle(Theme.hint)) { Text(title) }
    }
}

/// A red button in a form or on a card ("Delete account…"). The system's red is about 3:1 on a
/// theme's color and on Paper, so there it takes Theme.danger, which reads. At Night without a
/// theme, and while disabled, it looks as iOS draws it. Menus and "Are you sure?" pop-ups draw their own red on
/// their own background: use a plain `Button(role: .destructive)` in those.
struct DestructiveButton: View {
    private let title: Text
    private let systemImage: String?
    private let action: () -> Void
    @Environment(\.isEnabled) private var isEnabled
    @Environment(\.colorScheme) private var scheme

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
            label.accentWords().modifier(ReadableTone(tone: isEnabled ? Theme.dangerText(in: scheme) : nil))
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

/// A button in a form or on a card that is only words in the accent color ("Change picture", "Add
/// option"). A plain `Button` there is regular weight, and a thin line of color on Paper's light
/// cards was hard to see (Connor, 2026-12-25). Links, share links and photo pickers take
/// `accentWords()` instead. Not for a button with a fill, a row in ink, or a menu's rows.
struct AccentButton: View {
    private let title: Text
    private let systemImage: String?
    private let action: () -> Void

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
        Button(action: action) {
            if let systemImage {
                Label { title } icon: { Image(systemName: systemImage) }.accentWords()
            } else {
                title.accentWords()
            }
        }
    }
}

extension View {
    /// Words in the accent color that do something are semibold everywhere (`AccentButton`).
    func accentWords() -> some View { fontWeight(.semibold) }
}

/// Save, Add or Send in a sheet's top bar, for its `.confirmationAction`. iOS fades one that can't
/// be used yet until it's hard to read on a theme's color (about 2:1), so there and on Paper it is
/// drawn in the bar's own ink instead, softened to about 3:1: clearly off, and still readable.
struct ConfirmButton: View {
    private let title: Text
    private let action: () -> Void
    @Environment(\.isEnabled) private var isEnabled
    @Environment(\.colorScheme) private var scheme

    init(_ title: LocalizedStringKey, action: @escaping () -> Void) {
        self.title = Text(title)
        self.action = action
    }

    @_disfavoredOverload
    init(_ title: some StringProtocol, action: @escaping () -> Void) {
        self.title = Text(title)
        self.action = action
    }

    var body: some View {
        Button(action: action) {
            title.modifier(ReadableTone(tone: isEnabled || !AppThemeStore.shared.fillsForms(in: scheme) ? nil : Theme.ink.opacity(scheme == .dark ? 0.65 : 0.5)))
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

private struct FillsRowsKey: EnvironmentKey {
    static let defaultValue = false
}

private struct WidensRowsKey: EnvironmentKey {
    static let defaultValue = false
}

extension EnvironmentValues {
    /// Inside `themedList()`: rows run to the sheet's edges.
    fileprivate var widensRows: Bool {
        get { self[WidensRowsKey.self] }
        set { self[WidensRowsKey.self] = newValue }
    }

    /// Inside `themedForm()`: each `Section` fills its own rows.
    fileprivate var fillsRows: Bool {
        get { self[FillsRowsKey.self] }
        set { self[FillsRowsKey.self] = newValue }
    }
}

/// Rows filled like your cards. Paper's own are solid: on see-through ones the system's white
/// would show again.
private struct ThemedRows: ViewModifier {
    let edgeToEdge: Bool
    @Environment(\.colorScheme) private var scheme

    func body(content: Content) -> some View {
        let store = AppThemeStore.shared
        let own = scheme == .light ? Theme.baseSurfaceRaised : nil
        let fill = store.fillsForms ? store.card ?? store.wash?.surface ?? Theme.baseSurface : own
        content.listRowBackground(fill.map { $0.padding(.horizontal, edgeToEdge ? -120 : 0).onCard() }).onCard()
    }
}

/// A row with no fill of its own in a `themedList()`, straight on the page.
private struct ClearRow: ViewModifier {
    @Environment(\.colorScheme) private var scheme

    func body(content: Content) -> some View {
        content.listRowBackground(AppThemeStore.shared.fillsForms(in: scheme) ? Color.clear : nil)
    }
}

private struct ThemedSheet: ViewModifier {
    @Environment(\.colorScheme) private var scheme

    func body(content: Content) -> some View {
        let store = AppThemeStore.shared
        content
            .background {
                if store.fillsForms ? store.onWash || !store.washesApp : scheme == .light { AmbientBackground() }
            }
            .onPage()
    }
}

private struct ThemedBar: ViewModifier {
    @Environment(\.colorScheme) private var scheme

    func body(content: Content) -> some View {
        content.background(AppThemeStore.shared.fillsForms(in: scheme) ? AnyShapeStyle(Theme.bg) : AnyShapeStyle(.bar))
    }
}

private struct ThemedForm: ViewModifier {
    let plain: Color?
    @Environment(\.colorScheme) private var scheme

    func body(content: Content) -> some View {
        let themed = AppThemeStore.shared.fillsForms(in: scheme)
        content
            // Always on: turning it off with the paper would rebuild the rows of an open sheet.
            .environment(\.fillsRows, true)
            .scrollContentBackground(themed ? .hidden : .automatic)
            .background {
                if themed { AmbientBackground() } else if let plain { plain.ignoresSafeArea() }
            }
            .onPage()
    }
}

extension View {
    /// A sheet's Form or List in your theme: your color behind it and your cards for rows. Without
    /// a theme, Paper's page and cards, or at Night the system's own look. Rows outside a `Section`
    /// need `themedRows()` as well. `plain` is what shows beside a form narrower than its sheet
    /// when it has the system's look.
    func themedForm(plain: Color? = nil) -> some View {
        modifier(ThemedForm(plain: plain))
    }

    /// The same behind a sheet that isn't a list, whose chips and cards already follow the theme.
    /// Not over a friend's plain page: the words there are the app's own, too soft for your color.
    func themedSheet() -> some View { modifier(ThemedSheet()) }

    /// Rows of a Form that sits on the app's backdrop: filled like your cards, tinted by your
    /// theme's color when those are see-through. Without either, Paper's cards, or at Night the
    /// system's own gray. Put it
    /// on the sections. `edgeToEdge` is for the rows of a `themedList()`.
    func themedRows(edgeToEdge: Bool = false) -> some View {
        modifier(ThemedRows(edgeToEdge: edgeToEdge))
    }

    /// A row that shows the page behind it, in a `themedList()`.
    func clearRow() -> some View { modifier(ClearRow()) }

    /// A plain list, whose rows' color also reaches under the folded Duo's side column: the rows
    /// stop short of it, which cut the color off in a straight line.
    func themedList() -> some View {
        listStyle(.plain).environment(\.widensRows, true)
    }

    /// `.primary`, `.secondary` and `.tertiary` inside this view as tones that read on your
    /// theme's color; nothing changes without one. Not around ordinary buttons: it recolors them.
    @ViewBuilder func themedInk() -> some View {
        if AppThemeStore.shared.fillsForms {
            foregroundStyle(Theme.ink, Theme.secondaryText, Theme.inkFaint)
        } else {
            self
        }
    }

    /// Behind a switch or a search box kept above a list: the system's bar, or your page's color.
    func themedBar() -> some View {
        modifier(ThemedBar())
    }

    /// A bar floating over the page (the reading timer, the audiobook, Undo): frosted glass, or
    /// your theme's color, which the gray frosting would hide. Solid there, because the page
    /// scrolls under it.
    func floatingBar(in shape: some Shape) -> some View {
        let store = AppThemeStore.shared
        // On a friend's page with no color the text has the app's own tones, made for the glass.
        let color = store.onWash ? store.wash?.bar : nil
        return background(color.map { AnyShapeStyle($0) } ?? AnyShapeStyle(.regularMaterial), in: shape).onCard()
    }

    /// Liquid Glass in your theme's color when it has one: the Duo's tab bar and the readers'
    /// controls. The color is painted on the glass, never given to it as a tint: glass strengthens
    /// a tint's color, more so over a dark page, which turned Paper's warm white cards yellow.
    @available(iOS 26.0, *)
    func themedGlass(in shape: some Shape, interactive: Bool = false) -> some View {
        background(AppThemeStore.shared.barTint ?? .clear, in: shape)
            .glassEffect(.regular.interactive(interactive), in: shape)
            .onCard()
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

    func body(content: Content) -> some View {
        content.background { SearchHintColor(hint: hint, typed: typed, color: Theme.searchHint).accessibilityHidden(true) }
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
                .accentWords()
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
