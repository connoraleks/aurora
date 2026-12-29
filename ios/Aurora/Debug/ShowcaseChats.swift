#if DEBUG
import Foundation

/// The showcase reader's messages: the club's chat, long enough to scroll back through, and
/// private ones with Ana and Leo. Sending, reacting, editing and the rest work on this copy, so
/// the chat can be walked through in a simulator. Everyone and everything said is made up.
enum ShowcaseChats {
    typealias F = ShowcaseFixtures

    static let club = F.id(1001), ana = F.id(1002), leo = F.id(1003)

    private static let lock = NSLock()
    /// Oldest first, as in the chat.
    private static var said: [UUID: [[String: Any]]] = [club: clubChat, ana: anasChat, leo: leosChat]
    private static var unread: [UUID: Int] = [club: 3, ana: 1, leo: 0]
    private static var muted: Set<UUID> = [leo]

    static func rpc(_ name: String, params: [String: Any]) -> Any? {
        lock.withLock {
            let conversation = (params["p_conversation"] as? String).flatMap(UUID.init(uuidString:))
            let message = (params["p_message"] as? String)?.lowercased()
            switch name {
            case "my_conversations":
                let words = (params["p_search"] as? String ?? "").lowercased()
                return [club, ana, leo].map { header($0, opened: false) }
                    .filter { words.isEmpty || title(of: $0).lowercased().contains(words) }
                    .filter { row in (params["p_before"] as? String).map { (row["at"] as? String ?? "") < $0 } ?? true }
                    .sorted { ($0["at"] as? String ?? "") > ($1["at"] as? String ?? "") }
            case "conversation":
                return conversation.map { header($0, opened: true) }
            case "club_chat":
                return header(club, opened: false)
            case "open_conversation":
                let friend = (params["p_friend"] as? String).flatMap(UUID.init(uuidString:))
                return F.s(friend == F.leo ? leo : ana)
            case "chat_messages":
                let all = said[conversation ?? club] ?? []
                let before = params["p_before"] as? String
                let earlier = before.map { start in all.filter { ($0["created_at"] as? String ?? "") < start } } ?? all
                let page = Array(earlier.suffix(params["p_limit"] as? Int ?? 50))
                var answer: [String: Any] = ["messages": Array(page.reversed()), "next": NSNull()]
                if page.count < earlier.count, let first = page.first {
                    answer["next"] = ["before": first["created_at"] ?? "", "before_id": first["id"] ?? ""]
                }
                return answer
            case "send_message":
                guard let conversation else { return nil }
                var new = text(0, 0, F.me, params["p_body"] as? String ?? "")
                new["id"] = F.s(UUID())
                new["client_id"] = params["p_client_id"]
                if let book = (params["p_book"] as? String).flatMap(UUID.init(uuidString:)) {
                    new["book"] = F.book(book)
                    new["percent"] = books.first { $0.0 == book }?.1 ?? 0
                }
                if let reply = (params["p_reply_to"] as? String)?.lowercased(), let to = said[conversation]?.first(where: { $0["id"] as? String == reply }) {
                    new["reply"] = quote(of: to)
                }
                said[conversation, default: []].append(new)
                return new["id"]
            case "react_to_message":
                change(message) { row in
                    let kind = params["p_kind"] as? String ?? "love", on = params["p_on"] as? Bool ?? true
                    // One line for each kind, like the real answer: how many, and whether you're one.
                    var all = row["reactions"] as? [[String: Any]] ?? []
                    let i = all.firstIndex { $0["kind"] as? String == kind }
                    let had = i.map { all[$0]["mine"] as? Bool == true } ?? false
                    let count = (i.map { all[$0]["count"] as? Int ?? 0 } ?? 0) + (on ? 1 : 0) - (had ? 1 : 0)
                    if let i { all[i] = reaction(kind, count, mine: on) } else { all.append(reaction(kind, count, mine: on)) }
                    row["reactions"] = all.filter { $0["count"] as? Int != 0 }
                }
            case "edit_message":
                change(message) { $0["body"] = params["p_body"]; $0["edited_at"] = F.ago(minutes: 0) }
            case "delete_message":
                change(message) { $0["state"] = "deleted"; $0["body"] = NSNull(); $0["reactions"] = [[String: Any]]() }
            case "hide_message":
                change(message) { $0["hidden"] = params["p_hidden"] }
            case "cover_message":
                change(message) { row in
                    let book = (params["p_book"] as? String).flatMap(UUID.init(uuidString:)) ?? F.lantern
                    row["book"] = F.book(book)
                    row["percent"] = books.first { $0.0 == book }?.1 ?? 0
                    row["covered_by_other"] = true
                }
            case "uncover_message":
                change(message) { $0["book"] = NSNull(); $0["percent"] = NSNull(); $0["covered_by_other"] = false }
            case "reveal_message":
                change(message) { $0["state"] = "open"; $0["can_reveal"] = false; $0["body"] = "The almanac's last page made me cry on the train." }
            case "mute_conversation":
                if let conversation { if params["p_muted"] as? Bool == true { muted.insert(conversation) } else { muted.remove(conversation) } }
            case "read_conversation":
                if let conversation { unread[conversation] = 0 }
            case "club_message_reports":
                return [[
                    "report_id": F.s(F.id(1091)), "message_id": F.s(F.id(1160)), "author_name": "Leo Martins",
                    "body": "Whoever moved the meeting again owes me a coffee.", "hidden": false, "gone": false,
                ] as [String: Any]]
            default:
                return nil
            }
            return true
        }
    }

