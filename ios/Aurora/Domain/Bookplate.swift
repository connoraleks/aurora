import CoreGraphics
import Foundation

/// A bookplate: a small emblem a reader makes for themselves from a frame, an ink, a line
/// drawing and up to three initials. It is their stamp: it signs their guestbook notes, stamps
/// their share pictures and sits beside their picture on their page. It is their picture only
/// when they choose it (`ProfilePicture`), or while they have none. Stored on
/// profiles.bookplate (the database checks the same lists); mirrors src/domain/bookplate.ts
/// line for line.
struct Bookplate: Codable, Equatable, Hashable {
    enum Frame: String, CaseIterable, Identifiable {
        case round, seal, plate
        var id: String { rawValue }
        var label: String {
            switch self {
            case .round: "Round"
            case .seal: "Seal"
            case .plate: "Plate"
            }
        }
    }

    enum Ink: String, CaseIterable, Identifiable {
        case oxblood, forest, navy, plum, teal, sepia, rust, charcoal
        var id: String { rawValue }
        var label: String { rawValue.prefix(1).uppercased() + rawValue.dropFirst() }
        /// A bookplate is printed: its paper and inks are the same on every theme.
        var hex: String {
            switch self {
            case .oxblood: "#7a1f2b"
            case .forest: "#1f5136"
            case .navy: "#1f3a68"
            case .plum: "#5b2a6b"
            case .teal: "#0f5c63"
            case .sepia: "#6b4423"
            case .rust: "#9a4513"
            case .charcoal: "#2b2b33"
            }
        }
    }

    enum Motif: String, CaseIterable, Identifiable {
        case book, worm, feather, coffee, glasses, flame
        case cat, dog, bird, rabbit, snail, turtle
        case leaf, flower, tree, mountain, moon, sun
        case sparkles, heart, crown, key, anchor, compass
        case castle, swords, ghost, rocket, telescope, lighthouse
        var id: String { rawValue }
        var label: String {
            switch self {
            case .book: "Open book"
            case .worm: "Bookworm"
            case .feather: "Quill"
            case .tree: "Pine tree"
            default: rawValue.prefix(1).uppercased() + rawValue.dropFirst()
            }
        }
        /// The drawing's path, in a 24 by 24 box.
        var path: String { BookplateMotifs.paths[rawValue] ?? "" }
    }

    static let paperHex = "#f5eedd"
    static let sample = Bookplate(frame: .round, ink: .oxblood, motif: .book, initials: "")

    var frame: Frame
    var ink: Ink
    /// The drawing, or nil for a monogram of the initials alone.
    var motif: Motif?
    /// Up to three of A to Z and 0 to 9, or "" for the drawing alone.
    var initials: String

    init(frame: Frame, ink: Ink, motif: Motif?, initials: String) {
        self.frame = frame
        self.ink = ink
        self.motif = motif
        self.initials = initials
    }

    enum CodingKeys: String, CodingKey { case frame, ink, motif, initials }

    /// A stored bookplate. Throws when there's none this app can draw (an unknown frame or
    /// ink, or nothing to print), so read it through `Lossy`.
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        guard let frame = Frame(rawValue: try c.decode(String.self, forKey: .frame)),
              let ink = Ink(rawValue: try c.decode(String.self, forKey: .ink)) else {
            throw DecodingError.dataCorruptedError(forKey: .frame, in: c, debugDescription: "Unknown frame or ink")
        }
        // A drawing a newer app added: fall back to the initials if there are any.
        let drawing: String? = try? c.decodeIfPresent(String.self, forKey: .motif)
        let motif = drawing.flatMap(Motif.init(rawValue:))
        let letters: String? = try? c.decodeIfPresent(String.self, forKey: .initials)
        let typed = BookplateRules.cleanInitials(letters ?? "")
        let initials = BookplateRules.initialsRefused(typed) ? "" : typed
        guard motif != nil || !initials.isEmpty else {
            throw DecodingError.dataCorruptedError(forKey: .motif, in: c, debugDescription: "Nothing to print")
        }
        self.init(frame: frame, ink: ink, motif: motif, initials: initials)
    }

    /// What's saved: empty parts are left out of the stored object.
    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(frame.rawValue, forKey: .frame)
        try c.encode(ink.rawValue, forKey: .ink)
        if let motif { try c.encode(motif.rawValue, forKey: .motif) }
        let clean = BookplateRules.cleanInitials(initials)
        if !clean.isEmpty { try c.encode(clean, forKey: .initials) }
    }
}

