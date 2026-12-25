import AppIntents
import SwiftUI
import WidgetKit

/// Sleek Night for widgets: the app's dark palette, cream ink, serif titles, aurora progress.
/// (Mirrors Theme.swift; the widget extension doesn't compile the app's design files.)
enum WidgetTheme {
    static let bg = Color(red: 14 / 255, green: 12 / 255, blue: 11 / 255)
    static let ink = Color(red: 244 / 255, green: 239 / 255, blue: 228 / 255)
    static let inkMuted = ink.opacity(0.66)
    static let inkFaint = ink.opacity(0.56)  // same as the app (4.5:1 on bg)
    static let accent = Color(red: 240 / 255, green: 183 / 255, blue: 104 / 255)
    static let track = Color.white.opacity(0.12)
    static let auroraColors = [
        Color(red: 232 / 255, green: 164 / 255, blue: 74 / 255),
        Color(red: 217 / 255, green: 100 / 255, blue: 90 / 255),
        Color(red: 123 / 255, green: 94 / 255, blue: 167 / 255),
    ]
    static let aurora = LinearGradient(colors: auroraColors, startPoint: .leading, endPoint: .trailing)

    static func display(_ size: CGFloat, weight: Font.Weight = .semibold) -> Font {
        .system(size: size, weight: weight, design: .serif)
    }

    /// Small caps-style overline ("READING NOW").
    static let overline = Font.system(size: 10, weight: .semibold)
}

/// The accent colors a widget draws with: the app's amber and aurora, or your theme's accent
/// when the widget's background is "My theme". Set on a widget's root view and read by the
/// shared pieces (progress bars, the streak flame, the + button's Undo).
struct WidgetPalette {
    var accent: Color
    var auroraColors: [Color]
    /// True for your theme's accent: the Cover widget's see-through buttons take it too.
    var isThemed = false
    /// What a see-through button is filled with where the usual tint would leave its text too faint.
    var buttonFill: Color?
    var aurora: LinearGradient { LinearGradient(colors: auroraColors, startPoint: .leading, endPoint: .trailing) }

    static let standard = WidgetPalette(accent: WidgetTheme.accent, auroraColors: WidgetTheme.auroraColors)

    /// Your theme's accent, as the app draws progress with it (accent, accent, lighter tone).
    init(theme: WidgetAppTheme?) {
        if let accent = Color(hex: theme?.accent) {
            self.init(accent: accent, auroraColors: [accent, accent, Color(hex: theme?.accentHover) ?? accent], isThemed: true)
        } else {
            self = .standard
        }
    }

    init(accent: Color, auroraColors: [Color], isThemed: Bool = false) {
        self.accent = accent
        self.auroraColors = auroraColors
        self.isThemed = isThemed
    }

    /// A see-through button's fill and edge: frosted white, or your accent on My theme.
    var quietFill: Color { buttonFill ?? (isThemed ? accent.opacity(0.24) : Color.white.opacity(0.18)) }
    var quietEdge: Color { isThemed ? accent.opacity(0.7) : Color.white.opacity(0.25) }
}

private struct WidgetPaletteKey: EnvironmentKey {
    static let defaultValue = WidgetPalette.standard
}

extension EnvironmentValues {
    var widgetPalette: WidgetPalette {
        get { self[WidgetPaletteKey.self] }
        set { self[WidgetPaletteKey.self] = newValue }
    }
}

/// A book cover from the App Group, else a tinted placeholder with the title (as in the app).
struct WidgetCover: View {
    let book: WidgetSnapshot.Book
    let width: CGFloat
    var radius: CGFloat = 6

    var body: some View {
        Group {
            if let image = WidgetStore.coverImage(book.coverFile) {
                CoverImage(image: image)
            } else {
                placeholder
            }
        }
        .frame(width: width, height: width * 1.5)
        .clipShape(RoundedRectangle(cornerRadius: radius, style: .continuous))
        .shadow(color: .black.opacity(0.45), radius: 8, y: 4)
    }

