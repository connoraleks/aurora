import Foundation

/// The colors of a wooden or painted bookshelf widget: the wall behind the books, the board they
/// stand on and the heading's ink. In Shared so the tests can check the heading reads on the wall.
struct ShelfRoom: Equatable {
    let wallTop: String
    let wallBottom: String
    /// The board seen slightly from above: its lit top edge, its front from top to bottom, and its
    /// dark underside (as ShelfLook.Material in the app).
    let boardLight: String
    let boardTop: String
    let boardBottom: String
    let boardEdge: String
    let ink: String
    /// The count beside the heading.
    let inkMuted: String
    var isLight = false

    /// Oak boards in the Library's colors, on a cream wall.
    static let oak = ShelfRoom(wallTop: "#f1e7d6", wallBottom: "#e3d3b9", boardLight: "#d9b077", boardTop: "#c79a5b", boardBottom: "#a97c43",
                               boardEdge: "#8a6232", ink: "#2a1f17", inkMuted: "#5f4d3c", isLight: true)
    /// The Library's white shelf, on a pale grey wall.
    static let white = ShelfRoom(wallTop: "#e9e8e4", wallBottom: "#d8d6d0", boardLight: "#ffffff", boardTop: "#fbfaf6", boardBottom: "#e6e2d8",
                                 boardEdge: "#aaa496", ink: "#22201d", inkMuted: "#55514a", isLight: true)
    static let sage = ShelfRoom(wallTop: "#4a5e4e", wallBottom: "#36473a", boardLight: "#92a892", boardTop: "#7b927c", boardBottom: "#5f7561",
                                boardEdge: "#28362b", ink: "#f4efe4", inkMuted: "#d3d8c9")
    static let blue = ShelfRoom(wallTop: "#25355a", wallBottom: "#17223d", boardLight: "#6d83b3", boardTop: "#536a9b", boardBottom: "#3c4f7b",
                                boardEdge: "#0e1628", ink: "#f4efe4", inkMuted: "#bfc8dc")

    static let all = [oak, white, sage, blue]
}
