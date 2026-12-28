import SwiftUI
import UIKit

/// A book cover: the local cover image, else the catalog cover URL, else a tinted
/// placeholder with the title set in serif (as on the website).
struct BookCoverView: View {
    let title: String
    var author: String?
    var image: UIImage?
    var url: URL?
    var width: CGFloat?
    /// How far to go for remote art. Nil: decided by `width` (CoverImages.detail(forWidth:)).
    /// A big cover that takes the space it's given says `.full` itself.
    var detail: CoverImages.Detail?
    /// A book to pick up, on a shelf or in a stack, rather than a picture of its cover: nearly
    /// square corners, a crease beside its spine, the edge of its pages and a shadow close under
    /// it (`LitBook` on the website).
    var lit = false
    /// How much of a lit book's shadow to draw. Books behind the first in a stack draw less, or
    /// their shadows add up to a dark patch under it.
    var shadowStrength = 1.0

    private var shape: CoverShape { CoverShape(lit: lit) }

    var body: some View {
        // The 2:3 frame comes first and the art is laid over it, so an image of any shape
        // fills the frame and is clipped to it. (Sizing the image itself let a wide
        // wraparound scan stretch the tile over the next book: The Maze Runner.)
        Color.clear
            .frame(width: width, height: width.map { $0 * 1.5 })
            .aspectRatio(2.0 / 3.0, contentMode: .fit)
            .overlay {
                CoverArt(title: title, author: author, image: image, url: url, width: width, detail: detail)
            }
            .overlay { if lit { BookLight() } }
            .contentShape(shape)
            .clipShape(shape)
            .overlay(shape.stroke(lit ? .white.opacity(0.14) : Theme.line, lineWidth: lit ? 0.5 : 1))
            // Its pages, past the cover at the side away from the spine.
            .background { if lit { shape.fill(.black.opacity(0.5)).offset(x: 1, y: 0.5) } }
            // In a link that opens the book's page, the page grows from here (CoverZoom.swift).
            .coverZoomSource()
            // A lit book's shadow is cast by one plain shape a little smaller than it. On the cover
            // itself each layer of a book would cast its own, and they'd add up to near black.
            .background {
                if lit {
                    shape.inset(by: 2).fill(.black)
                        .shadow(color: .black.opacity(0.42 * shadowStrength), radius: 5.5, x: 5, y: 5)
                }
            }
            .shadow(color: .black.opacity(lit ? 0 : 0.35), radius: lit ? 0 : 16, x: 0, y: lit ? 0 : 10)
            .accessibilityLabel(author.map { "\(title) by \($0)" } ?? title)
    }
}

/// A cover's outline. Its corners follow its size, so a small cover in a row is a small book
/// rather than a pill; a book on a shelf is nearly square. The website's `BookCover` does the same.
struct CoverShape: InsettableShape {
    var lit = false
    private var inset: CGFloat = 0

    init(lit: Bool = false) { self.lit = lit }

    /// A tenth of the width, up to 10.
    static func radius(forWidth width: CGFloat) -> CGFloat { min(10, width / 10) }

    func path(in rect: CGRect) -> Path {
        let round = Self.radius(forWidth: rect.width)
        let spine = lit ? 3 : round, edge = lit ? 5 : round
        return UnevenRoundedRectangle(topLeadingRadius: spine, bottomLeadingRadius: spine, bottomTrailingRadius: edge,
                                      topTrailingRadius: edge, style: .continuous)
            .inset(by: inset)
            .path(in: rect)
    }

    func inset(by amount: CGFloat) -> CoverShape {
        var shape = self
        shape.inset += amount
        return shape
    }
}

/// The light on a book standing on a shelf: bright along the spine's edge, dark in the crease
/// beside it, and a little shine across the top. The same stops as the website's .book-lit.
private struct BookLight: View {
    var body: some View {
        ZStack {
            LinearGradient(stops: [
                .init(color: .white.opacity(0.26), location: 0), .init(color: .white.opacity(0.05), location: 0.02), .init(color: .black.opacity(0.3), location: 0.042),
                .init(color: .white.opacity(0.13), location: 0.06), .init(color: .white.opacity(0), location: 0.11),
            ], startPoint: .leading, endPoint: .trailing)
            LinearGradient(stops: [
                .init(color: .white.opacity(0.16), location: 0), .init(color: .white.opacity(0), location: 0.2),
                .init(color: .black.opacity(0), location: 0.74), .init(color: .black.opacity(0.2), location: 1),
            ], startPoint: .top, endPoint: .bottom)
        }
        .allowsHitTesting(false)
    }
}

/// A cover's art alone, filling the space it's given: the local image, else the catalog's, else
/// the tinted stand-in. `BookCoverView` frames it; a reflection, a glow and the band of covers
/// on a profile show it as it is.
struct CoverArt: View {
    let title: String
    var author: String?
    var image: UIImage?
    var url: URL?
    var width: CGFloat?
    var detail: CoverImages.Detail?
    /// The title on the stand-in. Off where the art is only color.
    var words = true