    private var placeholder: some View {
        let hue = Self.hue(for: book.title)
        return ZStack(alignment: .topLeading) {
            LinearGradient(
                colors: [Color(hue: hue, saturation: 0.35, brightness: 0.45), Color(hue: hue, saturation: 0.45, brightness: 0.14)],
                startPoint: .top,
                endPoint: .bottom
            )
            if width >= 40 {
                Text(book.title)
                    .font(WidgetTheme.display(max(8, width / 6)))
                    .foregroundStyle(.white)
                    .lineLimit(3)
                    .padding(width / 10)
            }
        }
    }

    /// Same stable hue as the app's BookCoverView.
    static func hue(for title: String) -> Double {
        Double(title.unicodeScalars.reduce(0) { ($0 &* 31 &+ Int($1.value)) & 0xFFFF } % 360) / 360
    }
}

/// Keeps covers in color when the Home Screen is tinted or clear (iOS 18+).
struct CoverImage: View {
    let image: UIImage

    var body: some View {
        if #available(iOS 18.0, *) {
            Image(uiImage: image).resizable().widgetAccentedRenderingMode(.fullColor).scaledToFill()
        } else {
            Image(uiImage: image).resizable().scaledToFill()
        }
    }
}

/// The aurora progress bar.
struct AuroraBar: View {
    /// 0–100.
    let percent: Double
    var height: CGFloat = 5
    @Environment(\.widgetPalette) private var palette

    var body: some View {
        GeometryReader { geo in
            ZStack(alignment: .leading) {
                Capsule().fill(WidgetTheme.track)
                Capsule()
                    .fill(palette.aurora)
                    .frame(width: max(height, geo.size.width * min(max(percent, 0), 100) / 100))
                    .widgetAccentable()
            }
        }
        .frame(height: height)
    }
}

/// The widget background: night, with the book's cover blurred behind (Home's backdrop, small).
/// In tinted and clear modes the system swaps this for glass.
struct NightBackground: View {
    var cover: WidgetSnapshot.Book?
    /// Soft cover: the art's light and shape with most of its colour taken out.
    var muted = false

    var body: some View {
        ZStack {
            WidgetTheme.bg
            if let cover {
                if let image = WidgetStore.coverImage(cover.coverFile, maxPixels: 360) {
                    Image(uiImage: image).resizable().scaledToFill().blur(radius: 28)
                        .saturation(muted ? 0.22 : 1)
                        .opacity(muted ? 0.42 : 0.5)
                } else {
                    let hue = WidgetCover.hue(for: cover.title)
                    RadialGradient(colors: [Color(hue: hue, saturation: muted ? 0.12 : 0.5, brightness: 0.45), .clear], center: .topLeading,
                                   startRadius: 0, endRadius: 260)
                        .opacity(0.7)
                }
            }
            LinearGradient(colors: [.black.opacity(0.05), .black.opacity(0.45)], startPoint: .top, endPoint: .bottom)
        }
    }
}

/// A widget's background, picked in Edit Widget (Continue reading, Book and stats). Cover color
/// was the only look before there was a choice, so widgets already on a Home Screen keep it.
/// Real see-through glass is Apple's own Clear Home Screen look (Edit › Customize › Clear),
/// which swaps any of these for system glass; widgets can't show the wallpaper on their own.
/// The same background has the same name on every widget: `ShelfBackground` and `CoverColors` share
/// these words. iOS reads the names from the source, so they can't share a constant;
/// src/design/widget-names.test.ts keeps them equal.
enum WidgetBackdrop: String, AppEnum {
    case clear, night, softCover, cover, theme

    static var typeDisplayRepresentation: TypeDisplayRepresentation = "Background"
    static var caseDisplayRepresentations: [WidgetBackdrop: DisplayRepresentation] = [
        .clear: "Smoked glass",
        .night: "Night glow",
        .softCover: "Your book's cover, muted",
        .cover: "Your book's cover",
        .theme: "My app theme",
    ]
}

