import SwiftUI

/// Friend taps that are still on their way to the server. The lists show them at once (a
/// request you accepted joins your friends, one you declined or canceled leaves, someone you
/// added reads "Requested") and the server's answer follows; a tap that fails is taken back
/// by ending it. Kept as "what the server last said, plus the taps in flight" instead of
/// editing the lists in place, so two quick taps can't put back each other's stale copy.
struct FriendTaps {
    enum Tap: Equatable {
        /// Accept the request with this friendship id.
        case accept(UUID)
        /// Decline or cancel: the friendship with this id goes away.
        case remove(UUID)
        /// Ask this person to be friends.
        case request(UUID)
    }

    /// Stands in for the friendship of a request the server hasn't answered yet.
    static let unsent = UUID(uuidString: "00000000-0000-0000-0000-000000000000")!

    private var inFlight: [Int: Tap] = [:]
    private var order: [Int] = []
    private var nextKey = 0

    var isEmpty: Bool { order.isEmpty }

    /// Starts showing a tap. Hand the key back to `end` once the server has answered.
    mutating func begin(_ tap: Tap) -> Int {
        nextKey += 1
        inFlight[nextKey] = tap
        order.append(nextKey)
        return nextKey
    }

    mutating func end(_ key: Int) {
        inFlight[key] = nil
        order.removeAll { $0 == key }
    }

    /// The friend lists with the taps in flight already counted.
    func shown(_ overview: FriendsOverview) -> FriendsOverview {
        var next = overview
        for key in order {
            switch inFlight[key] {
            case .accept(let id)?:
                if let i = next.incoming.firstIndex(where: { $0.friendshipId == id }) {
                    next.friends.append(next.incoming.remove(at: i))
                }
            case .remove(let id)?:
                next.friends.removeAll { $0.friendshipId == id }
                next.incoming.removeAll { $0.friendshipId == id }
                next.outgoing.removeAll { $0.friendshipId == id }
            case .request?, nil:
                break
            }
        }
        return next
    }

    /// Whether a request to this person is on its way.
    func isRequesting(_ personId: UUID) -> Bool {
        inFlight.values.contains(.request(personId))
    }

    /// One person's friendship (their profile) with the taps in flight already counted.
    func shown(_ friendship: PersonPage.Friendship?, of personId: UUID) -> PersonPage.Friendship? {
        var next = friendship
        for key in order {
            switch inFlight[key] {
            case .accept(let id)?:
                if let f = next, f.id == id { next = .init(id: id, status: "accepted", incoming: f.incoming) }
            case .remove(let id)?:
                if next?.id == id { next = nil }
            case .request(let id)?:
                if next == nil, id == personId { next = .init(id: Self.unsent, status: "pending", incoming: false) }
            case nil:
                break
            }
        }
        return next
    }

    /// Shows a tap at once, settling into place, and hands back its key.
    @MainActor
    static func show(_ tap: Tap, in taps: inout FriendTaps) -> Int {
        var key = 0
        Motion.run { key = taps.begin(tap) }
        return key
    }

    /// Lets a tap go once the server has answered (or refused), settling into place.
    @MainActor
    static func settle(_ key: Int, in taps: inout FriendTaps) {
        Motion.run { taps.end(key) }
    }
}
