import Foundation

/// Arrange Home: the cards a reader can put in their own order or switch off
/// (user_settings.home_order and home_hidden). The greeting, New for you and the first-day
/// cards aren't on the list; Home places them around the cards (see `lead`). Mirrors
/// src/domain/home-arrangement.ts (a test there keeps the two in step).
enum HomeCard: String, CaseIterable, Identifiable, Hashable {
    // Every card, in the usual order: the book you're in comes first.
    case current, league, friends, week, also, clubs, next

    var id: String { rawValue }

    var label: String {
        switch self {
        case .league: "Last week's league"
        case .friends: "Reading now"
        case .current: "Continue reading"
        case .week: "This week"
        case .also: "Also reading"
        case .clubs: "Your clubs"
        case .next: "Up next"
        }
    }

    var hint: String {
        switch self {
        case .league: "How your friends' league ended, on Mondays"
        case .friends: "Friends who are reading right now"
        case .current: "The book you're in, ready to pick up"
        case .week: "Your streak, the week's reading and your goal"
        case .also: "The other books you have on the go"
        case .clubs: "Your clubs and what they're reading"
        case .next: "The next books on your list"
        }
    }

    /// Cards that run the full width of Home; the others sit two to a row when there's room.
    var isWide: Bool { self == .league || self == .friends || self == .next }

    /// The short strips (the league, friends reading now); the first-day cards come right after them.
    var isStrip: Bool { self == .league || self == .friends }
}

struct HomeArrangement: Equatable {
    /// Every card, in the reader's order.
    var order: [HomeCard] = HomeCard.allCases
    var hidden: [HomeCard] = []

    /// Home as it comes: the usual order, nothing hidden.
    static let usual = HomeArrangement()

    init() {}

    /// Home's arrangement from what's stored: the reader's order, with any card they never
    /// placed (a Home that was never arranged, or a card added since) right after the card it
    /// usually follows. The usual first card has nothing to follow and goes last, which keeps
    /// the reader's own first card first.
    init(order: [String], hidden: [String]) {
        var placed = Self.keys(order)
        for (i, card) in HomeCard.allCases.enumerated() where !placed.contains(card) {
            // By now every card before this one in the usual order is placed.
            if i == 0 {
                placed.append(card)
            } else if let before = placed.firstIndex(of: HomeCard.allCases[i - 1]) {
                placed.insert(card, at: before + 1)
            } else {
                placed.append(card)
            }
        }
        self.order = placed
        self.hidden = Self.keys(hidden)
    }

    /// Known cards, one of each, in the order given.
    private static func keys(_ raw: [String]) -> [HomeCard] {
        var out: [HomeCard] = []
        for key in raw {
            if let card = HomeCard(rawValue: key), !out.contains(card) { out.append(card) }
        }
        return out
    }

    func isHidden(_ card: HomeCard) -> Bool { hidden.contains(card) }

    /// True while the cards are in the usual order (some may be hidden).
    var isUsualOrder: Bool { order == HomeCard.allCases }

    /// The cards Home shows, top to bottom.
    var shown: [HomeCard] { order.filter { !hidden.contains($0) } }

    /// What to store: nothing when Home is in the usual order with nothing hidden.
    var stored: (order: [String], hidden: [String]) {
        ((isUsualOrder ? [] : order).map(\.rawValue), order.filter { hidden.contains($0) }.map(\.rawValue))
    }

    /// How many of the cards at the top are short strips (the league, friends reading now).
    static func stripCount(_ cards: [HomeCard]) -> Int {
        cards.firstIndex { !$0.isStrip } ?? cards.count
    }

    /// Home with the book first: what goes around Continue reading.
    struct Lead: Equatable {
        /// The short strips that come straight after Continue reading.
        var strips: [HomeCard]
        /// The card that sits beside the book where two fit side by side (usually This week).
        var side: HomeCard?
        /// Every card after those, in order.
        var rest: [HomeCard]

        /// Everything after the book and its strips, the card beside it first.
        var afterBook: [HomeCard] { (side.map { [$0] } ?? []) + rest }
    }

    /// When Continue reading is the first card showing, it sits right under the greeting, ahead
    /// of the news (cheers, New for you). The short strips that follow it go under the news,
    /// and the next card that isn't full width sits beside the lot where two cards fit. Nil
    /// when the reader put another card first: then the news stay under the greeting.
    static func lead(_ cards: [HomeCard]) -> Lead? {
        guard cards.first == .current else { return nil }
        let after = Array(cards.dropFirst())
        let strips = stripCount(after)
        let next = after.count > strips ? after[strips] : nil
        let side = next.flatMap { $0.isWide ? nil : $0 }
        return Lead(strips: Array(after.prefix(strips)), side: side,
                    rest: Array(after.dropFirst(strips + (side == nil ? 0 : 1))))
    }

    /// Home's rows where two cards fit side by side: a full-width card has its own row, the
    /// others pair up in order, and one left without a partner takes the whole row.
    static func rows(_ cards: [HomeCard]) -> [[HomeCard]] {
        var rows: [[HomeCard]] = []
        var waiting: HomeCard?
        for card in cards {
            if card.isWide {
                if let lone = waiting { rows.append([lone]) }
                waiting = nil
                rows.append([card])
            } else if let first = waiting {
                rows.append([first, card])
                waiting = nil
            } else {
                waiting = card
            }
        }
        if let lone = waiting { rows.append([lone]) }
        return rows
    }

    // MARK: - Remembered on the device

    /// Where Home keeps the last arrangement it loaded, so it opens in your order straight
    /// away ("clubs,current,…|league,also"; empty for the usual Home).
    static let storageKey = "home.arrangement"

    var cached: String {
        let (order, hidden) = stored
        if order.isEmpty && hidden.isEmpty { return "" }
        return order.joined(separator: ",") + "|" + hidden.joined(separator: ",")
    }

    init(cached: String) {
        let halves = cached.split(separator: "|", maxSplits: 1, omittingEmptySubsequences: false)
        let list = { (i: Int) -> [String] in
            halves.count > i ? halves[i].split(separator: ",").map(String.init) : []
        }
        self.init(order: list(0), hidden: list(1))
    }
}
