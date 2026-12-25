#if DEBUG
import Foundation

/// What Sam's club said on the pages of The Lantern Keeper: the four functions of
/// 20270325000600_passages.sql, answered from the showcase's own store, so a comment or an emoji
/// left in the reader is there in the discussion too.
enum ShowcasePassages {
    typealias Store = [String: [[String: Any]]]
    private static let names: Set<String> = ["club_passages", "passage_thread", "mark_passage", "set_passage_reaction"]

    /// Nil when the function isn't one of these.
    static func rpc(_ name: String, params: [String: Any], store: inout Store) -> Any? {
        guard names.contains(name) else { return nil }
        let limit = limit(params, store)
        switch name {
        case "club_passages":
            let rows = (store["passages"] ?? []).filter { text($0["club_book_id"]) == text(params["p_club_book"]) }
            let next = rows.filter { anchor($0) > limit }.map(anchor).min()
            return ["passages": rows.compactMap { shown($0, limit: limit, store: store) }, "next": next ?? NSNull()] as [String: Any]
        case "passage_thread":
            guard let row = row(params["p_passage"], store), let passage = shown(row, limit: limit, store: store) else { return NSNull() }
            return ["passage": passage, "comments": comments(row, limit: limit, store: store)]
        case "set_passage_reaction":
            guard let kind = params["p_kind"] as? String, let id = text(params["p_passage"]) else { return NSNull() }
            react(id, kind, on: params["p_on"] as? Bool ?? true, store: &store)
            return NSNull()
        default:
            return mark(params, store: &store)
        }
    }

    /// The rows the page starts with. The comments on them are in the `comments` table.
    static func seed(minutes: (Double) -> String) -> [[String: Any]] {
        func passage(_ n: Int, _ kind: String, _ quote: String?, _ label: String?, _ from: Double, _ to: Double,
                     _ hours: Double, _ reactions: [(String, UUID)] = []) -> [String: Any] {
            [
                "id": ShowcaseFixtures.s(ShowcaseFixtures.id(n)), "club_book_id": ShowcaseFixtures.s(ShowcaseFixtures.cbLantern),
                "kind": kind, "quote": quote ?? NSNull(), "label": label ?? NSNull(), "from_percent": from, "anchor_percent": to,
                "created_at": minutes(hours * 60),
                "reactions": reactions.map { ["kind": $0.0, "user_id": ShowcaseFixtures.s($0.1)] },
            ]
        }
        let (me, priya, leo, ana) = (ShowcaseFixtures.me, ShowcaseFixtures.priya, ShowcaseFixtures.leo, ShowcaseFixtures.ana)
        return [
            passage(621, "pages", nil, "2. The Map on the Wall", 24, 25.8, 60),
            passage(622, "text", "She had not seen a wave.", "3. Weather", 38.6, 39.2, 30, [("wow", leo), ("wow", ana), ("sad", me)]),
            passage(623, "audio", nil, "3. Weather", 40.4, 41, 20),
            passage(624, "text", "The quiet was worse than the noise.", "3. Weather", 45.4, 46.04, 9, [("love", ana), ("wow", leo), ("wow", me)]),
            passage(625, "text", "Its beam went out over the water, west and then north and then home again", "3. Weather", 48.6, 49.9, 6,
                    [("wow", priya), ("wow", leo), ("love", ana)]),
        ]
    }

    /// How far Sam has read, as the database reckons it: the logged place, and a few points of
    /// the page on screen past it.
    private static func limit(_ params: [String: Any], _ store: Store) -> Double {
        let logged = position(store)
        guard let reached = number(params["p_reached"]) else { return logged }
        return max(logged, min(reached, logged + 5))
    }

    static func position(_ store: Store) -> Double {
        let entry = ShowcaseFixtures.s(ShowcaseFixtures.eLantern)
        return number(store["user_books"]?.first { text($0["id"]) == entry }?["progress_percent"]) ?? 42
    }

