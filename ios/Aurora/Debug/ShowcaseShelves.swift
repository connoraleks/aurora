#if DEBUG
import Foundation

/// Shelves worth sharing in the sample library: Priya's "Rainy weekend reads" as a friend sees
/// it (Friends' Activity and the shelf's own page), and Sam's own shelves as their owner does.
/// What Sam does on them (a cheer, a reply, a suggestion taken back or answered, a note, a copy)
/// stays while the app runs, so the page shows it when it loads again.
extension ShowcaseFixtures {
    static let rainyShelf = id(951)
    static let rainyShelfName = "Rainy weekend reads"
    /// The shelf of Sam's with a suggestion waiting, cheers and a reply.
    static let cozyShelf = id(901)

    /// shelf_page, shelf_feed and what the page's buttons call.
    static func sharedShelves(_ name: String, params: [String: Any], store: inout [String: [[String: Any]]]) -> Any? {
        switch name {
        case "shelf_feed":
            // Activity gets the row and its covers, not the thread or the suggestions.
            var shelf = friendShelf(store: store)
            for key in ["replies", "suggestions", "can_answer", "copies"] { shelf[key] = nil }
            return [shelf]
        case "shelf_page":
            let shelf = (params["p_shelf"] as? String)?.lowercased()
            if shelf == s(rainyShelf) { return friendShelf(store: store) }
            return ownShelf(shelf, store: store) ?? NSNull()
        case "add_shelf_to_list":
            // The one book of Priya's shelf Sam doesn't have.
            guard libraryRow(tide, store: store) == nil else { return 0 }
            store["user_books", default: []].insert(entry(UUID(), book: tide, status: "want_to_read", format: nil, percent: 0, updated: 0), at: 0)
            return 1
        case "save_shelf_copy":
            // The same books in the same order, without Priya's notes. The one Sam doesn't have goes
            // onto Want to read with it.
            if libraryRow(tide, store: store) == nil {
                store["user_books", default: []].insert(entry(UUID(), book: tide, status: "want_to_read", format: nil, percent: 0, updated: 0), at: 0)
            }
            let copy = s(UUID())
            let links = rainyBooks.compactMap { pick in libraryRow(pick.book, store: store)?["id"] as? String }.enumerated().map { place, entryId -> [String: Any] in
                ["user_book_id": entryId, "added_at": ago(minutes: 0), "position": place]
            }
            store["collections", default: []].append([
                "id": copy, "user_id": s(me), "name": rainyShelfName, "description": "For when it pours and nobody expects you anywhere.",
                "position": store["collections"]?.count ?? 0, "created_at": ago(minutes: 0), "numbered": true, "books": links,
                "copied_from": ["owner": person(priya), "shelf": ["id": s(rainyShelf), "name": rainyShelfName]] as [String: Any],
            ])
            return copy
        case "decide_shelf_suggestion":
            let suggestion = (params["p_suggestion"] as? String)?.lowercased() ?? ""
            store["shelf_suggestions_decided", default: []].append(["id": suggestion])
            // A yes puts the book at the end of the shelf, with the friend's reason as its note.
            if params["p_add"] as? Bool == true, suggestion == s(cozySuggestion.id),
               let i = store["collections"]?.firstIndex(where: { $0["id"] as? String == s(cozyShelf) }) {
                if libraryRow(tide, store: store) == nil {
                    store["user_books", default: []].insert(entry(UUID(), book: tide, status: "want_to_read", format: nil, percent: 0, updated: 0), at: 0)
                }
                var held = store["collections"]![i]["books"] as? [[String: Any]] ?? []
                if let entryId = libraryRow(tide, store: store)?["id"] as? String {
                    held.append(["user_book_id": entryId, "added_at": ago(minutes: 0), "position": held.count, "note": cozySuggestion.note, "suggested_by": person(ana)])
                }
                store["collections"]![i]["books"] = held
            }
            return NSNull()
        case "reorder_collection_books":
            let shelf = (params["p_collection"] as? String)?.lowercased()
            let order = (params["p_entries"] as? [String] ?? []).map { $0.lowercased() }
            guard let i = store["collections"]?.firstIndex(where: { ($0["id"] as? String)?.lowercased() == shelf }) else { return NSNull() }
            let held = store["collections"]![i]["books"] as? [[String: Any]] ?? []
            let placed = order.compactMap { entryId in held.first { ($0["user_book_id"] as? String)?.lowercased() == entryId } }
            let rest = held.filter { link in !order.contains((link["user_book_id"] as? String ?? "").lowercased()) }
            store["collections"]![i]["books"] = (placed + rest).enumerated().map { place, link in link.merging(["position": place]) { $1 } }
            return NSNull()
        default:
            return nil
        }
    }

