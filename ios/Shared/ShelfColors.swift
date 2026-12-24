import Foundation

/// A plain wall behind the bookshelf widget's books, and the ink of the heading on it. The Cover
/// widget's panel is painted the same way on My theme. In Shared so the tests can check the
/// heading reads on every wall.
struct ShelfWall: Equatable {
    let top: String
    let bottom: String
    let ink: String
    /// The count beside the heading.
    let inkMuted: String
    var isLight = false

    static let black = ShelfWall(top: "#1b1a19", bottom: "#0c0b0b", ink: "#f4efe4", inkMuted: "#b5afa4")
    static let cream = ShelfWall(top: "#f1e7d6", bottom: "#e3d3b9", ink: "#2a1f17", inkMuted: "#5f4d3c", isLight: true)
    static let gray = ShelfWall(top: "#e9e8e4", bottom: "#d8d6d0", ink: "#22201d", inkMuted: "#55514a", isLight: true)
    static let blush = ShelfWall(top: "#f3dfdb", bottom: "#e4c6c0", ink: "#301d1c", inkMuted: "#654643", isLight: true)
    static let sage = ShelfWall(top: "#4a5e4e", bottom: "#36473a", ink: "#fdf8ee", inkMuted: "#fdf8ee")
    static let blue = ShelfWall(top: "#25355a", bottom: "#17223d", ink: "#f4efe4", inkMuted: "#bfc8dc")
    static let burgundy = ShelfWall(top: "#5a2430", bottom: "#3b151f", ink: "#f4efe4", inkMuted: "#dcc3c2")
    static let plum = ShelfWall(top: "#43305a", bottom: "#2a1d3b", ink: "#f4efe4", inkMuted: "#cfc3dc")
    static let mustard = ShelfWall(top: "#dbad44", bottom: "#c89b35", ink: "#15110f", inkMuted: "#15110f", isLight: true)
    static let terracotta = ShelfWall(top: "#944c34", bottom: "#863f29", ink: "#fdf8ee", inkMuted: "#fdf8ee")

    static let all = [black, cream, gray, blush, mustard, terracotta, sage, blue, burgundy, plum]

    /// The soft light iOS lays over a widget's own background on the Home Screen: this much white at
    /// the tile's top edge, fading evenly to this much at its foot. Measured on an iPhone Duo with
    /// iOS 27 (2026-12-24). What's drawn in front of the background, such as text, isn't lit.
    static let sheen = (top: 0.125, bottom: 0.045)

    /// The wall as it's painted and as it looks under the sheen, for checking what reads on it.
    var seen: [SpineColour.RGB] {
        let white = SpineColour.RGB(1, 1, 1)
        return [(top, Self.sheen.top), (bottom, Self.sheen.bottom)].flatMap { hex, light in
            SpineColour.RGB(hex: hex).map { [$0, $0.mixed(with: white, light)] } ?? []
        }
    }

    /// The top color for a wall that starts partway down its tile (0 its top, 1 its foot), where the
    /// sheen is weaker: a little lighter, so it looks the same as a wall that fills one.
    func top(startingAt place: Double) -> String {
        let there = Self.sheen.top + (Self.sheen.bottom - Self.sheen.top) * min(1, max(0, place))
        return SpineColour.RGB(hex: top)?.mixed(with: SpineColour.RGB(1, 1, 1), 1 - (1 - Self.sheen.top) / (1 - there)).hex ?? top
    }

    /// The capsule behind the count on a glass shelf: this much black or white over the wall. Lighter
    /// than a dark wall and darker than a light one, or the other way around on a mid tone, where
    /// that would leave the ink too faint.
    var pill: (isBlack: Bool, opacity: Double) {
        let usual = isLight ? (isBlack: true, opacity: 0.06) : (isBlack: false, opacity: 0.14)
        guard let ink = SpineColour.RGB(hex: self.ink) else { return usual }
        let shade = usual.isBlack ? SpineColour.RGB(0, 0, 0) : SpineColour.RGB(1, 1, 1)
        let reads = seen.allSatisfy { ink.contrast(with: $0.mixed(with: shade, usual.opacity)) >= 4.55 }
        return reads ? usual : (isBlack: !usual.isBlack, opacity: 0.16)
    }

