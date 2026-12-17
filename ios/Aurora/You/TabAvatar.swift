import Observation
import SwiftUI
import UIKit

/// Your profile photo, small and round, in place of the person icon on the You tab: the tab
/// bar, the Duo's side-column rail and the iPad sidebar (the website shows it beside "You"
/// in its nav, src/app/(app)/nav-links.tsx). No photo, or not loaded yet: the icon stays.
///
/// The photo is kept on the device, so the tab shows it at launch and offline too. Photo
/// URLs change with every upload (AccountAPI.setAvatar names the file by time), so the URL
/// alone says whether the copy on disk is current.
@MainActor
@Observable
final class TabAvatar {
    static let shared = TabAvatar()

    /// The photo, square and small; nil shows the icon.
    private(set) var photo: UIImage?

    /// The tab bar draws an image at its own size, so the photo is drawn at the icon's.
    static let diameter: CGFloat = 26

    @ObservationIgnored private var url: String?
    @ObservationIgnored private var loading: String?
    @ObservationIgnored private var drawn: [String: UIImage] = [:]

    private static let urlKey = "tabAvatar.url"
    nonisolated private static let file = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
        .appendingPathComponent("tab-avatar.jpg")

    private init() {
        // Last launch's photo, straight away.
        if let saved = UserDefaults.standard.string(forKey: Self.urlKey),
           let data = try? Data(contentsOf: Self.file), let image = UIImage(data: data) {
            url = saved
            photo = image
        }
    }

    /// Shows the photo at `url` (your profile's), or the icon when it's nil. Downloads only
    /// when the photo changed; a failed download keeps whatever the tab showed.
    func show(_ url: String?) async {
        guard url != self.url else { return }
        guard let url, let parsed = URL(string: url) else {
            forget()
            return
        }
        guard loading != url else { return }
        loading = url
        defer { if loading == url { loading = nil } }
        guard let data = try? await URLSession.shared.data(from: parsed).0,
              let image = UIImage(data: data).map(Self.shrunk),
              loading == url
        else { return }
        self.url = url
        photo = image
        drawn = [:]
        UserDefaults.standard.set(url, forKey: Self.urlKey)
        let jpeg = image.jpegData(compressionQuality: 0.9)
        Task.detached(priority: .utility) { try? jpeg?.write(to: Self.file, options: .atomic) }
    }

    /// Back to the icon, and nothing kept (photo removed, or signed out).
    func forget() {
        url = nil
        loading = nil
        photo = nil
        drawn = [:]
        UserDefaults.standard.removeObject(forKey: Self.urlKey)
        try? FileManager.default.removeItem(at: Self.file)
    }

    /// The photo as the tab bar's icon: round, in its own colors (not tinted like a symbol),
    /// with a ring in the accent color when You is the open tab and a faint one otherwise,
    /// so it reads as selected the way the other tabs' filled icons do.
    func tabImage(selected: Bool, ring: UIColor, scheme: ColorScheme) -> UIImage? {
        guard let photo else { return nil }
        let traits = UITraitCollection(userInterfaceStyle: scheme == .dark ? .dark : .light)
        let resolved = ring.resolvedColor(with: traits)
        let key = "\(selected)-\(scheme)-\(resolved.description)"
        if let image = drawn[key] { return image }
        let image = Self.round(photo, ring: selected ? resolved : UIColor.label.resolvedColor(with: traits).withAlphaComponent(0.25),
                               ringWidth: selected ? 2 : 1)
        drawn[key] = image
        return image
    }

    /// Square-crops to a size that stays sharp at the tab's 26 pt on a 3x screen.
    private static func shrunk(_ image: UIImage) -> UIImage {
        let side = min(image.size.width, image.size.height)
        let target: CGFloat = 96
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        return UIGraphicsImageRenderer(size: CGSize(width: target, height: target), format: format).image { _ in
            let scale = target / max(side, 1)
            let w = image.size.width * scale, h = image.size.height * scale
            image.draw(in: CGRect(x: (target - w) / 2, y: (target - h) / 2, width: w, height: h))
        }
    }

    private static func round(_ photo: UIImage, ring: UIColor, ringWidth: CGFloat) -> UIImage {
        let size = CGSize(width: diameter, height: diameter)
        let image = UIGraphicsImageRenderer(size: size).image { _ in
            let bounds = CGRect(origin: .zero, size: size)
            UIBezierPath(ovalIn: bounds).addClip()
            photo.draw(in: bounds)
            ring.setStroke()
            let ringPath = UIBezierPath(ovalIn: bounds.insetBy(dx: ringWidth / 2, dy: ringWidth / 2))
            ringPath.lineWidth = ringWidth
            ringPath.stroke()
        }
        return image.withRenderingMode(.alwaysOriginal)
    }
}

extension TabAvatar {
    /// The You tab's icon: your photo when there is one, the person icon otherwise. A plain
    /// Image, because tab items only take an image and a label (read it in the tab view's
    /// body, so a new photo redraws the bar).
    func icon(selected: Bool, scheme: ColorScheme) -> Image {
        if let image = tabImage(selected: selected, ring: UIColor(Theme.accent), scheme: scheme) {
            Image(uiImage: image)
        } else {
            Image(systemName: "person.crop.circle")
        }
    }
}