/// The background a `WidgetBackdrop` names. `book` is the book whose art the cover looks use;
/// `theme` is your app theme, for "My theme".
struct BackdropView: View {
    let backdrop: WidgetBackdrop
    var book: WidgetSnapshot.Book?
    var theme: WidgetAppTheme?

    var body: some View {
        switch backdrop {
        case .clear: ClearGlassBackground()
        case .night: AuroraNightBackground()
        case .softCover: NightBackground(cover: book, muted: true)
        case .cover: NightBackground(cover: book)
        case .theme:
            // What your app shows behind its screens: your backdrop's colors, the book's cover
            // (theme "Book cover"), or the app's own glow (no theme, or one without a backdrop).
            switch theme?.backdrop {
            case .wash: ThemeWashBackground(colors: theme?.wash ?? [])
            case .cover: NightBackground(cover: book)
            case .glow, nil: AuroraNightBackground()
            }
        }
    }
}

/// "My theme": your backdrop's colors corner to corner, like the wash behind the app's screens.
/// The app already mixed them over the widget's night only as strongly as keeps every bit of
/// widget text readable (WidgetThemeSync), so nothing darkens them here.
struct ThemeWashBackground: View {
    let colors: [String]

    var body: some View {
        let stops = colors.compactMap { Color(hex: $0) }
        ZStack {
            WidgetTheme.bg
            if !stops.isEmpty {
                LinearGradient(colors: stops, startPoint: .topLeading, endPoint: .bottomTrailing)
            }
        }
    }
}

/// Neutral smoked glass: cool graphite, lit from the top left, with a hairline edge. Matches the
/// system's own dark widgets, so the only colour on the tile is the book's.
struct ClearGlassBackground: View {
    var body: some View {
        ZStack {
            LinearGradient(colors: [Color(red: 0.169, green: 0.180, blue: 0.208), Color(red: 0.118, green: 0.125, blue: 0.149),
                                    Color(red: 0.086, green: 0.090, blue: 0.106)],
                           startPoint: UnitPoint(x: 0.3, y: 0), endPoint: UnitPoint(x: 0.7, y: 1))
            RadialGradient(colors: [.white.opacity(0.10), .clear], center: UnitPoint(x: 0.15, y: 0), startRadius: 0, endRadius: 240)
            // Half of this line falls outside the tile's rounded edge, leaving a 0.5pt rim.
            ContainerRelativeShape().stroke(.white.opacity(0.14), lineWidth: 1)
        }
    }
}

/// The app's warm night with a faint aurora glow: amber at the top left, violet at the bottom
/// right. The same on every book.
struct AuroraNightBackground: View {
    var body: some View {
        ZStack {
            WidgetTheme.bg
            RadialGradient(colors: [WidgetTheme.auroraColors[0].opacity(0.16), .clear], center: .topLeading, startRadius: 0, endRadius: 260)
            RadialGradient(colors: [WidgetTheme.auroraColors[2].opacity(0.2), .clear], center: .bottomTrailing, startRadius: 0, endRadius: 260)
        }
    }
}

/// Shown before the app has written a snapshot (signed out, first launch, or no App Group).
struct SetupNote: View {
    var text = "Open Book Worms to see your reading here."
    var ink = WidgetTheme.inkMuted
    @Environment(\.widgetPalette) private var palette

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Image(systemName: "book.closed")
                .font(.title3)
                .foregroundStyle(palette.accent)
            Spacer(minLength: 0)
            Text(text)
                .font(.caption)
                .foregroundStyle(ink)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
    }
}

extension Color {
    init(_ colour: SpineColour.RGB) {
        self.init(red: colour.r, green: colour.g, blue: colour.b)
    }
}

extension WidgetSnapshot.Book {
    var percentText: String { Percent.text(percent) }
}