    /// How much of the ink smaller lines need: as soft as the widgets' muted text where that reads
    /// on the wall, up to all of it.
    var mutedOpacity: Double {
        guard let ink = SpineColour.RGB(hex: self.ink) else { return 1 }
        let walls = seen
        return stride(from: 0.66, to: 1, by: 0.02).first { share in
            walls.allSatisfy { $0.mixed(with: ink, share).contrast(with: $0) >= 4.55 }
        } ?? 1
    }

    /// A wall painted `hex`, any color at all: near-black or cream ink, whichever reads better, and
    /// the wall a little darker or lighter where neither reads at 4.5:1, sheen and all. Nil when it isn't a color.
    /// `alwaysCream` keeps the ink cream, on a light color deepened until it reads.
    static func painted(_ hex: String?, alwaysCream: Bool = false) -> ShelfWall? {
        guard var color = SpineColour.RGB(hex: hex), let dark = SpineColour.RGB(hex: "#15110f"), let cream = SpineColour.RGB(hex: "#fdf8ee") else { return nil }
        let white = SpineColour.RGB(1, 1, 1), black = SpineColour.RGB(0, 0, 0)
        let isLight = !alwaysCream && dark.contrast(with: color) >= cream.contrast(with: color)
        let ink = isLight ? dark : cream
        var wall = ShelfWall(top: "", bottom: "", ink: ink.hex, inkMuted: ink.hex, isLight: isLight)
        for _ in 0 ..< 40 {
            let top = color.mixed(with: white, 0.05), bottom = color.mixed(with: black, 0.08)
            wall = ShelfWall(top: top.hex, bottom: bottom.hex, ink: ink.hex, inkMuted: ink.hex, isLight: isLight)
            // A little over 4.5, as the hex rounds the color.
            if wall.seen.allSatisfy({ ink.contrast(with: $0) >= 4.55 }) { break }
            color = color.mixed(with: isLight ? white : black, 0.03)
        }
        return wall
    }
}

/// A light wood or painted board, seen slightly from above: its lit top edge, its front from top to
/// bottom, and its dark underside (as ShelfLook.Material in the app).
struct ShelfBoardColors: Equatable {
    let light: String
    let top: String
    let bottom: String
    let edge: String

    /// Oak and white are the Library's shelves of the same name.
    static let oak = ShelfBoardColors(light: "#d9b077", top: "#c79a5b", bottom: "#a97c43", edge: "#8a6232")
    static let white = ShelfBoardColors(light: "#ffffff", top: "#fbfaf6", bottom: "#e6e2d8", edge: "#aaa496")
    static let black = ShelfBoardColors(light: "#5b5753", top: "#3d3a37", bottom: "#292725", edge: "#0a0909")
    static let sage = ShelfBoardColors(light: "#92a892", top: "#7b927c", bottom: "#5f7561", edge: "#28362b")
    static let blue = ShelfBoardColors(light: "#6d83b3", top: "#536a9b", bottom: "#3c4f7b", edge: "#0e1628")
    static let blush = ShelfBoardColors(light: "#e4c0ba", top: "#dbaaa2", bottom: "#b28780", edge: "#6c524e")
    static let mustard = ShelfBoardColors(light: "#e4c375", top: "#dbae46", bottom: "#b28b30", edge: "#6c541d")
    static let terracotta = ShelfBoardColors(light: "#c88975", top: "#b56146", bottom: "#904730", edge: "#582c1d")
    static let burgundy = ShelfBoardColors(light: "#a46f7b", top: "#853d4e", bottom: "#662837", edge: "#3e1822")
    static let plum = ShelfBoardColors(light: "#9682ad", top: "#725791", bottom: "#563e71", edge: "#342645")

    /// A board painted `hex`; nil when that isn't a color.
    static func painted(_ hex: String?) -> ShelfBoardColors? {
        guard let color = SpineColour.RGB(hex: hex) else { return nil }
        let white = SpineColour.RGB(1, 1, 1), black = SpineColour.RGB(0, 0, 0)
        return ShelfBoardColors(light: color.mixed(with: white, 0.3).hex, top: color.mixed(with: white, 0.06).hex,
                                bottom: color.mixed(with: black, 0.18).hex, edge: color.mixed(with: black, 0.5).hex)
    }
}
