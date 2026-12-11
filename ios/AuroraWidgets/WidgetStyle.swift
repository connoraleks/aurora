import SwiftUI
import WidgetKit

/// Sleek Night for widgets: the app's dark palette, cream ink, serif titles, aurora progress.
/// (Mirrors Theme.swift; the widget extension doesn't compile the app's design files.)
enum WidgetTheme {
    static let bg = Color(red: 14 / 255, green: 12 / 255, blue: 11 / 255)
    static let ink = Color(red: 244 / 255, green: 239 / 255, blue: 228 / 255)
    static let inkMuted = ink.opacity(0.66)
    static let inkFaint = ink.opacity(0.42)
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
private struct CoverImage: View {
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

    var body: some View {
        GeometryReader { geo in
            ZStack(alignment: .leading) {
                Capsule().fill(WidgetTheme.track)
                Capsule()
                    .fill(WidgetTheme.aurora)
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

    var body: some View {
        ZStack {
            WidgetTheme.bg
            if let cover {
                if let image = WidgetStore.coverImage(cover.coverFile) {
                    Image(uiImage: image).resizable().scaledToFill().blur(radius: 28).opacity(0.5)
                } else {
                    let hue = WidgetCover.hue(for: cover.title)
                    RadialGradient(colors: [Color(hue: hue, saturation: 0.5, brightness: 0.45), .clear], center: .topLeading, startRadius: 0, endRadius: 260)
                        .opacity(0.7)
                }
            }
            LinearGradient(colors: [.black.opacity(0.05), .black.opacity(0.45)], startPoint: .top, endPoint: .bottom)
        }
    }
}

/// Shown before the app has written a snapshot (signed out, first launch, or no App Group).
struct SetupNote: View {
    var text = "Open Book Worms to see your reading here."

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Image(systemName: "book.closed")
                .font(.title3)
                .foregroundStyle(WidgetTheme.accent)
            Spacer(minLength: 0)
            Text(text)
                .font(.caption)
                .foregroundStyle(WidgetTheme.inkMuted)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
    }
}

extension WidgetSnapshot.Book {
    var percentText: String { "\(Int(percent.rounded()))%" }
}
