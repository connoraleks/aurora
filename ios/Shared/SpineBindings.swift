import Foundation

/// The six ways a drawn spine is bound, so a shelf looks like books from different printers
/// instead of one template in many colors. `binding` picks one that suits the genre, the same for
/// every book of a series, and `frame` says where everything on it goes. Every size is a share of
/// the shelf's height. Mirrors src/domain/spine-bindings.ts, which spines.test.ts checks this file
/// against.
extension Spines {
    /// cloth: gilt double rules at the head and foot, a small diamond above the author. bands:
    /// leather with raised bands, the author across the foot. label: cloth with a paper title label
    /// pasted on. jacket: a dust jacket, the author in a block of color at the foot. block: a block
    /// of color at the head, the publisher's dot at the foot. stripe: a paperback with one stripe
    /// down its side, the author first.
    enum Binding: String, CaseIterable {
        case cloth, bands, label, jacket, block, stripe
    }

    /// What suits each genre; a book gets one of them by its title.
    static let genreBindings: [String: [Binding]] = [
        "fantasy": [.bands, .label, .cloth],
        "historical-fiction": [.bands, .label, .cloth],
        "religion": [.bands, .cloth],
        "science-fiction": [.block, .stripe, .jacket],
        "science": [.stripe, .block],
        "horror": [.jacket, .block, .stripe],
        "true-crime": [.jacket, .block],
        "mystery": [.jacket, .stripe, .label],
        "thriller": [.jacket, .stripe, .block],
        "young-adult": [.stripe, .jacket, .block],
        "adventure": [.block, .jacket],
        "business": [.block, .stripe],
        "dystopian": [.block, .jacket],
        "classics": [.cloth, .label],
        "literary-fiction": [.cloth, .stripe],
        "poetry": [.label, .cloth],
        "history": [.bands, .cloth, .label],
        "biography": [.jacket, .cloth],
        "memoir": [.stripe, .cloth, .jacket],
        "philosophy": [.label, .cloth],
        "short-stories": [.stripe, .cloth],
        "politics": [.cloth],
        "plays": [.cloth, .label],
        "humor": [.stripe, .block],
        "children": [.block, .stripe],
        "cooking": [.stripe, .label],
        "graphic-novels": [.block, .stripe, .jacket],
        "self-help": [.stripe, .block],
    ]
    /// For a genre that isn't listed, or none.
    static let plainBindings: [Binding] = [.cloth, .stripe]

    /// On a book thinner than this a pasted label runs nearly edge to edge, so its title stays readable.
    static let labelThin = 0.17

    /// - Parameter key: the book's series, else its title.
    static func binding(genre: String?, key: String) -> Binding {
        let suits = genre.flatMap { genreBindings[$0] } ?? plainBindings
        return suits[min(suits.count - 1, Int(hash(key + "|spine") * Double(suits.count)))]
    }

    /// A box on the spine, from its top left corner.
    struct Rect: Equatable {
        var x: Double
        var y: Double
        var w: Double
        var h: Double
    }

    struct Mark: Equatable {
        /// rule: a gilt line in the accent color. hairline: a thin line in the title's color. block:
        /// a flat block of the accent. stripe: the same down the side. band: a raised band in the
        /// leather. label: a paper label with a frame. diamond: a filled one (its box is the square
        /// before it's turned). lozenge: the same, outlined. dot: a round one.
        enum Kind: String, CaseIterable {
            case rule, hairline, block, stripe, band, label, diamond, lozenge, dot
        }

        let kind: Kind
        var box: Rect
    }

    struct Frame: Equatable {
        /// In the order they're painted, under the lettering.
        var marks: [Mark]
        var title: Rect
        /// The biggest the title may be set, before its style's scale.
        var titleMax: Double
        var author: Rect?
    }

    /// One gilt line.
    static let ruleHeight = 0.0065

    /// The line around a paper label, in points: how thick it is, and how far in from the label's edge
    /// its inner side comes.
    static func labelFrame(shelf: Double) -> (line: Double, inset: Double) {
        let line = max(0.6, shelf * 0.0045)
        return (line, shelf * 0.011 + line)
    }

