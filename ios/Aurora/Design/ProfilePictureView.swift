import SwiftUI

extension Path {
    /// One of our drawings' paths (only M, L, C and Z, absolute), in the drawing's own box.
    init(drawing d: String) {
        self.init()
        for step in BookplateRules.steps(d) {
            switch step {
            case .move(let p): move(to: p)
            case .line(let p): addLine(to: p)
            case .curve(let to, let c1, let c2): addCurve(to: to, control1: c1, control2: c2)
            case .close: closeSubpath()
            }
        }
    }
}

extension View {
    /// How every profile picture is cropped: round, with a hairline, so a pale picture still has
    /// an edge on a pale page.
    /// `outlined`: a ring in the accent color instead (Settings).
    func pictureCircle(outlined: Bool = false) -> some View {
        clipShape(Circle()).overlay {
            if outlined {
                Circle().strokeBorder(Theme.accent, lineWidth: 2)
            } else {
                Circle().stroke(Theme.line, lineWidth: 1)
            }
        }
    }

    /// A portrait on a shelf instead: straight sides, in a thin gold frame.
    func pictureFrame() -> some View {
        clipShape(RoundedRectangle(cornerRadius: 3, style: .continuous))
            .padding(3)
            .background(AchievementStamp.goldFrame, in: RoundedRectangle(cornerRadius: 5, style: .continuous))
            .compositingGroup()
            .shadow(color: .black.opacity(0.4), radius: 3, y: 3)
    }
}

/// A ready-made profile picture drawn live, for picking one. It fills the square it's given and
/// is drawn to the corners; crop it with `pictureCircle`. Everywhere else it is the person's saved image
/// in an `AvatarImage`, like any photo. The website draws the same layers
/// (src/components/profile-picture.tsx).
struct ProfilePictureView: View {
    let picture: ProfilePicture
    /// True when something beside it already names it.
    var decorative = false

    /// Read once: the picker draws twelve of these at a time, again for every color.
    private static let paths: [String: [Path]] = ProfilePictureArt.layers.mapValues { $0.map { Path(drawing: $0.d) } }

    var body: some View {
        Canvas { context, size in
            let scale = min(size.width, size.height) / CGFloat(ProfilePictureArt.box)
            let fit = CGAffineTransform(scaleX: scale, y: scale)
            func color(_ paint: String) -> Color { Color(UIColor(hex: picture.hex(paint))) }
            context.fill(Path(CGRect(origin: .zero, size: size)), with: .color(color("back")))
            for (layer, drawn) in zip(picture.layers, Self.paths[picture.drawing.rawValue] ?? []) {
                let path = drawn.applying(fit)
                let opacity = layer.opacity ?? 1
                if let fill = layer.fill { context.fill(path, with: .color(color(fill).opacity(opacity))) }
                if let stroke = layer.stroke {
                    context.stroke(path, with: .color(color(stroke).opacity(opacity)),
                                   style: StrokeStyle(lineWidth: CGFloat(layer.width ?? 1) * scale, lineCap: .round, lineJoin: .round))
                }
            }
        }
        .aspectRatio(1, contentMode: .fit)
        .accessibilityElement()
        .accessibilityLabel(picture.label)
        .accessibilityAddTraits(.isImage)
        .accessibilityHidden(decorative)
    }
}

/// A bookplate as a profile picture: whole inside the circle, on its own paper. Crop it with `pictureCircle`.
struct BookplatePictureView: View {
    let plate: Bookplate
    /// The layout for a thumbnail (the drawing alone when it has one), at any size: the saved
    /// image is mostly seen small.
    var small = false

    var body: some View {
        GeometryReader { geo in
            let side = min(geo.size.width, geo.size.height) * ProfilePicture.bookplateScale(plate.frame)
            BookplateView(plate: plate, small: small)
                .frame(width: side, height: side)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .aspectRatio(1, contentMode: .fit)
        .background(Color(UIColor(hex: Bookplate.paperHex)))
    }
}

/// An image to keep in avatars/<your id>/ as your picture (`AuroraAPI.setAvatar`).
struct PictureFile {
    let name: String
    let data: Data
    let contentType: String

    private static var now: Int { Int(Date().timeIntervalSince1970 * 1000) }

    static func photo(jpeg: Data) -> PictureFile {
        PictureFile(name: "\(now).jpg", data: jpeg, contentType: "image/jpeg")
    }

    /// The same images the website makes (src/lib/profile-picture.tsx).
    @MainActor static func ready(_ picture: ProfilePicture) -> PictureFile? {
        png(of: ProfilePictureView(picture: picture)).map { PictureFile(name: picture.fileName(now: now), data: $0, contentType: "image/png") }
    }

    @MainActor static func bookplate(_ plate: Bookplate) -> PictureFile? {
        png(of: BookplatePictureView(plate: plate, small: true)).map { PictureFile(name: ProfilePicture.bookplateFileName(now: now), data: $0, contentType: "image/png") }
    }

    @MainActor private static func png(of view: some View) -> Data? {
        let side = CGFloat(ProfilePicture.fileSize)
        return drawing {
            let renderer = ImageRenderer(content: view.frame(width: side, height: side))
            renderer.scale = 1
            renderer.isOpaque = true
            guard let drawn = renderer.uiImage else { return nil }
            // Drawn again in plain 8-bit color: a wide-color PNG is several times the size.
            let format = UIGraphicsImageRendererFormat()
            format.scale = 1
            format.opaque = true
            format.preferredRange = .standard
            return UIGraphicsImageRenderer(size: CGSize(width: side, height: side), format: format).image { _ in
                drawn.draw(in: CGRect(x: 0, y: 0, width: side, height: side))
            }
        }?.pngData()
    }

    /// iOS now and then hands back an empty (all black) image for a view that is fine, so a picture
    /// about to be saved is looked at first and drawn once more. Nil when that comes out empty too.
    @MainActor static func drawing(_ draw: () -> UIImage?) -> UIImage? {
        for _ in 0 ..< 2 {
            if let image = draw(), let pixels = image.cgImage, !pixels.isOneColor { return image }
        }
        return nil
    }
}

extension CGImage {
    /// Nothing is drawn on it: the same color everywhere. Looks at a small copy.
    var isOneColor: Bool {
        let side = 32
        var bytes = [UInt8](repeating: 0, count: side * side * 4)
        let copied = bytes.withUnsafeMutableBytes { buffer -> Bool in
            guard let context = CGContext(data: buffer.baseAddress, width: side, height: side, bitsPerComponent: 8, bytesPerRow: side * 4,
                                          space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
            else { return false }
            context.interpolationQuality = .medium
            context.draw(self, in: CGRect(x: 0, y: 0, width: side, height: side))
            return true
        }
        guard copied else { return false }
        return bytes.indices.allSatisfy { abs(Int(bytes[$0]) - Int(bytes[$0 % 4])) <= 4 }
    }
}