    /// What Sam writes on a shelf: replies, suggestions, cheers taken back, and a note on a book
    /// of Sam's own shelf. nil for every other write.
    static func shelfWrites(method: String, table: String, filters: [URLQueryItem], body: Any?, store: inout [String: [[String: Any]]]) -> [[String: Any]]? {
        func filter(_ name: String) -> String {
            (filters.first { $0.name == name }?.value ?? "").replacingOccurrences(of: "eq.", with: "").lowercased()
        }
        let row = (body as? [String: Any]) ?? (body as? [[String: Any]])?.first
        let shelf = (row?["collection_id"] as? String)?.lowercased() ?? filter("collection_id")
        switch (table, method) {
        case ("shelf_replies", "POST"):
            store["shelf_replies", default: []].append([
                "id": s(UUID()), "collection_id": shelf, "author": person(me), "body": row?["body"] as? String ?? "", "created_at": ago(minutes: 0),
            ])
            return []
        case ("shelf_replies", "DELETE"):
            store["shelf_replies_gone", default: []].append(["id": filter("id")])
            return [["id": filter("id")]]
        case ("shelf_suggestions", "POST"):
            let bookId = (row?["book_id"] as? String)?.lowercased() ?? ""
            let known = store["books"]?.first { ($0["id"] as? String)?.lowercased() == bookId } ?? [:]
            store["shelf_suggestions", default: []].append([
                "id": s(UUID()), "collection_id": shelf, "from": person(me), "book": book(lantern).merging(known) { _, its in its },
                "note": row?["note"] ?? NSNull(), "created_at": ago(minutes: 0),
            ])
            return []
        case ("shelf_suggestions", "DELETE"):
            store["shelf_suggestions_gone", default: []].append(["id": filter("id")])
            return [["id": filter("id")]]
        case ("cheers", "DELETE") where !shelf.isEmpty:
            let emoji = filter("emoji")
            store["cheers_given"]?.removeAll { ($0["collection_id"] as? String)?.lowercased() == shelf && $0["emoji"] as? String == emoji }
            return []
        case ("collection_books", "PATCH"):
            let copy = filter("user_book_id")
            guard let i = store["collections"]?.firstIndex(where: { ($0["id"] as? String)?.lowercased() == shelf }) else { return [] }
            var held = store["collections"]![i]["books"] as? [[String: Any]] ?? []
            guard let at = held.firstIndex(where: { ($0["user_book_id"] as? String)?.lowercased() == copy }) else { return [] }
            held[at].merge(row ?? [:]) { _, new in new }
            store["collections"]![i]["books"] = held
            return [["user_book_id": copy]]
        default:
            return nil
        }
    }

    /// A book put on one of Sam's shelves: new at the end, or back in the place it had.
    static func shelfLink(_ copy: String, row: [String: Any], position: Int) -> [String: Any] {
        let from = (row["suggested_by"] as? String)?.lowercased()
        return [
            "user_book_id": copy, "added_at": row["added_at"] ?? ago(minutes: 0), "position": row["position"] ?? position,
            "note": row["note"] ?? NSNull(), "suggested_by": from == s(ana) ? person(ana) as Any : NSNull(),
        ]
    }

    // MARK: The shelves

    /// Priya's shelf, in her order: the book, why it's there, and who suggested it.
    private static let rainyBooks: [(book: UUID, note: String?, from: UUID?)] = [
        (lantern, "Start here. The lamp is the best character.", nil),
        (pines, "Not at night. Trust me.", nil),
        (tide, "Quiet, salty and odd in the best way.", nil),
        (salt, "Leo was right about this one.", leo),
        (orchard, nil, nil),
    ]

    /// The book Sam suggested for Priya's shelf, still waiting for her answer.
    private static let rainySuggestion = (id: id(791), note: "Slow and warm, like the rest of these.")
    /// The book Ana thinks belongs on Sam's "Cozy winter".
    private static let cozySuggestion = (id: id(792), note: "All tea and fog. It belongs here.")

    private static func libraryRow(_ bookId: UUID, store: [String: [[String: Any]]]) -> [String: Any]? {
        store["user_books"]?.first { $0["user_id"] as? String == s(me) && ($0["book_id"] as? String)?.lowercased() == s(bookId) }
    }