    var body: some View {
        if let image {
            CoverFill(image: image)
        } else if let url {
            RemoteCover(url: url, maxPixels: CoverImages.maxPixels(forWidth: width),
                        detail: detail ?? CoverImages.detail(forWidth: width)) { placeholder }
        } else {
            placeholder
        }
    }

    /// The placeholder's two colors, top then bottom: one hue per title, the same at every launch
    /// (hashValue changes). What a book with no cover glows with, too (GlowBook).
    static func tone(for title: String) -> [UIColor] {
        let hue = Double(title.unicodeScalars.reduce(0) { ($0 &* 31 &+ Int($1.value)) & 0xFFFF } % 360) / 360
        return [UIColor(hue: hue, saturation: 0.35, brightness: 0.45, alpha: 1), UIColor(hue: hue, saturation: 0.45, brightness: 0.14, alpha: 1)]
    }

    private var placeholder: some View {
        ZStack(alignment: .bottomLeading) {
            LinearGradient(colors: Self.tone(for: title).map { Color($0) }, startPoint: .top, endPoint: .bottom)
            // Tiny covers (lists, rows) show just the colour, as on the website; the title
            // would only truncate to "…". The accessibility label still carries it. (56 pt, the
            // Clubs list card, still fits a short title in the narrow type.)
            if words, (width ?? .infinity) >= 56 {
            // Narrow covers get smaller type (and no author) so a long word fits on a line
            // instead of breaking in the middle ("Lanter / n").
            let narrow = (width ?? .infinity) < 96
            VStack(alignment: .leading, spacing: 4) {
                Text(title)
                    .font(Theme.displayFixed(narrow ? 11 : 15))
                    .foregroundStyle(.white)
                    .lineLimit(narrow ? 4 : 3)
                    .minimumScaleFactor(0.7)
                if let author, !narrow {
                    Text(author.uppercased())
                        .font(.system(size: 8, weight: .semibold))
                        .tracking(1.2)
                        .foregroundStyle(.white.opacity(0.7))
                        .lineLimit(1)
                }
            }
            .padding(narrow ? 6 : 10)
            }
        }
    }
}

/// Cover art filling its frame. A wide image is usually a wraparound scan (back, spine and
/// front in one), so it shows the right-hand side: the front cover. A square one is usually
/// audiobook art, whose title runs edge to edge: it's shown whole, on a blurred copy of itself.
struct CoverFill: View {
    let image: UIImage

    /// Audiobook art and the like: about as wide as tall.
    static func isSquare(_ size: CGSize) -> Bool {
        guard size.height > 0 else { return false }
        return (0.9...1.12).contains(size.width / size.height)
    }

    var body: some View {
        if Self.isSquare(image.size) {
            Color.clear
                .overlay { Image(uiImage: image).resizable().scaledToFill().blur(radius: 14).opacity(0.75) }
                .overlay { Image(uiImage: image).resizable().scaledToFit() }
                .clipped()
        } else {
            let wide = image.size.width > image.size.height
            Color.clear.overlay(alignment: wide ? .trailing : .center) {
                Image(uiImage: image).resizable().scaledToFill()
            }
            .clipped()
        }
    }
}

/// A remote cover, drawn from memory on the first frame when it has been seen before.
struct RemoteCover<Placeholder: View>: View {
    let url: URL
    let maxPixels: Int
    let detail: CoverImages.Detail
    @ViewBuilder var placeholder: () -> Placeholder
    @State private var image: UIImage?

    init(url: URL, maxPixels: Int, detail: CoverImages.Detail = .full, @ViewBuilder placeholder: @escaping () -> Placeholder) {
        self.url = url
        self.maxPixels = maxPixels
        self.detail = detail
        self.placeholder = placeholder
        _image = State(initialValue: CoverImages.cached(url, maxPixels: maxPixels, detail: detail))
    }

    var body: some View {
        Group {
            if let image {
                CoverFill(image: image)
            } else {
                placeholder()
            }
        }
        .task(id: url) {
            // @State keeps the previous cover when the URL changes (a new pick), so always
            // swap in this URL's art: from memory at once when it's there, else once loaded.
            if let hit = CoverImages.cached(url, maxPixels: maxPixels, detail: detail) { image = hit }
            // A stand-in (the picker's thumbnail) shows until the full art has loaded.
            if !CoverImages.isLoaded(url, maxPixels: maxPixels, detail: detail),
               let full = await CoverImages.image(for: url, maxPixels: maxPixels, detail: detail) {
                image = full
            }
        }
    }
}

/// Loads a remote cover into a UIImage, for the blurred backdrop and for picking a cover's
/// color (widgets). Neither shows any detail, so it's the catalog's own copy: no lookup for
/// bigger art and no sharpening.
@MainActor
enum CoverLoader {
    static func image(for url: URL, sharpened: SharpenedCovers = .shared) async -> UIImage? {
        await CoverImages.image(for: url, maxPixels: 900, detail: .catalog, sharpened: sharpened)
    }
}
