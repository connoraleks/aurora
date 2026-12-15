import SwiftUI
import UIKit

/// Aurora's design tokens, mirrored from the web app (`src/design/tokens.ts`):
/// "Night" (the default) is near-black with glass panels and cream pill buttons;
/// "Paper" is the same layout in warm editorial light. Views use these names, never raw colours.
enum Theme {
    static let bg = dynamic(light: .hex(0xF5F0E8), dark: .hex(0x0E0C0B))
    /// Glass panel fill (translucent, sits over the glow).
    static let surface = dynamic(light: .hex(0xFFFDF9, 0.72), dark: .hex(0xFFFFFF, 0.05))
    static let surfaceRaised = dynamic(light: .hex(0xFFFDF9), dark: .hex(0x1B1816))
    static let surfaceSunken = dynamic(light: .hex(0x211D18, 0.06), dark: .hex(0xFFFFFF, 0.07))
    static let line = dynamic(light: .hex(0x211D18, 0.10), dark: .hex(0xFFFFFF, 0.10))
    static let lineStrong = dynamic(light: .hex(0x211D18, 0.20), dark: .hex(0xFFFFFF, 0.20))
    static let ink = dynamic(light: .hex(0x211D18), dark: .hex(0xF4EFE4))
    static let inkMuted = dynamic(light: .hex(0x6B6156), dark: .hex(0xF4EFE4, 0.66))
    /// Kept at 4.5:1 or better against the page in both themes: it carries dates and help text.
    static let inkFaint = dynamic(light: .hex(0x776D62), dark: .hex(0xF4EFE4, 0.56))
    /// Primary actions: cream pills with dark text at night, ink pills on paper.
    static let primary = dynamic(light: .hex(0x211D18), dark: .hex(0xF4EFE4))
    static let primaryInk = dynamic(light: .hex(0xF7F3EC), dark: .hex(0x1D1611))
    static let accent = dynamic(light: .hex(0xB4532A), dark: .hex(0xF0B768))
    static let accentInk = dynamic(light: .hex(0xFFFAF5), dark: .hex(0x1D1611))
    static let accentSoft = dynamic(light: .hex(0xF6E4D9), dark: .hex(0xF0B768, 0.14))
    static let success = dynamic(light: .hex(0x2F7A4F), dark: .hex(0x7FD0A0))
    static let danger = dynamic(light: .hex(0xB42318), dark: .hex(0xF28B7D))

    /// Ambient glow colours behind every screen.
    static let glow = [
        dynamic(light: .hex(0xF2B48F), dark: .hex(0x7A3B2A)),
        dynamic(light: .hex(0xC9B8E8), dark: .hex(0x3B3A6B)),
        dynamic(light: .hex(0xF3D08F), dark: .hex(0x6B4A1F)),
    ]

    static let auroraColors = [Color(UIColor.hex(0xE8A44A)), Color(UIColor.hex(0xD9645A)), Color(UIColor.hex(0x7B5EA7))]

    /// The brand gradient, used for the wordmark and progress.
    static let aurora = LinearGradient(colors: auroraColors, startPoint: .leading, endPoint: .trailing)
    static let auroraVertical = LinearGradient(colors: auroraColors, startPoint: .top, endPoint: .bottom)

    /// Display type: the system serif (New York) stands in for the web's Fraunces.
    /// Follows the reader's text size like the body text around it, but grows at most
    /// `displayMaxScale` times so headings don't swamp a screen at accessibility sizes.
    static func display(_ size: CGFloat, weight: Font.Weight = .semibold) -> Font {
        .system(size: scaledDisplaySize(size), weight: weight, design: .serif)
    }

    /// Display type at exactly `size`, for text drawn inside a fixed shape (cover art,
    /// avatar initials) that must not grow with the text size.
    static func displayFixed(_ size: CGFloat, weight: Font.Weight = .semibold) -> Font {
        .system(size: size, weight: weight, design: .serif)
    }

    static let displayMaxScale: CGFloat = 1.5

    static func scaledDisplaySize(_ size: CGFloat, category: UIContentSizeCategory? = nil) -> CGFloat {
        let traits = category.map { UITraitCollection(preferredContentSizeCategory: $0) }
        let scaled = UIFontMetrics(forTextStyle: .title3).scaledValue(for: size, compatibleWith: traits)
        return min(scaled, size * displayMaxScale)
    }

    static func dynamic(light: UIColor, dark: UIColor) -> Color {
        Color(UIColor { $0.userInterfaceStyle == .dark ? dark : light })
    }
}

extension UIColor {
    static func hex(_ hex: UInt32, _ alpha: CGFloat = 1) -> UIColor {
        UIColor(
            red: CGFloat((hex >> 16) & 0xFF) / 255,
            green: CGFloat((hex >> 8) & 0xFF) / 255,
            blue: CGFloat(hex & 0xFF) / 255,
            alpha: alpha
        )
    }
}

// MARK: - Surfaces

/// A frosted glass panel, the basic container of the Sleek Night look.
struct GlassPanel: ViewModifier {
    var cornerRadius: CGFloat = 24
    var padding: CGFloat = 20

