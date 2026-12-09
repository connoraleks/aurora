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

    var body: some View {
        ZStack {
            if let image {
                Image(uiImage: image).resizable().scaledToFill()
            } else if let url {
                AsyncImage(url: url) { phase in
                    if case .success(let img) = phase {
                        img.resizable().scaledToFill()
                    } else {
                        placeholder
                    }
                }
            } else {
                placeholder
            }
        }
        .frame(width: width, height: width.map { $0 * 1.5 })
        .aspectRatio(2.0 / 3.0, contentMode: .fit)
        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).stroke(Theme.line))
        .shadow(color: .black.opacity(0.35), radius: 16, y: 10)
        .accessibilityLabel(author.map { "\(title) by \($0)" } ?? title)
    }

    private var placeholder: some View {
        // A stable hue per title (hashValue changes between launches).
        let hue = Double(title.unicodeScalars.reduce(0) { ($0 &* 31 &+ Int($1.value)) & 0xFFFF } % 360) / 360
        return ZStack(alignment: .bottomLeading) {
            LinearGradient(
                colors: [Color(hue: hue, saturation: 0.35, brightness: 0.45), Color(hue: hue, saturation: 0.45, brightness: 0.14)],
                startPoint: .top,
                endPoint: .bottom
            )
            VStack(alignment: .leading, spacing: 4) {
                Text(title)
                    .font(Theme.display(15))
                    .foregroundStyle(.white)
                    .lineLimit(3)
                if let author {
                    Text(author.uppercased())
                        .font(.system(size: 8, weight: .semibold))
                        .tracking(1.2)
                        .foregroundStyle(.white.opacity(0.7))
                        .lineLimit(1)
                }
            }
            .padding(10)
        }
    }
}

/// Loads a remote cover into a UIImage, for the blurred backdrop.
@MainActor
enum CoverLoader {
    private static var cache: [URL: UIImage] = [:]

    static func image(for url: URL) async -> UIImage? {
        if let cached = cache[url] { return cached }
        guard let (data, _) = try? await URLSession.shared.data(from: url), let image = UIImage(data: data) else {
            return nil
        }
        cache[url] = image
        return image
    }
}