extension Color {
    /// "#RRGGBB", else nil.
    init?(hex: String?) {
        guard let hex, hex.hasPrefix("#"), hex.count == 7, let v = Int(hex.dropFirst(), radix: 16) else { return nil }
        self.init(red: Double((v >> 16) & 0xFF) / 255, green: Double((v >> 8) & 0xFF) / 255, blue: Double(v & 0xFF) / 255)
    }
}

extension WidgetSnapshot.Book {
    /// The cover's colour, else the same stable hue the placeholder cover uses.
    var tintColor: Color {
        Color(hex: tint) ?? Color(hue: WidgetCover.hue(for: title), saturation: 0.45, brightness: 0.5)
    }
}

/// A widget's + button: logs one step without opening the app. When the step would reach the
/// end of the book it becomes "Finish", which opens the book in the app instead (100% finishes
/// a book, so that never happens from a widget by accident). Right after a tap it says what was
/// logged and offers Undo.
struct LogButton: View {
    let book: WidgetSnapshot.Book
    let entry: SnapshotEntry
    var compact = false
    /// A see-through + (on cover art, beside a cream Continue button) instead of a cream one.
    var quiet = false
    @Environment(\.widgetPalette) private var palette

    var body: some View {
        let step = WidgetLogStep.step(for: book, pages: entry.pagesPerTap, minutes: entry.minutesPerTap)
        if let undo = entry.undo, undo.entryId == book.id {
            Button(intent: UndoReadingLogIntent(logId: undo.logId)) {
                if compact {
                    pill(Image(systemName: "arrow.uturn.backward"), primary: false)
                } else {
                    HStack(spacing: 6) {
                        Image(systemName: "checkmark").foregroundStyle(palette.accent)
                        Text(undo.text).foregroundStyle(WidgetTheme.ink)
                        Text("Undo").underline()
                    }
                    .font(.system(size: 12, weight: .semibold))
                    .frame(height: 28)
                }
            }
            .buttonStyle(.plain)
            .accessibilityLabel("\(undo.text). Undo")
        } else if WidgetActions.next(step: step, for: book) != nil {
            Button(intent: LogReadingIntent(entryId: book.id, step: step)) {
                pill(Text(compact ? "+" : step.label), primary: !quiet)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Log \(step.amountText) of \(book.title)")
        } else {
            Link(destination: AuroraLink.book(book.bookId)) {
                pill(compact ? AnyView(Image(systemName: "checkmark")) : AnyView(Text("Finish")), primary: false)
            }
            .accessibilityLabel("Finish \(book.title) in Book Worms")
        }
    }

    private func pill(_ content: some View, primary: Bool) -> some View {
        content
            .font(.system(size: compact ? 17 : 12, weight: .semibold))
            .foregroundStyle(primary ? Color(red: 26 / 255, green: 21 / 255, blue: 18 / 255) : WidgetTheme.ink)
            .padding(.horizontal, compact ? 0 : 12)
            .frame(width: compact ? 34 : nil, height: compact ? 34 : 28)
            .background(Capsule().fill(primary ? WidgetTheme.ink : quiet ? palette.quietFill : Color.white.opacity(0.14)))
            .overlay(Capsule().strokeBorder(quiet && !primary ? palette.quietEdge : .clear, lineWidth: 1))
            .widgetAccentable()
    }
}

/// "7" with a flame, for the current streak. Hidden when there's no streak.
struct StreakChip: View {
    let streak: (current: Int, atRisk: Bool)?
    @Environment(\.widgetPalette) private var palette

    var body: some View {
        if let streak, streak.current > 0 {
            HStack(spacing: 2) {
                Image(systemName: "flame.fill").foregroundStyle(streak.atRisk ? WidgetTheme.inkMuted : palette.accent)
                Text("\(streak.current)").fontWeight(.semibold)
            }
            .font(.system(size: 11))
            .accessibilityLabel(streak.atRisk ? "\(streak.current)-day streak, read today to keep it" : "\(streak.current)-day streak")
        }
    }
}