    func body(content: Content) -> some View {
        content
            .padding(padding)
            .background {
                RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                    .fill(.ultraThinMaterial)
                    .overlay(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous).fill(Theme.surface))
            }
            .overlay(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous).stroke(Theme.line, lineWidth: 1))
            .clipShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
    }
}

extension View {
    func glassPanel(cornerRadius: CGFloat = 24, padding: CGFloat = 20) -> some View {
        modifier(GlassPanel(cornerRadius: cornerRadius, padding: padding))
    }
}

/// The screen background: near-black (or paper) lit by a soft glow, optionally tinted
/// by a blurred book cover, like the website's Home.
struct AmbientBackground: View {
    var cover: UIImage?
    /// Settings → Appearance: "cover", "calm" (no colour blobs) or "plain", and a 0–150 strength.
    @AppStorage(AppearancePrefs.backdropStyleKey) private var style = "cover"
    @AppStorage(AppearancePrefs.backdropIntensityKey) private var intensity = 100

    var body: some View {
        let scale = style == "plain" ? 0 : Double(intensity) / 100
        ZStack {
            Theme.bg
            GeometryReader { geo in
                let w = geo.size.width
                ZStack {
                    Circle().fill(Theme.glow[0]).frame(width: w * 1.1).offset(x: -w * 0.45, y: -w * 0.55)
                    Circle().fill(Theme.glow[1]).frame(width: w * 1.0).offset(x: w * 0.55, y: w * 0.2)
                    Circle().fill(Theme.glow[2]).frame(width: w * 0.9).offset(x: -w * 0.2, y: geo.size.height * 0.75)
                }
                .blur(radius: 90)
                .opacity(style == "cover" ? min(1, 0.45 * scale) : 0)

                if let cover {
                    Image(uiImage: cover)
                        .resizable()
                        .scaledToFill()
                        .frame(width: w, height: geo.size.height * 0.6)
                        .clipped()
                        .blur(radius: 60)
                        .opacity(min(1, 0.5 * scale))
                        .mask(LinearGradient(colors: [.black, .black.opacity(0.6), .clear], startPoint: .top, endPoint: .bottom))
                        .transition(.opacity)
                }
            }
        }
        .ignoresSafeArea()
    }
}

extension View {
    /// Puts the app backdrop behind a whole screen. It stretches the screen to every edge first:
    /// a `.background` only covers its view's own frame, and a ScrollView showing just a spinner
    /// is only as wide as the spinner, which left a thin strip of backdrop while pages loaded.
    func ambientBackground(cover: UIImage? = nil) -> some View {
        frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(AmbientBackground(cover: cover))
    }
}

extension View {
    /// A navigation bar whose back and menu buttons float over the backdrop. On iOS 26 and
    /// later the system's soft scroll edge fades content out under the bar, so scrolled text
    /// never collides with the buttons; earlier systems keep the bar's background hidden.
    @ViewBuilder func floatingNavigationBar() -> some View {
        if #available(iOS 26.0, *) {
            scrollEdgeEffectStyle(.soft, for: .top)
        } else {
            toolbarBackground(.hidden, for: .navigationBar)
        }
    }
}

extension View {
    /// A floating action pinned above the bottom edge (Discussion's "Add a comment"). The
    /// content scrolling under it fades out on iOS 26 and later, and sits behind a soft
    /// material before that, so the button never lands on top of readable text.
    @ViewBuilder func bottomActionBar<Bar: View>(@ViewBuilder _ bar: () -> Bar) -> some View {
        if #available(iOS 26.0, *) {
            safeAreaBar(edge: .bottom) { bar() }
                .scrollEdgeEffectStyle(.soft, for: .bottom)
        } else {
            safeAreaInset(edge: .bottom) {
                bar()
                    .frame(maxWidth: .infinity)
                    .padding(.top, 10)
                    .background(.ultraThinMaterial)
            }
        }
    }
}

extension View {
    /// A side-scrolling row that runs to the edge of the page instead of stopping at its
    /// margin: the first item still lines up with the page's text, and the rest slide off the
    /// edge rather than being cut square at the margin. `inset` is the page's side padding.
    @ViewBuilder func bleedsToPageEdge(_ inset: CGFloat = 20) -> some View {
        if inset > 0 {
            contentMargins(.horizontal, inset, for: .scrollContent)
                .padding(.horizontal, -inset)
        } else {
            self
        }
    }
}