enum BookplateRules {
    static let initialsMax = 3
    /// Below this many points across, a bookplate with both shows the drawing alone.
    static let small: CGFloat = 40
    /// How many bumps run around a seal's edge (the achievement stamps have the same rim).
    static let sealBumps = 18

    /// Three letters that spell something we'd rather not print on a page other people see.
    private static let refused: Set<String> = ["ASS", "CUM", "FAG", "FCK", "FUC", "FUK", "KKK", "NIG", "SEX", "TIT"]

    /// Initials as they're stored: capitals and digits only, accents folded to the plain
    /// letter (É becomes E), at most three. Anything else typed is dropped.
    static func cleanInitials(_ text: String) -> String {
        var kept = ""
        for scalar in text.decomposedStringWithCanonicalMapping.uppercased().unicodeScalars {
            // A to Z and 0 to 9.
            guard (65 ... 90).contains(scalar.value) || (48 ... 57).contains(scalar.value) else { continue }
            kept.unicodeScalars.append(scalar)
            if kept.unicodeScalars.count == initialsMax { break }
        }
        return kept
    }

    static func initialsRefused(_ initials: String) -> Bool { refused.contains(initials) }

    /// The initials a name suggests: its first and last word.
    static func initialsFromName(_ name: String) -> String {
        let parts = name.split(whereSeparator: \.isWhitespace)
        guard let first = parts.first else { return "" }
        let last = parts.count > 1 ? parts[parts.count - 1].prefix(1) : ""
        return cleanInitials(String(first.prefix(1)) + last)
    }

    /// What to save: nil when nothing would be drawn.
    static func toStore(_ plate: Bookplate?) -> Bookplate? {
        guard var plate else { return nil }
        plate.initials = cleanInitials(plate.initials)
        return plate.motif == nil && plate.initials.isEmpty ? nil : plate
    }

    /// Why a bookplate can't be saved, in words to show, or nil when it can.
    static func problem(_ plate: Bookplate?) -> String? {
        guard let plate else { return nil }
        let initials = cleanInitials(plate.initials)
        if plate.motif == nil && initials.isEmpty { return "Pick a drawing or type your initials." }
        if initialsRefused(initials) { return "Pick different initials." }
        return nil
    }

    struct MotifBox: Equatable {
        var x: CGFloat
        var y: CGFloat
        var size: CGFloat
        var stroke: CGFloat
    }

    struct InitialsBox: Equatable {
        var y: CGFloat
        var size: CGFloat
        var spacing: CGFloat
    }

    /// Where the drawing and the initials sit in the plate's 100 by 100 space.
    struct PlateLayout: Equatable {
        var motif: MotifBox?
        var initials: InitialsBox?
    }

    /// The layout for a plate drawn `size` points across. The same numbers as the website.
    static func layout(_ plate: Bookplate, size: CGFloat) -> PlateLayout {
        let isSmall = size < small
        // A plate has square corners to fill; the round frames keep their contents nearer the middle.
        let roomy = plate.frame == .plate
        if plate.motif != nil, !plate.initials.isEmpty, !isSmall {
            let box: CGFloat = roomy ? 40 : 34
            return PlateLayout(
                motif: MotifBox(x: 50 - box / 2, y: roomy ? 15 : 20, size: box, stroke: 2),
                initials: InitialsBox(y: roomy ? 72 : 70, size: plate.initials.count == 3 ? 15 : 17, spacing: 1.5)
            )
        }
        if plate.motif != nil {
            let box: CGFloat = isSmall ? 52 : roomy ? 50 : 46
            return PlateLayout(motif: MotifBox(x: 50 - box / 2, y: 50 - box / 2, size: box, stroke: isSmall ? 2.4 : 2), initials: nil)
        }
        let length = plate.initials.count
        return PlateLayout(motif: nil, initials: InitialsBox(y: 51, size: length == 3 ? 24 : length == 2 ? 34 : 40, spacing: length > 1 ? 1 : 0))
    }

    enum Tone: Equatable { case paper, ink }

    /// One piece of a frame, in the plate's 100 by 100 space.
    enum PlateShape: Equatable {
        case circle(cx: CGFloat, cy: CGFloat, r: CGFloat, fill: Tone?, stroke: Tone?, width: CGFloat)
        case rect(x: CGFloat, y: CGFloat, w: CGFloat, h: CGFloat, rx: CGFloat, fill: Tone?, stroke: Tone?, width: CGFloat)
    }