    /// The comments the discussion page may load: none on words Sam hasn't read yet.
    static func readable(_ rows: [[String: Any]], store: Store) -> [[String: Any]] {
        let logged = position(store)
        return rows.filter { text($0["passage_id"]) == nil || anchor($0) <= logged }
    }

    private static func comments(_ row: [String: Any], limit: Double, store: Store) -> [[String: Any]] {
        (store["comments"] ?? [])
            .filter { text($0["passage_id"]) == text(row["id"]) && $0["deleted_at"] is NSNull && (anchor($0) <= limit || text($0["author_id"]) == me) }
            .sorted { ($0["created_at"] as? String ?? "") < ($1["created_at"] as? String ?? "") }
    }

    private static func shown(_ row: [String: Any], limit: Double, store: Store) -> [String: Any]? {
        let count = comments(row, limit: limit, store: store).count
        var order: [String] = []
        var given: [String: [String]] = [:]
        for reaction in row["reactions"] as? [[String: String]] ?? [] {
            // Sam's own are always there; the others' once Sam has read that far.
            guard let kind = reaction["kind"], anchor(row) <= limit || reaction["user_id"] == me else { continue }
            if given[kind] == nil { order.append(kind) }
            given[kind, default: []].append(reaction["user_id"] ?? "")
        }
        guard count > 0 || !order.isEmpty else { return nil }
        var passage = row
        passage["comment_count"] = count
        passage["reactions"] = order.map { kind -> [String: Any] in
            ["kind": kind, "count": given[kind]!.count, "mine": given[kind]!.contains(me)]
        }
        return passage
    }

    private static func react(_ id: String, _ kind: String, on: Bool, store: inout Store) {
        guard let i = store["passages"]?.firstIndex(where: { text($0["id"]) == id }) else { return }
        var reactions = (store["passages"]![i]["reactions"] as? [[String: String]] ?? []).filter { $0["kind"] != kind || $0["user_id"] != me }
        if on { reactions.append(["kind": kind, "user_id": me]) }
        store["passages"]![i]["reactions"] = reactions
    }

    private static func mark(_ params: [String: Any], store: inout Store) -> String {
        let quote = params["p_quote"] as? String
        let to = number(params["p_to"]) ?? 0
        let club = text(params["p_club_book"]) ?? ""
        let known = (store["passages"] ?? []).first { row in
            text(row["club_book_id"]) == club && row["kind"] as? String == params["p_kind"] as? String
                && row["quote"] as? String == quote && abs(anchor(row) - to) < (quote == nil ? 0.01 : 2)
        }
        let id = text(known?["id"]) ?? UUID().uuidString.lowercased()
        let now = ShowcaseFixtures.ago(minutes: 0)
        if known == nil {
            store["passages", default: []].append([
                "id": id, "club_book_id": club, "kind": params["p_kind"] ?? "text", "quote": quote ?? NSNull(), "label": params["p_label"] ?? NSNull(),
                "from_percent": number(params["p_from"]) ?? to, "anchor_percent": to, "created_at": now, "reactions": [[String: String]](),
            ])
        }
        if let kind = params["p_reaction"] as? String { react(id, kind, on: true, store: &store) }
        if let body = params["p_comment"] as? String {
            _ = ShowcaseFixtures.apply(method: "POST", table: "comments", filters: [], body: [
                "club_book_id": club, "passage_id": id, "body": body, "anchor_percent": to, "anchor_label": params["p_label"] ?? NSNull(),
            ] as [String: Any], store: &store)
        }
        return id
    }

    private static func row(_ id: Any?, _ store: Store) -> [String: Any]? {
        guard let id = text(id) else { return nil }
        return store["passages"]?.first { text($0["id"]) == id }
    }

    private static let me = ShowcaseFixtures.s(ShowcaseFixtures.me)
    private static func text(_ value: Any?) -> String? { (value as? String)?.lowercased() }
    private static func number(_ value: Any?) -> Double? { (value as? NSNumber)?.doubleValue }
    private static func anchor(_ row: [String: Any]) -> Double { number(row["anchor_percent"]) ?? 0 }
}
#endif