    /// Where everything goes on a spine `w` thick and `h` tall.
    /// - Parameter author: how long the author's surname runs down the spine (0 for none; on raised
    ///   bands it's set across, so any length will do).
    /// - Parameter long: the marks move to the ends to leave a longer place for the title, for the widget's
    ///   small shelf (only without an author; the website has no use for it).
    /// - Parameter thin: whether it's a thin book, when `w` isn't its share of the Library's shelf.
    static func frame(_ binding: Binding, width w: Double, height h: Double, author: Double, long: Bool = false, thin: Bool? = nil) -> Frame {
        var marks: [Mark] = []
        let u = ruleHeight
        func across(_ kind: Mark.Kind, _ y: Double, _ tall: Double) {
            marks.append(Mark(kind: kind, box: Rect(x: 0, y: y, w: w, h: tall)))
        }
        func centered(_ kind: Mark.Kind, _ y: Double, _ side: Double) {
            marks.append(Mark(kind: kind, box: Rect(x: (w - side) / 2, y: y - side / 2, w: side, h: side)))
        }
        /// The middle `share` of the spine.
        func inner(_ share: Double, _ y: Double, _ tall: Double) -> Rect { Rect(x: w * (1 - share) / 2, y: y, w: w * share, h: tall) }

        switch binding {
        case .bands:
            let at = author > 0 ? [0.1, 0.235, 0.72, 0.855] : long ? [0.05, 0.95] : [0.1, 0.19, 0.82, 0.91]
            let head = long ? at[0] : at[1], foot = long ? at[1] : at[2]
            for y in at {
                across(.band, h * y - 0.011, 0.022)
                across(.rule, h * y - 0.022, u * 0.8)
                across(.rule, h * y + 0.018, u * 0.8)
            }
            if author > 0 { centered(.lozenge, h * (at[0] + at[1]) / 2, 0.029) }
            return Frame(marks: marks, title: inner(0.86, h * head + 0.035, h * (foot - head) - 0.07), titleMax: 0.1,
                         author: author > 0 ? inner(0.8, h * at[2] + 0.023, h * (at[3] - at[2]) - 0.046) : nil)
        case .label:
            let thin = thin ?? (w < labelThin)
            let top = h * (long ? 0.085 : 0.13)
            let tall = h * (author > 0 ? 0.52 : long ? 0.83 : 0.64)
            let room = min(author, h - 0.105 - top - tall)
            across(.rule, 0.05, u * 1.4)
            across(.rule, h - 0.06, u * 1.4)
            let pad = long ? 0.02 : 0.03
            marks.append(Mark(kind: .label, box: inner(thin ? 0.94 : 0.82, top, tall)))
            return Frame(marks: marks, title: inner(thin ? 0.8 : 0.62, top + pad, tall - pad * 2), titleMax: 0.085,
                         author: author > 0 ? inner(1, h - 0.085 - room, room) : nil)
        case .jacket:
            let foot = author > 0 ? author + 0.075 : long ? 0.06 : 0.085
            across(.block, h - foot, foot)
            return Frame(marks: marks, title: inner(0.9, long ? 0.035 : 0.055, h - foot - (long ? 0.055 : 0.085)), titleMax: 0.115,
                         author: author > 0 ? inner(1, h - foot + 0.03, author) : nil)
        case .block:
            let top = h * (long ? 0.06 : 0.12)
            across(.block, 0, top)
            across(.hairline, top + u * 1.6, u)
            if !long { centered(.dot, h - 0.045, min(0.036, w * 0.32)) }
            let taken = author > 0 ? author + 0.03 : 0
            return Frame(marks: marks, title: inner(0.9, top + (long ? 0.035 : 0.04), h - top - (long ? 0.065 : 0.14) - taken), titleMax: 0.105,
                         author: author > 0 ? inner(1, h - 0.09 - author, author) : nil)
        case .stripe:
            marks.append(Mark(kind: .stripe, box: Rect(x: w * 0.13, y: 0, w: max(0.011, w * 0.075), h: h)))
            let taken = author > 0 ? author + 0.04 : 0
            func beside(_ y: Double, _ tall: Double) -> Rect { Rect(x: w * 0.22, y: y, w: w * 0.71, h: tall) }
            return Frame(marks: marks, title: beside((long ? 0.035 : 0.055) + taken, h - (long ? 0.07 : 0.11) - taken), titleMax: 0.1,
                         author: author > 0 ? beside(0.055, author) : nil)
        case .cloth:
            let out = long ? 0.022 : 0
            across(.rule, 0.05 - out, u * 1.6)
            across(.rule, 0.071 - out, u * 0.8)
            across(.rule, h - 0.076 + out, u * 0.8)
            across(.rule, h - 0.06 + out, u * 1.6)
            if author > 0 { centered(.diamond, h - 0.14 - author, 0.021) }
            let taken = author > 0 ? author + 0.08 : 0
            return Frame(marks: marks, title: inner(0.86, long ? 0.065 : 0.105, h - (long ? 0.13 : 0.2) - taken), titleMax: 0.1,
                         author: author > 0 ? inner(1, h - 0.1 - author, author) : nil)
        }
    }
}