    /// The frame, back to front: paper with an inked border (round, plate) or solid ink with
    /// a scalloped rim (seal). Small plates drop the fine inner line.
    static func frame(_ frame: Bookplate.Frame, small: Bool) -> [PlateShape] {
        switch frame {
        case .seal:
            // Drawn twice: a hair of paper behind the ink, so a dark seal still has an edge on a dark page.
            func rim(_ r: CGFloat, _ fill: Tone) -> [PlateShape] {
                (0 ..< sealBumps).map { i -> PlateShape in
                    let a = CGFloat(i) / CGFloat(sealBumps) * .pi * 2
                    return .circle(cx: round2(50 + cos(a) * 42), cy: round2(50 + sin(a) * 42), r: r, fill: fill, stroke: nil, width: 0)
                }
            }
            return rim(8, .paper)
                + [.circle(cx: 50, cy: 50, r: 43, fill: .paper, stroke: nil, width: 0)]
                + rim(7, .ink)
                + [.circle(cx: 50, cy: 50, r: 42, fill: .ink, stroke: nil, width: 0)]
                + (small ? [] : [.circle(cx: 50, cy: 50, r: 36.5, fill: nil, stroke: .paper, width: 0.9)])
        case .plate:
            return [
                .rect(x: 3, y: 3, w: 94, h: 94, rx: 15, fill: .paper, stroke: nil, width: 0),
                .rect(x: 7, y: 7, w: 86, h: 86, rx: 11.5, fill: nil, stroke: .ink, width: 2.5),
            ] + (small ? [] : [.rect(x: 11.5, y: 11.5, w: 77, h: 77, rx: 8, fill: nil, stroke: .ink, width: 0.8)])
        case .round:
            return [
                .circle(cx: 50, cy: 50, r: 48, fill: .paper, stroke: nil, width: 0),
                .circle(cx: 50, cy: 50, r: 45, fill: nil, stroke: .ink, width: 2.5),
            ] + (small ? [] : [.circle(cx: 50, cy: 50, r: 40.5, fill: nil, stroke: .ink, width: 0.8)])
        }
    }

    private static func round2(_ n: CGFloat) -> CGFloat { (n * 100).rounded() / 100 }

    /// What the drawing and initials are printed in: ink on paper, or paper on a seal's ink.
    static func contentTone(_ frame: Bookplate.Frame) -> Tone { frame == .seal ? .paper : .ink }

    /// What VoiceOver says for a bookplate.
    static func label(_ plate: Bookplate, owner: String? = nil) -> String {
        var parts: [String] = []
        if let motif = plate.motif { parts.append(motif.label.lowercased()) }
        if !plate.initials.isEmpty { parts.append("initials " + plate.initials.map(String.init).joined(separator: " ")) }
        return (owner.map { "\($0)'s bookplate" } ?? "Bookplate") + ": " + parts.joined(separator: ", ")
    }

    /// One step of a drawing's path.
    enum PathStep: Equatable {
        case move(CGPoint)
        case line(CGPoint)
        case curve(to: CGPoint, control1: CGPoint, control2: CGPoint)
        case close
    }

    /// A drawing's path read into steps. The paths use only M, L, C and Z with absolute
    /// numbers separated by spaces; anything else ends the reading there.
    static func steps(_ path: String) -> [PathStep] {
        var steps: [PathStep] = []
        var command: Character?
        var numbers = ""
        func flush() -> Bool {
            guard let command else { return true }
            let n = numbers.split(separator: " ").compactMap { Double($0) }.map { CGFloat($0) }
            switch command {
            case "M" where n.count == 2: steps.append(.move(CGPoint(x: n[0], y: n[1])))
            case "L" where n.count == 2: steps.append(.line(CGPoint(x: n[0], y: n[1])))
            case "C" where n.count == 6:
                steps.append(.curve(to: CGPoint(x: n[4], y: n[5]), control1: CGPoint(x: n[0], y: n[1]), control2: CGPoint(x: n[2], y: n[3])))
            case "Z" where n.isEmpty: steps.append(.close)
            default: return false
            }
            return true
        }
        for ch in path {
            if ch == "M" || ch == "L" || ch == "C" || ch == "Z" {
                guard flush() else { return steps }
                command = ch
                numbers = ""
            } else {
                numbers.append(ch)
            }
        }
        _ = flush()
        return steps
    }
}
