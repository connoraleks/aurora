import Foundation

/// Your picture: who you are everywhere a photo shows. It is a photo you uploaded, one of the
/// ready-made drawings in a color you pick, or your bookplate, and you choose it in one place
/// (Settings, "Change picture"). However it was chosen, it is saved as your own image file in
/// avatars/<your id>/, so every screen, and every older version of the app, shows it the same
/// way it shows a photo. The file's name says which kind it is, so the picker opens on it.
/// Mirrors src/domain/profile-picture.ts line for line (the website's test checks it).
struct ProfilePicture: Equatable, Hashable {
    enum Drawing: String, CaseIterable, Identifiable {
        case worm, cat, owl, fox, dragon, ghost, tea, lamp, moon, phones, mushroom, stack
        var id: String { rawValue }
        var label: String {
            switch self {
            case .worm: "Bookworm"
            case .cat: "Cat"
            case .owl: "Owl"
            case .fox: "Fox"
            case .dragon: "Dragon"
            case .ghost: "Ghost"
            case .tea: "Teacup"
            case .lamp: "Reading lamp"
            case .moon: "Sleepy moon"
            case .phones: "Audiobook"
            case .mushroom: "Mushroom house"
            case .stack: "Book stack"
            }
        }
        /// The color it is shown in where all twelve stand together and none is picked yet (Make it yours).
        var shownIn: Tint {
            switch self {
            case .worm: .plum
            case .cat: .teal
            case .owl: .rose
            case .fox: .ink
            case .dragon: .amber
            case .ghost: .blue
            case .tea: .brick
            case .lamp: .moss
            case .moon: .ink
            case .phones: .rose
            case .mushroom: .teal
            case .stack: .plum
            }
        }
    }

    /// The background, and what the parts of a drawing that go with it are painted in. A
    /// picture is printed: it looks the same on every theme.
    enum Tint: String, CaseIterable, Identifiable {
        case brick, amber, moss, teal, blue, plum, rose, ink
        var id: String { rawValue }
        var label: String {
            switch self {
            case .brick: "Brick"
            case .amber: "Amber"
            case .moss: "Moss"
            case .teal: "Teal"
            case .blue: "Blue"
            case .plum: "Plum"
            case .rose: "Rose"
            case .ink: "Ink"
            }
        }
        /// By the paint names `ProfilePictureArt` uses.
        var paints: [String: String] {
            switch self {
            case .brick: ["back": "#b04a3b", "shade": "#8a3328", "tint": "#d27f6d", "accent": "#efb94f", "book": "#2f6b70", "fur": "#f0a052", "eye": "#efb94f", "metal": "#c99a3c"]
            case .amber: ["back": "#c98522", "shade": "#a16413", "tint": "#e8b65c", "accent": "#a83e2f", "book": "#2f5f78", "fur": "#a9492b", "eye": "#efb94f", "metal": "#7a3a1c"]
            case .moss: ["back": "#5f7d43", "shade": "#46602f", "tint": "#93ae72", "accent": "#efb94f", "book": "#b04a3b", "fur": "#e08a43", "eye": "#efb94f", "metal": "#c99a3c"]
            case .teal: ["back": "#2c7a77", "shade": "#1c5a59", "tint": "#66aba4", "accent": "#efb94f", "book": "#c4553f", "fur": "#e58c45", "eye": "#efb94f", "metal": "#c99a3c"]
            case .blue: ["back": "#3f66a3", "shade": "#2b4b7e", "tint": "#7f9fd0", "accent": "#efb94f", "book": "#c4553f", "fur": "#e58c45", "eye": "#efb94f", "metal": "#c99a3c"]
            case .plum: ["back": "#71487f", "shade": "#53305f", "tint": "#a57fb2", "accent": "#efb94f", "book": "#cf6a55", "fur": "#e8914a", "eye": "#efb94f", "metal": "#c99a3c"]
            case .rose: ["back": "#c4697b", "shade": "#9d4a5c", "tint": "#e7a3ae", "accent": "#f2c869", "book": "#7b2f4b", "fur": "#8f3b34", "eye": "#efb94f", "metal": "#c99a3c"]
            case .ink: ["back": "#363a52", "shade": "#23263a", "tint": "#666c8d", "accent": "#efb94f", "book": "#c4553f", "fur": "#e58c45", "eye": "#efb94f", "metal": "#c99a3c"]
            }
        }
        var backHex: String { paints["back"] ?? "" }
    }

    var drawing: Drawing
    var tint: Tint

    /// "Cat on brick": what VoiceOver says for a ready-made picture.
    var label: String { "\(drawing.label) on \(tint.label.lowercased())" }

    var layers: [ProfilePictureArt.Layer] { ProfilePictureArt.layers[drawing.rawValue] ?? [] }

    /// A layer's paint as a color: one of the picked color's own, or the fixed color it names.
    func hex(_ paint: String) -> String { tint.paints[paint] ?? paint }

    // MARK: The saved file

    /// Pixels across a saved picture, the same as an uploaded photo.
    static let fileSize = 512

    /// The names files get in avatars/<your id>/. A new name each time, so no old copy is shown
    /// from a cache.
    func fileName(now: Int) -> String { "ready-\(drawing.rawValue)-\(tint.rawValue)-\(now).png" }
    static func bookplateFileName(now: Int) -> String { "bookplate-\(now).png" }

    enum Kind: Equatable {
        case none, photo, bookplate
        case ready(ProfilePicture)
    }

    /// Which kind of picture an avatar_url is. A drawing only a newer app knows counts as a photo.
    static func kind(of url: String?) -> Kind {
        guard let url, !url.isEmpty else { return .none }
        let path = url.prefix { $0 != "?" && $0 != "#" }
        guard let file = path.split(separator: "/").last, file.hasSuffix(".png") else { return .photo }
        let parts = file.dropLast(4).split(separator: "-", omittingEmptySubsequences: false).map(String.init)
        guard let time = parts.last, !time.isEmpty, time.allSatisfy({ ("0" ... "9").contains($0) }) else { return .photo }
        if parts.count == 2, parts[0] == "bookplate" { return .bookplate }
        if parts.count == 4, parts[0] == "ready", let drawing = Drawing(rawValue: parts[1]), let tint = Tint(rawValue: parts[2]) {
            return .ready(ProfilePicture(drawing: drawing, tint: tint))
        }
        return .photo
    }

    /// Where a page draws someone's bookplate itself, large: true when it takes the picture's
    /// place (they have no picture, or their picture is the bookplate), so it is never drawn
    /// beside a copy of itself.
    static func bookplateIsPicture(_ url: String?) -> Bool {
        let kind = Self.kind(of: url)
        return kind == .none || kind == .bookplate
    }

    /// How large a bookplate is drawn inside a round picture: a plate's square corners need room.
    static func bookplateScale(_ frame: Bookplate.Frame) -> Double {
        switch frame {
        case .round: 1
        case .seal: 1
        case .plate: 0.8
        }
    }

    /// The drawing and color a new member starts with, until they pick their own. It follows
    /// from their id, so it is the same on the website and doesn't change on reload.
    static func starter(userId: String) -> ProfilePicture {
        var hash: UInt32 = 0x811c9dc5
        for byte in userId.lowercased().utf8 { hash = (hash ^ UInt32(byte)) &* 0x01000193 }
        let h = Int(hash)
        return ProfilePicture(
            drawing: Drawing.allCases[h % Drawing.allCases.count],
            tint: Tint.allCases[h / Drawing.allCases.count % Tint.allCases.count]
        )
    }
}
