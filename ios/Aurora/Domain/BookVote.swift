import Foundation

/// What a club's book vote says at each step, so everyone can tell where it is, who has had a
/// turn and what comes next. The website's is src/domain/book-vote.ts: same words.
enum BookVote {
    static let steps = ["Nominate", "Vote", "Winner"]

    static func step(_ status: String) -> Int {
        switch status {
        case "nominating": 0
        case "voting": 1
        default: 2
        }
    }

    struct Member: Equatable {
        let id: UUID
        let name: String
        let isAdmin: Bool
    }

    /// Named only when it's one or two: a longer list reads like a scolding.
    private static let named = 2

    /// Who in the club has nominated something themselves, and who hasn't. A book from the
    /// wishlists is the club's: nobody's turn.
    static func nominators(_ members: [Member], _ nominations: [Nomination]) -> (done: [Member], waiting: [Member]) {
        let ids = Set(nominations.filter { $0.fromOverlap != true }.compactMap(\.nominatedBy))
        return (members.filter { ids.contains($0.id) }, members.filter { !ids.contains($0.id) })
    }

    /// "2 of 3 have nominated. Waiting on Priya."
    static func nominatedLine(_ members: [Member], _ nominations: [Nomination], me: UUID?) -> String {
        let (done, waiting) = nominators(members, nominations)
        if waiting.isEmpty { return "Everyone has nominated." }
        if done.isEmpty { return "Nobody has nominated yet." }
        let line = "\(done.count) of \(members.count) \(done.count == 1 ? "has" : "have") nominated."
        if waiting.count > named { return line }
        return "\(line) Waiting on \(Words.listed(waiting.map { called($0, me: me) }))."
    }

    /// "Nobody has voted yet.", "1 of 3 has voted.", "Everyone has voted."
    static func votedLine(_ voted: Int, of members: Int) -> String {
        if voted <= 0 { return "Nobody has voted yet." }
        if voted >= members { return "Everyone has voted." }
        return "\(voted) of \(members) \(voted == 1 ? "has" : "have") voted."
    }

    /// Why a vote wasn't saved, by the database's code: it's for a book that's no longer there, or
    /// voting has closed or gone back to nominations.
    static func ballotError(_ code: String?) -> String {
        switch code {
        case "22023": "The books changed. Check the list, then vote again."
        case "42501": "Voting isn't open right now."
        default: "Couldn't save your vote. Try again."
        }
    }

    /// The ballot as it shows: the order this device kept, or else the one sent (or the list as
    /// it stands), without books that have left the round. A kept order whose books are all gone
    /// is no order at all. Books in neither show as "Not ranked".
    static func ballotOrder(kept: [UUID]?, sent: [UUID], books: [UUID]) -> [UUID] {
        if let kept {
            let here = kept.filter(books.contains)
            if kept.isEmpty || !here.isEmpty { return here }
        }
        return sent.filter(books.contains)
    }

    /// Under a ballot whose order was changed and not sent: it isn't lost, and it doesn't count yet.
    static func unsentLine(voted: Bool) -> String {
        "Not sent yet. This device keeps your order until you \(voted ? "update" : "cast") your vote."
    }

    /// Orders not sent yet, by round and reader, so that leaving the page doesn't lose them.
    struct KeptOrders {
        var defaults = UserDefaults.standard

        private func key(_ round: UUID, _ reader: UUID?) -> String { "ballot.\(round.uuidString).\(reader?.uuidString ?? "")" }

        func order(round: UUID, reader: UUID?) -> [UUID]? {
            defaults.stringArray(forKey: key(round, reader))?.compactMap(UUID.init)
        }

        func keep(_ order: [UUID]?, round: UUID, reader: UUID?) {
            if let order {
                defaults.set(order.map(\.uuidString), forKey: key(round, reader))
            } else {
                defaults.removeObject(forKey: key(round, reader))
            }
        }
    }

    /// What to do while nominations are open, and who moves the vote on.
    static func nominatingHelp(perMember: Int, _ members: [Member], me: UUID?) -> String {
        let admins = members.filter(\.isAdmin)
        let who = admins.count > named || admins.isEmpty ? "an admin" : Words.listed(admins.map { Words.firstName($0.name) }, "or")
        let next = admins.contains { $0.id == me } ? "Open voting when everyone's had a turn." : "Voting starts when \(who) opens it."
        return "Suggest up to \(Words.counted(perMember, "book")). \(next)"
    }

    static let votingHelp = "Put your favorite first. You can change your vote until voting closes."

    /// Before voting opens: what's in it, who hasn't had a turn, and that it can be undone.
    static func openVoting(_ members: [Member], _ nominations: [Nomination], me: UUID?) -> (question: String, detail: String) {
        let waiting = nominators(members, nominations).waiting
        let missing: String
        if waiting.isEmpty {
            missing = ""
        } else if waiting.count > named {
            missing = "\(waiting.count) people haven't nominated yet. "
        } else {
            let one = waiting.count == 1 && waiting[0].id != me
            missing = "\(sentenceStart(Words.listed(waiting.map { called($0, me: me) }))) \(one ? "hasn't" : "haven't") nominated yet. "
        }
        return (
            nominations.count == 1 ? "Open voting on this one book?" : "Open voting on these \(nominations.count) books?",
            "\(missing)Nobody can add books while voting is open, but you can go back to nominations."
        )
    }

    /// Before going back: the books stay, the votes don't.
    static let backQuestion = "Go back to nominations?"
    static func backDetail(voted: Int) -> String {
        let votes = voted <= 0 ? "" : voted == 1
            ? " The 1 vote so far is cleared, since the books can change."
            : " The \(voted) votes so far are cleared, since the books can change."
        return "The books stay, and everyone can add more.\(votes)"
    }

    /// "3 people voted. It's in the club's Up next." `place` is where the winner is in the club's books.
    static func winnerLine(ballots: Int, nominations: Int, place: String?) -> String {
        let how = ballots > 0 ? "\(ballots) \(ballots == 1 ? "person" : "people") voted."
            : nominations == 1 ? "Chosen without a vote." : "Closed before anyone voted."
        let went = place == "current" ? " The club is reading it now." : place == "upcoming" ? " It's in the club's Up next." : ""
        return how + went
    }

    /// For a week the winner leads the page; after that it's below, as the last round.
    static func justClosed(_ closedAt: String?, now: Date = Date()) -> Bool {
        guard let closed = closedAt.flatMap(Timestamp.date) else { return false }
        return now.timeIntervalSince(closed) < 7 * 86400
    }

    private static func called(_ member: Member, me: UUID?) -> String { member.id == me ? "you" : Words.firstName(member.name) }
    private static func sentenceStart(_ s: String) -> String { s.prefix(1).uppercased() + s.dropFirst() }
}
