import Foundation

/// Club superlatives: a few friendly titles a club hands out for its last 90 days. Off until
/// the owner or an admin switches them on (clubs.superlatives). The database works out who
/// holds each title (public.club_superlatives): only firsts, a real lead, at most two members
/// sharing one, and never a title for doing least. This file names the titles and says why
/// someone holds one. Mirrors src/domain/club-superlatives.ts.
struct ClubSuperlatives: Equatable {
    /// How far back the titles look.
    static let days = 90
    /// A club hands out titles once it has this many members.
    static let membersNeeded = 3
    static let none = ClubSuperlatives(enabled: false, canEdit: false, members: 0, titles: [])

    enum Key: String, CaseIterable {
        case talker, regular, finisher, pageTurner = "page_turner", tastemaker

        var title: String {
            switch self {
            case .talker: "Conversation starter"
            case .regular: "Meeting regular"
            case .finisher: "Sees books through"
            case .pageTurner: "Page turner"
            case .tastemaker: "Tastemaker"
            }
        }
    }

    struct Title: Equatable, Identifiable {
        let key: Key
        let amount: Int
        /// One member, or two who share the title.
        let holders: [UUID]

        var id: String { key.rawValue }

        /// Why someone holds the title: "12 comments", or "12 comments each" when two share it.
        var reason: String {
            let n = amount.formatted(.number.locale(Locale(identifier: "en_US")))
            let one = amount == 1
            let line = switch key {
            case .talker: "\(n) \(one ? "comment" : "comments")"
            case .regular: "Going to \(n) \(one ? "meeting" : "meetings")"
            case .finisher: "Finished \(n) \(one ? "club book" : "club books")"
            case .pageTurner: "Read \(n) \(one ? "page" : "pages")"
            case .tastemaker: "\(n) \(one ? "pick" : "picks") the club voted in"
            }
            return holders.count > 1 ? "\(line) each" : line
        }
    }

    var enabled: Bool
    /// You're the owner or an admin.
    var canEdit: Bool
    var members: Int
    var titles: [Title]

    /// What the card says when there are no titles to show, or nil when there are.
    var note: String? {
        if !titles.isEmpty { return nil }
        if members < Self.membersNeeded { return "Titles start once the club has \(Self.membersNeeded) members." }
        return "No titles yet. They show up as the club talks, meets and reads."
    }

    /// "Ana", or "Ana and Ben" for a shared title.
    static func names(_ names: [String]) -> String {
        names.count > 1 ? "\(names[0]) and \(names[1])" : (names.first ?? "")
    }

    /// The titles in the app's own order, one per key, without anything this app doesn't know.
    static func tidy(_ titles: [Title]) -> [Title] {
        var seen = Set<Key>()
        let kept = titles.filter { $0.amount > 0 && !$0.holders.isEmpty && seen.insert($0.key).inserted }
        return Key.allCases.compactMap { key in kept.first { $0.key == key } }
    }
}

extension ClubSuperlatives: Decodable {
    private enum CodingKeys: String, CodingKey { case enabled, canEdit = "can_edit", members, titles }

    /// What the database answered, with anything this app doesn't know left out.
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let rows = (try? c.decodeIfPresent([Lossy<Title>].self, forKey: .titles)) ?? []
        self.init(
            enabled: (try? c.decodeIfPresent(Bool.self, forKey: .enabled)) ?? false,
            canEdit: (try? c.decodeIfPresent(Bool.self, forKey: .canEdit)) ?? false,
            members: max(0, (try? c.decodeIfPresent(Int.self, forKey: .members)) ?? 0),
            titles: Self.tidy(rows.compactMap(\.value))
        )
    }
}

extension ClubSuperlatives.Title: Decodable {
    private enum CodingKeys: String, CodingKey { case key, amount, holders }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        guard let key = ClubSuperlatives.Key(rawValue: try c.decode(String.self, forKey: .key)) else {
            throw DecodingError.dataCorruptedError(forKey: .key, in: c, debugDescription: "A title this app doesn't know")
        }
        self.init(key: key, amount: try c.decode(Int.self, forKey: .amount), holders: Array(try c.decode([UUID].self, forKey: .holders).prefix(2)))
    }
}
