import Foundation

/// The keepsake drawings, each in a 48 by 72 box (the shape of a book cover) and standing on
/// its bottom edge. A drawing is a list of layers, painted in order: a path that is filled, or
/// stroked with round caps and joins. Every path uses only M, L, C and Z with absolute
/// coordinates. A copy of src/domain/keepsake-art.ts: a test on each side checks the two stay
/// the same.
///
/// The drawings are our own. Their colors are the same on Night and Paper: a keepsake is an
/// object, like a bookplate.
enum KeepsakeArt {
    struct Layer: Equatable {
        let d: String
        /// Fill color; a layer has either a fill or a stroke.
        var fill: String?
        var stroke: String?
        /// Stroke width, in the 48 by 72 box.
        var width: Double?
        /// Fill opacity, 1 when left out.
        var opacity: Double?
    }

    static let boxWidth: Double = 48
    static let boxHeight: Double = 72

    static let layers: [String: [Layer]] = [
        // The bookends' wood stands on the side of the reader's books and holds them up; their own
        // little books are behind it, on the outside.
        "bookend_left": [
            Layer(d: "M47 72L47 34C47 32.9 46.1 32 45 32L44 32C42.9 32 42 32.9 42 34L42 68L13 68L13 72Z", fill: "#c9a24a"),
            Layer(d: "M42 68L13 68L13 69.2L42 69.2Z", fill: "#a07c2c"),
            Layer(d: "M40 40L33 40C32.45 40 32 40.45 32 41L32 67C32 67.55 32.45 68 33 68L40 68C40.55 68 41 67.55 41 67L41 41C41 40.45 40.55 40 40 40Z", fill: "#a8443a"),
            Layer(d: "M41 45L32 45L32 47.5L41 47.5Z", fill: "#f8d870"),
            Layer(d: "M30.4 34L22.4 34C21.85 34 21.4 34.45 21.4 35L21.4 67C21.4 67.55 21.85 68 22.4 68L30.4 68C30.95 68 31.4 67.55 31.4 67L31.4 35C31.4 34.45 30.95 34 30.4 34Z", fill: "#4a6fa5"),
            Layer(d: "M31.4 40L21.4 40L21.4 42.5L31.4 42.5Z", fill: "#f3e9d2"),
            Layer(d: "M31.4 59L21.4 59L21.4 61.5L31.4 61.5Z", fill: "#f3e9d2"),
        ],
        "bookends": [
            Layer(d: "M1 72L1 34C1 32.9 1.9 32 3 32L4 32C5.1 32 6 32.9 6 34L6 68L35 68L35 72Z", fill: "#c9a24a"),
            Layer(d: "M35 68L6 68L6 69.2L35 69.2Z", fill: "#a07c2c"),
            Layer(d: "M16 36L8 36C7.45 36 7 36.45 7 37L7 67C7 67.55 7.45 68 8 68L16 68C16.55 68 17 67.55 17 67L17 37C17 36.45 16.55 36 16 36Z", fill: "#3a7347"),
            Layer(d: "M17 42L7 42L7 44.5L17 44.5Z", fill: "#f3e9d2"),
            Layer(d: "M25 43L18.6 43C18.05 43 17.6 43.45 17.6 44L17.6 67C17.6 67.55 18.05 68 18.6 68L25 68C25.55 68 26 67.55 26 67L26 44C26 43.45 25.55 43 25 43Z", fill: "#7a4f2a"),
            Layer(d: "M26 48L17.6 48L17.6 50.5L26 50.5Z", fill: "#f8d870"),
            Layer(d: "M26 60L17.6 60L17.6 62.5L26 62.5Z", fill: "#f8d870"),
        ],
        "plant": [
            Layer(d: "M23 49C14 46 8 38 8 28C17 30 22 39 23 49Z", fill: "#3a7347"),
            Layer(d: "M25 49C34 46 40 38 40 28C31 30 26 39 25 49Z", fill: "#3a7347"),
            Layer(d: "M24 49C17 40 17 27 24 16C31 27 31 40 24 49Z", fill: "#4f8f5b"),
            Layer(d: "M14 52L34 52L31.5 72L16.5 72Z", fill: "#b8603f"),
            Layer(d: "M14 47L34 47C35.1 47 36 47.9 36 49L36 51.5C36 52.6 35.1 53.5 34 53.5L14 53.5C12.9 53.5 12 52.6 12 51.5L12 49C12 47.9 12.9 47 14 47Z", fill: "#9a4a2e"),
        ],
        "candle": [
            Layer(d: "M24 19C28.5 24.5 30 29 24 34.5C18 29 19.5 24.5 24 19Z", fill: "#f08a2c"),
            Layer(d: "M24 26C26.3 28.6 26.8 31.2 24 33.6C21.2 31.2 21.7 28.6 24 26Z", fill: "#f8d870"),
            Layer(d: "M23.3 33L24.7 33L24.7 39L23.3 39Z", fill: "#2b2b33"),
            Layer(d: "M20.5 38L27.5 38C28.6 38 29.5 38.9 29.5 40L29.5 63C29.5 64.1 28.6 65 27.5 65L20.5 65C19.4 65 18.5 64.1 18.5 63L18.5 40C18.5 38.9 19.4 38 20.5 38Z", fill: "#e2b65a"),
            Layer(d: "M18.5 40C18.5 38.9 19.4 38 20.5 38L27.5 38C28.6 38 29.5 38.9 29.5 40L29.5 44C28 44 28 48 26.2 48C24.6 48 25 44.5 23.4 44.5C21.8 44.5 22 46.5 20.6 46.5C19.2 46.5 19.4 44 18.5 44Z", fill: "#c99a3c"),
            Layer(d: "M17.5 63.5L30.5 63.5C31.33 63.5 32 64.17 32 65L32 67C32 67.83 31.33 68.5 30.5 68.5L17.5 68.5C16.67 68.5 16 67.83 16 67L16 65C16 64.17 16.67 63.5 17.5 63.5Z", fill: "#c9a24a"),
            Layer(d: "M10 68L38 68C38 70.2 36.2 72 34 72L14 72C11.8 72 10 70.2 10 68Z", fill: "#a07c2c"),
        ],
        "mug": [
            Layer(d: "M19 45C17 42 21 40 19 37", stroke: "#8b8fa0", width: 1.8),
            Layer(d: "M27 45C25 42 29 40 27 37", stroke: "#8b8fa0", width: 1.8),
            Layer(d: "M33 54L38 54C42 54 44.5 57 44.5 61C44.5 65 42 68 38 68L33 68L33 64.3L37.6 64.3C39.6 64.3 40.8 63 40.8 61C40.8 59 39.6 57.7 37.6 57.7L33 57.7Z", fill: "#375a8c"),
            Layer(d: "M11 50L35 50L35 68C35 70.2 33.2 72 31 72L15 72C12.8 72 11 70.2 11 68Z", fill: "#4a6fa5"),
            Layer(d: "M11 56L35 56L35 59L11 59Z", fill: "#f3e9d2"),
        ],
        "hourglass": [
            Layer(d: "M16 34L32 34C32 44 26 47 26 51C26 55 32 58 32 68L16 68C16 58 22 55 22 51C22 47 16 44 16 34Z", fill: "#a9cbdc", opacity: 0.6),
            Layer(d: "M18.6 40L29.4 40C28.4 44 25.6 46.4 24 48.6C22.4 46.4 19.6 44 18.6 40Z", fill: "#e3c58f"),
            Layer(d: "M23.4 48L24.6 48L24.6 61L23.4 61Z", fill: "#e3c58f"),
            Layer(d: "M17.4 68C18 63 21 60.4 24 60.4C27 60.4 30 63 30.6 68Z", fill: "#e3c58f"),
            Layer(d: "M14 30L34 30C34.83 30 35.5 30.67 35.5 31.5L35.5 33C35.5 33.83 34.83 34.5 34 34.5L14 34.5C13.17 34.5 12.5 33.83 12.5 33L12.5 31.5C12.5 30.67 13.17 30 14 30Z", fill: "#7a4f2a"),
            Layer(d: "M14 67.5L34 67.5C34.83 67.5 35.5 68.17 35.5 69L35.5 70.5C35.5 71.33 34.83 72 34 72L14 72C13.17 72 12.5 71.33 12.5 70.5L12.5 69C12.5 68.17 13.17 67.5 14 67.5Z", fill: "#7a4f2a"),
        ],
        "globe": [
            Layer(d: "M33.5 36C41.5 42.5 41.5 55.5 32.5 61.5", stroke: "#c9a24a", width: 2.2),
            Layer(d: "M36 48C36 55.18 30.18 61 23 61C15.82 61 10 55.18 10 48C10 40.82 15.82 35 23 35C30.18 35 36 40.82 36 48Z", fill: "#4a6fa5"),
            Layer(d: "M14.5 42C17 38 22 37.5 23.5 41C24.6 44 21 46 20 49.5C19 53 14.5 51.5 12.5 48C12 46 13 44 14.5 42Z", fill: "#4f8f5b"),
            Layer(d: "M27 45C30 43 33.5 45 34.8 48.5C34.5 52.5 32 55.5 29 54.5C27 52.5 29 50 27.5 48Z", fill: "#4f8f5b"),
            Layer(d: "M19 56.5C21 55.5 24 56 25 58C24 59.5 21 59.8 19.5 58.8Z", fill: "#4f8f5b"),
            Layer(d: "M21.5 60.5L24.5 60.5L24.5 68.5L21.5 68.5Z", fill: "#a07c2c"),
            Layer(d: "M14 68.5C14 67.4 14.9 66.5 16 66.5L30 66.5C31.1 66.5 32 67.4 32 68.5L32 72L14 72Z", fill: "#7a4f2a"),
        ],
        "inkwell": [
            Layer(d: "M38.5 16C45 25 41 39 30 45C27.5 38 30 25 38.5 16Z", fill: "#a8443a"),
            Layer(d: "M38 19L23 54", stroke: "#d8caa9", width: 1.6),
            Layer(d: "M17.5 50L26.5 50C27.33 50 28 50.67 28 51.5L28 55.5C28 56.33 27.33 57 26.5 57L17.5 57C16.67 57 16 56.33 16 55.5L16 51.5C16 50.67 16.67 50 17.5 50Z", fill: "#255459"),
            Layer(d: "M10 59C10 57.3 11.3 56 13 56L31 56C32.7 56 34 57.3 34 59L34 69C34 70.7 32.7 72 31 72L13 72C11.3 72 10 70.7 10 69Z", fill: "#2f6b70"),
            Layer(d: "M15 61L29 61C29.55 61 30 61.45 30 62L30 66.5C30 67.05 29.55 67.5 29 67.5L15 67.5C14.45 67.5 14 67.05 14 66.5L14 62C14 61.45 14.45 61 15 61Z", fill: "#f3e9d2"),
        ],
        "trophy": [
            Layer(d: "M14.5 38C7.5 38 7.5 48 16 49", stroke: "#a07c2c", width: 2.4),
            Layer(d: "M33.5 38C40.5 38 40.5 48 32 49", stroke: "#a07c2c", width: 2.4),
            Layer(d: "M13.5 33L34.5 33C34.5 46 30.5 54.5 24 54.5C17.5 54.5 13.5 46 13.5 33Z", fill: "#c9a24a"),
            Layer(d: "M24 37.5L25.6 41.1L29.4 41.4L26.5 43.9L27.4 47.7L24 45.7L20.6 47.7L21.5 43.9L18.6 41.4L22.4 41.1Z", fill: "#f8d870"),
            Layer(d: "M22 54L26 54L26 64L22 64Z", fill: "#a07c2c"),
            Layer(d: "M18.7 62.5L29.3 62.5C29.96 62.5 30.5 63.04 30.5 63.7L30.5 65.3C30.5 65.96 29.96 66.5 29.3 66.5L18.7 66.5C18.04 66.5 17.5 65.96 17.5 65.3L17.5 63.7C17.5 63.04 18.04 62.5 18.7 62.5Z", fill: "#c9a24a"),
            Layer(d: "M16 66.5L32 66.5C32.83 66.5 33.5 67.17 33.5 68L33.5 70.5C33.5 71.33 32.83 72 32 72L16 72C15.17 72 14.5 71.33 14.5 70.5L14.5 68C14.5 67.17 15.17 66.5 16 66.5Z", fill: "#7a4f2a"),
        ],
        "cat": [
            Layer(d: "M40 71C45.5 71 46 63.5 42 62", stroke: "#6c7082", width: 3.4),
            Layer(d: "M9 72C6.5 62 12.5 53.5 23 53.5C34.5 53.5 42.5 60.5 42.5 72Z", fill: "#8b8fa0"),
            Layer(d: "M9.6 54.5L10.8 46.2L16.4 51.4Z", fill: "#8b8fa0"),
            Layer(d: "M17.6 51.2L22.6 46L23.6 54Z", fill: "#8b8fa0"),
            Layer(d: "M24.2 58.6C24.2 62.91 20.71 66.4 16.4 66.4C12.09 66.4 8.6 62.91 8.6 58.6C8.6 54.29 12.09 50.8 16.4 50.8C20.71 50.8 24.2 54.29 24.2 58.6Z", fill: "#8b8fa0"),
            Layer(d: "M12.3 58.8C13.1 59.9 14.5 59.9 15.3 58.8", stroke: "#2b2b33", width: 1.2),
            Layer(d: "M17.7 58.8C18.5 59.9 19.9 59.9 20.7 58.8", stroke: "#2b2b33", width: 1.2),
            Layer(d: "M27 56.5C29 59 29 62 27.6 64.5", stroke: "#6c7082", width: 2),
            Layer(d: "M33 58.5C35 61 35 64 33.6 66.5", stroke: "#6c7082", width: 2),
        ],
        "tome": [
            Layer(d: "M8 59L41 59C42.1 59 43 59.9 43 61L43 70C43 71.1 42.1 72 41 72L8 72C6.9 72 6 71.1 6 70L6 61C6 59.9 6.9 59 8 59Z", fill: "#a8443a"),
            Layer(d: "M10 62L43 62L43 69L10 69Z", fill: "#f3e9d2"),
            Layer(d: "M8 59L9 59C10.1 59 11 59.9 11 61L11 70C11 71.1 10.1 72 9 72L8 72C6.9 72 6 71.1 6 70L6 61C6 59.9 6.9 59 8 59Z", fill: "#8a342c"),
            Layer(d: "M11 48L38 48C39.1 48 40 48.9 40 50L40 57C40 58.1 39.1 59 38 59L11 59C9.9 59 9 58.1 9 57L9 50C9 48.9 9.9 48 11 48Z", fill: "#3a7347"),
            Layer(d: "M13 50.8L40 50.8L40 56.2L13 56.2Z", fill: "#f3e9d2"),
            Layer(d: "M11 48L12 48C13.1 48 14 48.9 14 50L14 57C14 58.1 13.1 59 12 59L11 59C9.9 59 9 58.1 9 57L9 50C9 48.9 9.9 48 11 48Z", fill: "#2d5c39"),
            Layer(d: "M31 59L34 59L34 68L31 68Z", fill: "#f8d870"),
        ],
    ]
}