    /// Conversations with something new, for the badge on Social's switch.
    static var waiting: Int { lock.withLock { unread.filter { $0.value > 0 && !muted.contains($0.key) }.count } }

    private static func change(_ id: String?, _ edit: (inout [String: Any]) -> Void) {
        for (conversation, rows) in said {
            if let i = rows.firstIndex(where: { $0["id"] as? String == id }) { edit(&said[conversation]![i]) }
        }
    }

    // MARK: Building blocks

    /// What Sam can write about, and how far Sam is.
    private static let books: [(UUID, Double)] = [(F.lantern, 42), (F.orchard, 18), (F.pines, 100)]

    private static func title(of row: [String: Any]) -> String {
        ((row["club"] as? [String: Any])?["name"] ?? (row["friend"] as? [String: Any])?["display_name"]) as? String ?? ""
    }

    private static func header(_ id: UUID, opened: Bool) -> [String: Any] {
        let last = said[id]?.last
        var row: [String: Any] = [
            "id": F.s(id), "kind": id == club ? "club" : "friends", "at": last?["created_at"] ?? F.ago(minutes: 0),
            "muted": muted.contains(id), "unread": unread[id] ?? 0, "writing": "yes", "last": last ?? NSNull(),
            "club": NSNull(), "friend": NSNull(), "books": NSNull(),
        ]
        if id == club {
            row["club"] = [
                "id": F.s(F.club), "name": "Thursday Night Readers", "role": F.clubAdmin ? "admin" : "member", "members": 4,
                "book": F.book(F.lantern),
            ] as [String: Any]
        } else {
            row["friend"] = F.person(id == leo ? F.leo : F.ana)
        }
        if opened { row["books"] = books.map { book, percent in F.book(book).merging(["percent": percent]) { $1 } } }
        return row
    }

    private static func reaction(_ kind: String, _ count: Int, mine: Bool = false) -> [String: Any] {
        ["kind": kind, "count": count, "mine": mine]
    }

    private static func quote(of row: [String: Any]) -> [String: Any] {
        ["id": row["id"] ?? NSNull(), "state": row["state"] ?? "open", "body": row["body"] ?? NSNull(),
         "author_name": (row["author"] as? [String: Any])?["display_name"] ?? NSNull()]
    }