/// A side-scrolling row of cards or pills that bleeds to the page edge (see `bleedsToPageEdge`).
struct PageRow<Content: View>: View {
    var inset: CGFloat = 20
    @ViewBuilder let content: Content
    /// Sides where the iPhone Duo's status column (clock, toolbar buttons, tab bar) sits.
    @State private var columnSides = SideStatusColumn.Sides()

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) { content }
            // Cover and card shadows spill past the row instead of being cut into a box.
            .scrollClipDisabled()
            .bleedsToPageEdge(inset)
            // Shadows may spill above and below, but nothing past the page's side edges: on
            // the iPhone Duo that's where the tab bar sits in the status column. Beside that
            // column the last few points fade, so the cut-off item reads as "more this way".
            .mask {
                HStack(spacing: 0) {
                    if columnSides.leading { edgeFade(.trailing) }
                    Rectangle()
                    if columnSides.trailing { edgeFade(.leading) }
                }
                .padding(.vertical, -40)
            }
            .onGeometryChange(for: CGFloat.self, of: { $0.size.width }) { _ in
                // Read after the fold/rotation settles; the window's insets lag the size change.
                Task { @MainActor in
                    try? await Task.sleep(for: .milliseconds(150))
                    columnSides = SideStatusColumn.sides()
                }
            }
    }

    /// The last few points before the column, faded so the cut-off item reads as "more this way".
    @ViewBuilder private func edgeFade(_ opaqueSide: UnitPoint) -> some View {
        #if DEBUG
        let hard = UserDefaults.standard.string(forKey: "rowEdge") == "hard" // -rowEdge hard, for comparing
        #else
        let hard = false
        #endif
        if !hard {
            LinearGradient(colors: [.black, .clear], startPoint: opaqueSide,
                           endPoint: opaqueSide == .leading ? .trailing : .leading)
                .frame(width: 28)
        }
    }
}

// MARK: - Controls

/// Pill buttons: `.primary` is the cream pill, `.secondary` a glass pill.
struct PillButtonStyle: ButtonStyle {
    enum Kind { case primary, secondary }
    var kind: Kind = .primary
    var fullWidth = false
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.body.weight(.semibold))
            .lineLimit(1)
            .minimumScaleFactor(0.75) // shrink a little before truncating ("Log progr…") at large sizes
            .frame(maxWidth: fullWidth ? .infinity : nil)
            .padding(.vertical, 13)
            .padding(.horizontal, 22)
            .foregroundStyle(kind == .primary ? Theme.primaryInk : Theme.ink)
            .background {
                Capsule().fill(kind == .primary ? AnyShapeStyle(Theme.primary) : AnyShapeStyle(Theme.surface))
            }
            .overlay { if kind == .secondary { Capsule().stroke(Theme.line) } }
            .opacity(configuration.isPressed ? 0.85 : (isEnabled ? 1 : 0.5))
            .scaleEffect(configuration.isPressed ? 0.98 : 1)
    }
}

extension ButtonStyle where Self == PillButtonStyle {
    static var pill: PillButtonStyle { PillButtonStyle() }
    static var pillSecondary: PillButtonStyle { PillButtonStyle(kind: .secondary) }
    static var pillWide: PillButtonStyle { PillButtonStyle(fullWidth: true) }
    static var pillSecondaryWide: PillButtonStyle { PillButtonStyle(kind: .secondary, fullWidth: true) }
}

/// A small glass chip, e.g. "🔥 5-day streak".
struct Chip: View {
    let text: String

    var body: some View {
        Text(text)
            .font(.footnote.weight(.semibold))
            .foregroundStyle(Theme.ink)
            .lineLimit(1)
            .minimumScaleFactor(0.7)
            .padding(.horizontal, 12)
            .padding(.vertical, 6)
            .background(Capsule().fill(Theme.surface))
            .overlay(Capsule().stroke(Theme.line))
    }
}

/// Small spaced capitals above a heading: "TUESDAY EVENING", "CONTINUE READING".
struct Overline: View {
    let text: String
    var color: Color = Theme.inkFaint

    init(_ text: String, color: Color = Theme.inkFaint) {
        self.text = text
        self.color = color
    }

    var body: some View {
        Text(text.uppercased())
            .font(.caption.weight(.semibold))
            .tracking(2.4)
            .lineLimit(2)
            .minimumScaleFactor(0.5)
            // Shrink only for width. Without this, a two-column layout measuring a tight height
            // shrank "CONTINUE READING" to half size on the unfolded Duo and iPad.
            .fixedSize(horizontal: false, vertical: true)
            .foregroundStyle(color)
    }
}

/// A thin progress bar in the aurora gradient.
struct AuroraProgressBar: View {
    var fraction: Double
    var height: CGFloat = 4

    var body: some View {
        GeometryReader { geo in
            ZStack(alignment: .leading) {
                Capsule().fill(Theme.surfaceSunken)
                Capsule()
                    .fill(Theme.aurora)
                    .frame(width: max(0, min(1, fraction)) * geo.size.width)
            }
        }
        .frame(height: height)
        .accessibilityElement()
        .accessibilityLabel("Progress")
        .accessibilityValue("\(Int((fraction * 100).rounded())) percent")
    }
}

/// A text field in a glass well.
struct GlassFieldStyle: ViewModifier {
    func body(content: Content) -> some View {
        content
            .padding(14)
            .foregroundStyle(Theme.ink)
            .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Theme.surface))
            .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).stroke(Theme.line))
    }
}

extension View {
    func glassField() -> some View { modifier(GlassFieldStyle()) }
}
