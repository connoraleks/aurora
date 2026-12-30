import Foundation

/// A club's look: a color, an emblem and a motto. The color is the club's page and its club
/// card's (ClubRoom.theme); until one is picked it matches the emblem. The emblem is a bookplate
/// (the same frames, inks, drawings and initials a reader picks from), so nothing is uploaded; the
/// motto is one short line, printed on the plate's paper in the emblem's ink, whatever the club's
/// color is. Stored on clubs.color, clubs.emblem and clubs.motto (the database checks them); the
/// owner and admins set them. The emblem and motto show on the club's page, its card on the Clubs
/// list, the invite you're shown before joining and the club's share pictures. Mirrors
/// src/domain/club-look.ts.
struct ClubLook: Equatable, Hashable {
    static let mottoMax = 60
    /// The ink a motto prints in when the club has no emblem to take it from.
    static let mottoInk = Bookplate.Ink.charcoal
    static let empty = ClubLook(emblem: nil, motto: "")

    var emblem: Bookplate?
    /// "" for none.
    var motto: String
    /// "#rrggbb", or nil to match the emblem's ink.
    var color: String?

    init(emblem: Bookplate?, motto: String, color: String? = nil) {
        self.emblem = emblem
        self.motto = motto
        self.color = color
    }

    /// Whether there is no emblem and no motto to show.
    var isEmpty: Bool { emblem == nil && motto.isEmpty }

    /// The club's color: the one it picked, else its emblem's ink. Nil for a club with neither.
    var pageColor: String? { color ?? emblem?.ink.hex }

    /// The ink the emblem and motto print in.
    var ink: Bookplate.Ink { emblem?.ink ?? Self.mottoInk }

    /// What to save: nothing for the parts the club doesn't have, the motto as one clean line.
    var stored: ClubLook { ClubLook(emblem: BookplateRules.toStore(emblem), motto: Self.cleanMotto(motto), color: AppTheme.normalizeHex(color)) }

    /// A motto as it's stored: one line (line breaks and runs of spaces become one space),
    /// trimmed, at most 60 characters, counted the way the database counts them.
    static func cleanMotto(_ text: String) -> String {
        let line = text.split(whereSeparator: \.isWhitespace).joined(separator: " ")
        var kept = String.UnicodeScalarView()
        kept.append(contentsOf: line.unicodeScalars.prefix(mottoMax))
        var cut = String(kept)
        while cut.last?.isWhitespace == true { cut.removeLast() }
        return cut
    }

    /// A motto while it's being typed: one line, cut at the limit, its spaces left alone.
    static func typedMotto(_ text: String) -> String {
        var kept = String.UnicodeScalarView()
        kept.append(contentsOf: text.replacingOccurrences(of: "\n", with: " ").unicodeScalars.prefix(mottoMax))
        return String(kept)
    }

    /// A new emblem to start from: the open book in a round frame, with the club's initials.
    static func sampleEmblem(clubName: String) -> Bookplate {
        var plate = Bookplate.sample
        plate.initials = BookplateRules.initialsFromName(clubName)
        return plate
    }

    /// What VoiceOver says for a club's emblem: "Tuesday Readers' emblem: bookworm, initials T R".
    static func emblemLabel(_ emblem: Bookplate, clubName: String? = nil) -> String {
        var parts: [String] = []
        if let motif = emblem.motif { parts.append(motif.label.lowercased()) }
        if !emblem.initials.isEmpty { parts.append("initials " + emblem.initials.map(String.init).joined(separator: " ")) }
        let whose = clubName.map { "\(Words.possessive($0)) emblem" } ?? "Club emblem"
        return whose + ": " + parts.joined(separator: ", ")
    }
}

extension ClubLook: Decodable {
    private enum CodingKeys: String, CodingKey { case emblem, motto, color }

    /// A club's stored look, with anything this app can't draw left out.
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let plate = try? c.decodeIfPresent(Lossy<Bookplate>.self, forKey: .emblem)
        let line = try? c.decodeIfPresent(String.self, forKey: .motto)
        let picked = (try? c.decodeIfPresent(String.self, forKey: .color)) ?? nil
        self.init(emblem: plate?.value, motto: Self.cleanMotto(line ?? ""), color: AppTheme.normalizeHex(picked))
    }
}

/// Club settings' words for the color, the same as CLUB_COLOR_WORDS on the website (club-look.test.ts checks).
enum ClubColorWords {
    static let title = "Club color"
    static let match = "Match the emblem"
    /// The same choice while the club has no emblem to match.
    static let none = "No color"
    static let any = "Any color"
    static let hint = "The club's page and its club card are in this color. The emblem and motto keep their own ink."
}