    private static func text(_ n: Int, _ minutes: Double, _ from: UUID, _ body: String?, state: String = "open",
                             about: (UUID, Double)? = nil, canReveal: Bool = false, reply: [String: Any]? = nil,
                             reactions: [[String: Any]] = [], edited: Bool = false) -> [String: Any] {
        [
            "id": F.s(F.id(1100 + n)), "kind": "text", "state": state, "created_at": F.ago(minutes: minutes),
            "edited_at": edited ? F.ago(minutes: minutes - 1) : NSNull(), "author": F.person(from), "body": body ?? NSNull(),
            "client_id": NSNull(), "event": NSNull(), "hidden": false, "book": about.map { F.book($0.0) as Any } ?? NSNull(),
            "percent": about.map { $0.1 as Any } ?? NSNull(), "covered_by_other": false, "can_reveal": canReveal, "reply": reply ?? NSNull(),
            "reactions": reactions,
        ]
    }

    private static func news(_ n: Int, _ minutes: Double, _ from: UUID, _ event: [String: Any]) -> [String: Any] {
        text(n, minutes, from, nil).merging(["kind": "event", "event": event]) { $1 }
    }

    // MARK: What was said

    private static let clubChat: [[String: Any]] = {
        let day = 60.0 * 24
        let people = [F.priya, F.leo, F.ana, F.me]
        let chatter = [
            "Did anyone else stay up too late with this one?", "I'm on the train with it now.", "The harbor scenes are so good.",
            "Listening to it while I cook.", "Two chapters behind, don't wait for me.", "I bought the paperback in the end.",
        ]
        // Weeks of it, so scrolling up has earlier pages to load.
        let earlier = (0 ..< 90).map { i in text(200 + i, day * 40 - Double(i) * 540, people[i % 4], chatter[i % 6]) }
        let when = text(1, day * 2 + 30, F.priya, "Are we still on for Thursday?")
        return earlier + [
            when,
            text(2, day * 2 + 26, F.leo, "Yes! I'm bringing the good biscuits.", reactions: [reaction("love", 2, mine: true)]),
            // `-showcaseHome sociable,canceled`: the meeting was called off.
            news(3, day * 1 + 200, F.priya, Showcase.homeState.contains("canceled") ? [
                "type": "meeting", "title": "The Lantern Keeper, part one", "canceled": true,
            ] : [
                "type": "meeting", "meeting_id": F.s(F.meeting), "title": "The Lantern Keeper, part one", "starts_at": F.iso(F.meetingDate),
            ]),
            text(4, day * 1 + 120, F.me, "I can be there from 7.", reply: quote(of: when)),
            text(5, 190, F.ana, nil, state: "covered", about: (F.lantern, 71)),
            text(6, 95, F.me, "The letters in the lamp room. I did not see that coming.", about: (F.lantern, 42), reactions: [reaction("love", 1)]),
            text(60, 44, F.leo, "Whoever moved the meeting again owes me a coffee."),
            text(7, 43, F.leo, "Notes from last time are here: https://example.com/notes."),
            text(8, 12, F.priya, "See you all Thursday. Bring one question about the harbor master.", edited: true),
        ]
    }()

    private static let anasChat: [[String: Any]] = [
        text(20, 60 * 28, F.ana, "You were right about The Glass Orchard."),
        text(21, 60 * 27, F.me, "Told you! How far are you?"),
        text(22, 60 * 5, F.ana, nil, state: "covered", about: (F.tide, 100), canReveal: true),
        text(23, 25, F.ana, "Want to start the next one together?"),
        text(24, 24, F.ana, "I'd go for this: https://bookworms.live/books/\(F.s(F.rivers))"),
        text(25, 12, F.me, "Oh, I want that one"),
    ]

    private static let leosChat: [[String: Any]] = [
        text(30, 60 * 24 * 6, F.me, "Hollow Pines is yours if you want my copy."),
        text(31, 60 * 24 * 6 - 8, F.leo, "Yes please."),
    ]
}
#endif
