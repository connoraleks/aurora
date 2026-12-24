import Foundation

/// A plain wall behind the bookshelf widget's books, and the ink of the heading on it. In Shared so
/// the tests can check the heading reads on every wall.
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
    static let sage = ShelfWall(top: "#4a5e4e", bottom: "#36473a", ink: "#f4efe4", inkMuted: "#d3d8c9")
    static let blue = ShelfWall(top: "#25355a", bottom: "#17223d", ink: "#f4efe4", inkMuted: "#bfc8dc")
    static let burgundy = ShelfWall(top: "#5a2430", bottom: "#3b151f", ink: "#f4efe4", inkMuted: "#dcc3c2")
    static let plum = ShelfWall(top: "#43305a", bottom: "#2a1d3b", ink: "#f4efe4", inkMuted: "#cfc3dc")

    static let all = [black, cream, gray, blush, sage, blue, burgundy, plum]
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
}