    private static func friendShelf(store: [String: [[String: Any]]]) -> [String: Any] {
        let mine = rainyBooks.map { libraryRow($0.book, store: store) }
        let books = zip(rainyBooks, mine).map { pick, row -> [String: Any] in
            let standing: Any = row.map { ["status": $0["status"] as? String ?? "want_to_read", "percent": $0["progress_percent"] as? Double ?? 0] as Any } ?? NSNull()
            return [
                "entry_id": NSNull(), "book": book(pick.book), "note": pick.note.map { $0 as Any } ?? NSNull(),
                "suggested_by": pick.from.map { person($0) as Any } ?? NSNull(), "mine": standing,
            ]
        }
        let given = (store["cheers_given"] ?? []).filter { ($0["collection_id"] as? String)?.lowercased() == s(rainyShelf) }
        let cheers: [[String: Any]] = [["emoji": "fire", "from_user": s(ana)], ["emoji": "clap", "from_user": s(leo)]]
            + given.map { ["emoji": $0["emoji"] as? String ?? "clap", "from_user": s(me)] }
        let replies = thread(s(rainyShelf), said: [
            (781, leo, "Adding three of these to my list right now.", 60 * 4),
            (782, priya, "The Tidewater Almanac first, Leo.", 60 * 3),
        ], store: store)
        let gone = Set((store["shelf_suggestions_gone"] ?? []).compactMap { $0["id"] as? String })
        let waiting: [[String: Any]] = [[
            "id": s(rainySuggestion.id), "from": person(me), "book": book(ember), "note": rainySuggestion.note, "created_at": ago(minutes: 60 * 2),
        ]] + (store["shelf_suggestions"] ?? []).filter { $0["collection_id"] as? String == s(rainyShelf) }
        return [
            "id": s(rainyShelf), "name": rainyShelfName, "description": "For when it pours and nobody expects you anywhere.",
            "numbered": true, "visibility": "library", "shared_at": ago(minutes: 60 * 5), "owner": person(priya),
            "count": books.count, "my_read": mine.filter { $0?["status"] as? String == "finished" }.count,
            "missing": mine.filter { $0 == nil }.count, "books": books, "copied_from": NSNull(), "viewer": "friend",
            "cheers": cheers, "reply_count": replies.count, "last_reply": lastReply(replies), "replies": replies, "can_answer": true,
            "suggestions": waiting.filter { !gone.contains($0["id"] as? String ?? "") }, "copies": NSNull(),
        ]
    }

    /// One of Sam's own shelves, from the Library's rows, so a book added, moved or taken off
    /// there shows here too.
    private static func ownShelf(_ shelfId: String?, store: [String: [[String: Any]]]) -> [String: Any]? {
        guard let row = store["collections"]?.first(where: { ($0["id"] as? String)?.lowercased() == shelfId && $0["user_id"] as? String == s(me) }),
              let shelf = row["id"] as? String else { return nil }
        let links = (row["books"] as? [[String: Any]] ?? []).sorted { ($0["position"] as? Int ?? 0) < ($1["position"] as? Int ?? 0) }
        let books = links.compactMap { link -> [String: Any]? in
            let entryId = (link["user_book_id"] as? String)?.lowercased()
            guard let copy = store["user_books"]?.first(where: { ($0["id"] as? String)?.lowercased() == entryId }) else { return nil }
            return [
                "entry_id": entryId ?? "", "book": copy["book"] ?? NSNull(), "note": link["note"] ?? NSNull(),
                "suggested_by": link["suggested_by"] ?? NSNull(), "mine": NSNull(),
            ]
        }
        let cozy = shelf == s(cozyShelf)
        let replies = thread(shelf, said: cozy ? [(783, priya, "Stealing half of these for January.", 60 * 7)] : [], store: store)
        let decided = Set((store["shelf_suggestions_decided"] ?? []).compactMap { $0["id"] as? String })
        let waiting: [[String: Any]] = cozy && !decided.contains(s(cozySuggestion.id)) ? [[
            "id": s(cozySuggestion.id), "from": person(ana), "book": book(tide), "note": cozySuggestion.note, "created_at": ago(minutes: 60 * 26),
        ]] : []
        let cheers: [[String: Any]] = cozy ? [["emoji": "clap", "from_user": s(priya)], ["emoji": "party", "from_user": s(ana)]] : []
        return [
            "id": shelf, "name": row["name"] ?? "", "description": row["description"] ?? NSNull(),
            "numbered": row["numbered"] ?? false, "visibility": row["visibility"] ?? "library", "shared_at": row["shared_at"] ?? NSNull(),
            "owner": person(me), "count": books.count, "my_read": NSNull(), "missing": NSNull(), "books": books,
            "copied_from": row["copied_from"] ?? NSNull(), "viewer": "owner", "cheers": cheers, "reply_count": replies.count,
            "last_reply": lastReply(replies), "replies": replies, "can_answer": true, "suggestions": waiting,
            "copies": ["count": cozy ? 1 : 0, "latest_name": cozy ? "Leo Martins" as Any : NSNull()] as [String: Any],
        ]
    }

    /// A shelf's replies: the sample's, the ones Sam wrote since, less the ones taken down.
    private static func thread(_ shelfId: String, said: [(Int, UUID, String, Double)], store: [String: [[String: Any]]]) -> [[String: Any]] {
        let gone = Set((store["shelf_replies_gone"] ?? []).compactMap { $0["id"] as? String })
        let sample = said.map { n, who, words, minutes -> [String: Any] in
            ["id": s(id(n)), "author": person(who), "body": words, "created_at": ago(minutes: minutes)]
        }
        let written = (store["shelf_replies"] ?? []).filter { $0["collection_id"] as? String == shelfId }
        return (sample + written).filter { !gone.contains($0["id"] as? String ?? "") }
    }

    private static func lastReply(_ replies: [[String: Any]]) -> Any {
        guard let last = replies.last, let author = last["author"] as? [String: Any] else { return NSNull() }
        return [
            "author_id": author["id"] ?? NSNull(), "author_name": author["display_name"] ?? "A friend",
            "body": last["body"] ?? "", "created_at": last["created_at"] ?? NSNull(),
        ] as [String: Any]
    }
}
#endif
