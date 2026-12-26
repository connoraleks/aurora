import Foundation

/// Passages: a spot in a club's book that members commented on or reacted to, from this reader,
/// the audiobook player or the discussion page. The database keeps the spoiler rule
/// (20270325000600_passages.sql); this words and arranges what it returns. Mirrors
/// src/domain/passages.ts.
struct Passage: Decodable, Identifiable, Hashable {
    let id: UUID
    /// "text", "pages", "chapter" or "audio".
    let kind: String
    /// The words picked, for a `text` passage.
    let quote: String?
    /// The chapter it is in (or that it is).
    let label: String?
    let fromPercent: Double
    /// Where it ends: nobody sees anything on it before they have read this far.
    let anchorPercent: Double
    let createdAt: String
    let commentCount: Int
    var reactions: [Tally]

    struct Tally: Decodable, Hashable, Identifiable {
        let kind: String
        var count: Int
        var mine: Bool
        var id: String { kind }
    }

    enum CodingKeys: String, CodingKey {
        case id, kind, quote, label, reactions
        case fromPercent = "from_percent"
        case anchorPercent = "anchor_percent"
        case createdAt = "created_at"
        case commentCount = "comment_count"
    }

    /// The same passage with your reaction given or taken back, for showing it before it's saved.
    func reacting(_ kind: String, on: Bool) -> Passage {
        var next = self
        if let i = next.reactions.firstIndex(where: { $0.kind == kind }) {
            guard next.reactions[i].mine != on else { return self }
            next.reactions[i].mine = on
            next.reactions[i].count += on ? 1 : -1
            if next.reactions[i].count <= 0 { next.reactions.remove(at: i) }
        } else if on {
            next.reactions.append(Tally(kind: kind, count: 1, mine: true))
        }
        return next
    }

    var reactionCount: Int { reactions.reduce(0) { $0 + $1.count } }
}

/// What club_passages() returns: the marks the viewer has reached, and where the next one waits.
struct ClubPassages: Decodable {
    let passages: [Passage]
    let next: Double?

    static let empty = ClubPassages(passages: [], next: nil)
}

/// What passage_thread() returns: one passage and what was said about it.
struct PassageThread: Decodable {
    var passage: Passage
    var comments: [DiscussionComment]
}

/// The emoji people can leave on a passage.
struct PassageReaction: Identifiable, Hashable {
    let kind: String
    let emoji: String
    let label: String
    var id: String { kind }

    /// The kinds the database accepts (passage_reactions_kind), in display order.
    static let all = [
        PassageReaction(kind: "love", emoji: "❤️", label: "Love"),
        PassageReaction(kind: "laugh", emoji: "😂", label: "Funny"),
        PassageReaction(kind: "wow", emoji: "😮", label: "Wow"),
        PassageReaction(kind: "sad", emoji: "😢", label: "Sad"),
        PassageReaction(kind: "fire", emoji: "🔥", label: "Fire"),
        PassageReaction(kind: "hmm", emoji: "🤔", label: "Hmm"),
        PassageReaction(kind: "cry", emoji: "😭", label: "Sobbing"),
        PassageReaction(kind: "angry", emoji: "😡", label: "Angry"),
        PassageReaction(kind: "scared", emoji: "😱", label: "Scared"),
        PassageReaction(kind: "clap", emoji: "👏", label: "Applause"),
        PassageReaction(kind: "heart_eyes", emoji: "😍", label: "Adore"),
        PassageReaction(kind: "skull", emoji: "💀", label: "Dead"),
        PassageReaction(kind: "eyes", emoji: "👀", label: "Eyes"),
        PassageReaction(kind: "broken", emoji: "💔", label: "Heartbroken"),
        PassageReaction(kind: "party", emoji: "🎉", label: "Celebrate"),
        PassageReaction(kind: "sparkle", emoji: "✨", label: "Beautiful"),
        PassageReaction(kind: "agree", emoji: "💯", label: "Agree"),
    ]

    /// The ones beside a selection; the rest are behind its plus.
    static let panel = Array(all.prefix(6))

    /// Nil for one a newer version added.
    static func of(_ kind: String) -> PassageReaction? { all.first { $0.kind == kind } }
}

/// Where a comment goes: a passage to mark, or (`book`) the discussion itself at a percent.
struct PassageSpot: Equatable {
    enum Kind: String { case text, pages, chapter, audio, book }
    var kind: Kind
    var from: Double
    var to: Double
    /// The chapter it is in.
    var label: String?
    /// The words, for `text`.
    var quote: String?
}

/// One entry of the discussion: a passage with the threads about it, or a thread on its own.
struct DiscussionItem: Identifiable {
    let passage: Passage?
    let threads: [CommentThread]
    var id: UUID { passage?.id ?? threads[0].id }
}

/// One line of the "About" menu. `spot` is nil when it needs more from the writer.
struct AboutChoice: Equatable, Identifiable {
    let key: String
    let label: String
    let spot: PassageSpot?
    var id: String { key }
}

enum Passages {
    /// The most of a passage's words the database keeps. A longer pick is kept without its words.
    static let maxQuote = 1000

    /// "Page 112", "Pages 108 to 109", in the viewer's own copy (`totalPages`), else a percent.
    static func pagesText(from: Double, to: Double, totalPages: Int?) -> String {
        guard let totalPages, totalPages > 0 else { return Percent.text(to) }
        let last = max(1, page(at: to, of: totalPages))
        let first = min(last, page(at: from, of: totalPages) + 1)
        return first == last ? "Page \(last)" : "Pages \(first) to \(last)"
    }

    /// Nearest page, halves up, as `Math.round` does on the website.
    private static func page(at percent: Double, of totalPages: Int) -> Int {
        Int((percent / 100 * Double(totalPages) + 0.5).rounded(.down))
    }

    /// What a passage with no words to quote is about.
    static func place(_ p: Passage, totalPages: Int?) -> String {
        if p.kind == "chapter", let label = p.label { return label }
        if p.kind == "audio" { return "Heard at \(Percent.text(p.anchorPercent))" }
        return pagesText(from: p.fromPercent, to: p.anchorPercent, totalPages: totalPages)
    }

    /// The discussion in book order, with the threads about one passage kept together under it.
    static func arrange(_ threads: [CommentThread], _ passages: [Passage]) -> [DiscussionItem] {
        var about: [UUID: [CommentThread]] = Dictionary(passages.map { ($0.id, []) }, uniquingKeysWith: { a, _ in a })
        var items: [(at: Double, since: String, item: DiscussionItem)] = []
        for t in threads {
            if let id = t.comment.passageId, about[id] != nil {
                about[id]?.append(t)
            } else {
                items.append((t.comment.anchorPercent, t.comment.createdAt, DiscussionItem(passage: nil, threads: [t])))
            }
        }
        for p in passages {
            let group = (about[p.id] ?? []).sorted { $0.comment.createdAt < $1.comment.createdAt }
            // A passage whose only comment was deleted has nothing to show.
            guard !group.isEmpty || !p.reactions.isEmpty else { continue }
            items.append((p.anchorPercent, p.createdAt, DiscussionItem(passage: p, threads: group)))
        }
        return items.sorted { a, b in a.at != b.at ? a.at < b.at : a.since < b.since }.map(\.item)
    }

    /// The comment a reply is sent to, so its writer hears about it: the one picked with Reply, or
    /// the first when none was or it's gone since. Nil makes it the first comment itself.
    static func answered(picked: UUID?, among comments: [DiscussionComment]) -> UUID? {
        comments.first { $0.id == picked }?.id ?? comments.first?.id
    }

    // MARK: What a new comment is about

    /// The chapter a place is in, among those given (the ones the reader has reached).
    static func chapterLabel(_ chapters: [Chapters.Chapter], at percent: Double) -> String? {
        guard let chapter = Chapters.chapter(at: percent, in: chapters), percent <= chapter.endPercent else { return nil }
        return chapter.title
    }

    /// Pages of the writer's copy as a spot. The end is where the page's own log would put you.
    static func pagesSpot(_ first: Int, _ last: Int, totalPages: Int, chapters: [Chapters.Chapter]) -> PassageSpot {
        func percent(_ page: Int) -> Double { Chapters.clamp(Double(page) / Double(max(1, totalPages)) * 100) }
        let to = percent(max(first, last))
        return PassageSpot(kind: .pages, from: percent(min(first, last) - 1), to: to, label: chapterLabel(chapters, at: to))
    }

    static func percentSpot(_ percent: Double, chapters: [Chapters.Chapter]) -> PassageSpot {
        if percent <= 0 || percent >= 100 { return PassageSpot(kind: .book, from: percent, to: percent) }
        return PassageSpot(kind: .pages, from: percent, to: percent, label: chapterLabel(chapters, at: percent))
    }

    /// What a new comment can be about: where the writer is (first, and picked to start with),
    /// pages they name, or a chapter they have reached, latest first.
    static func aboutChoices(_ chapters: [Chapters.Chapter], viewerPercent: Double, totalPages: Int?) -> [AboutChoice] {
        let page = totalPages.map { Self.page(at: viewerPercent, of: $0) } ?? 0
        let here: AboutChoice
        if viewerPercent >= 100 {
            here = AboutChoice(key: "here", label: "The whole book", spot: percentSpot(100, chapters: chapters))
        } else if viewerPercent <= 0 {
            here = AboutChoice(key: "here", label: "The start", spot: percentSpot(0, chapters: chapters))
        } else if page > 0, let totalPages {
            var spot = pagesSpot(page, page, totalPages: totalPages, chapters: chapters)
            spot.to = max(viewerPercent, spot.to)
            here = AboutChoice(key: "here", label: "Page \(page), where I am", spot: spot)
        } else {
            here = AboutChoice(key: "here", label: "\(Percent.text(viewerPercent)), where I am", spot: percentSpot(viewerPercent, chapters: chapters))
        }
        let named = totalPages ?? 0 > 0
            ? AboutChoice(key: "pages", label: "A page or pages", spot: nil)
            : AboutChoice(key: "percent", label: "Another place", spot: nil)
        return [here, named] + chapters.filter { $0.startPercent <= viewerPercent }.reversed().map {
            AboutChoice(key: "chapter-\($0.index)", label: $0.title,
                        spot: PassageSpot(kind: .chapter, from: $0.startPercent, to: $0.endPercent, label: $0.title))
        }
    }

    /// When clubmates get to read it. Rounded up, so by the time their app says 41% it has opened.
    static func opensText(_ spot: PassageSpot) -> String {
        if spot.to <= 0 { return "Everyone in the club can read this." }
        if spot.kind == .text { return "Opens for each person once they've read this sentence." }
        if spot.kind == .audio { return "Opens for each person at \(Percent.reach(spot.to))%, in their book or their audio." }
        if spot.to >= 100 { return "Opens for each person once they finish the book." }
        if spot.kind == .chapter { return "Opens for each person once they finish this chapter." }
        return "Opens for each person at \(Percent.reach(spot.to))%."
    }

    /// A place to two decimals, never rounded down: what the reader saves and asks with is at or
    /// past the words, so nothing opens before them.
    static func up(_ percent: Double) -> Double {
        guard percent.isFinite else { return 0 }
        return min(100, max(0, (percent * 100 - 0.000_1).rounded(.up) / 100))
    }

    /// "2h", "3d", for a comment beside its writer's name.
    static func ago(_ created: Date, now: Date = Date()) -> String {
        let minutes = Int(max(0, now.timeIntervalSince(created)) / 60)
        if minutes < 1 { return "now" }
        if minutes < 60 { return "\(minutes)m" }
        if minutes < 60 * 24 { return "\(minutes / 60)h" }
        let days = minutes / (60 * 24)
        return days < 7 ? "\(days)d" : "\(days / 7)w"
    }
}

/// How clubmates' marks show in the reader and the player, on this device.
struct ClubMarkPrefs: Equatable {
    /// Off, they stay in the discussion only.
    var show = true
    /// Off, only comments are marked.
    var reactions = true
    /// Marks appear once you finish the chapter.
    var waitForChapter = false

    static let showKey = "clubMarks.show"
    static let reactionsKey = "clubMarks.reactions"
    static let waitKey = "clubMarks.waitForChapter"
    /// The club last written to, so a reader in two clubs picks once.
    static let clubKey = "clubMarks.club"

    static func load(_ defaults: UserDefaults = .standard) -> ClubMarkPrefs {
        func flag(_ key: String, _ normally: Bool) -> Bool { defaults.object(forKey: key) as? Bool ?? normally }
        return ClubMarkPrefs(show: flag(showKey, true), reactions: flag(reactionsKey, true), waitForChapter: flag(waitKey, false))
    }

    /// Whether a passage is marked on the page. `chapterEnd` is where its chapter ends in this
    /// copy; `reached` how far the reader has read.
    func marks(_ p: Passage, chapterEnd: Double, reached: Double) -> Bool {
        guard show, p.commentCount > 0 || (reactions && p.reactionCount > 0) else { return false }
        return !waitForChapter || reached >= chapterEnd
    }
}

/// The small chip beside a marked spot: a bubble and how many comments, or the emoji most
/// people picked and how many reactions.
struct ClubMarkChip: Equatable {
    /// Nil draws the comment bubble.
    let emoji: String?
    let count: Int
    let spoken: String

    init?(_ p: Passage, showsReactions: Bool) {
        if p.commentCount > 0 {
            emoji = nil
            count = p.commentCount
            spoken = count == 1 ? "1 club comment" : "\(count) club comments"
        } else if showsReactions, let top = p.reactions.filter({ PassageReaction.of($0.kind) != nil }).max(by: { $0.count < $1.count }) {
            emoji = PassageReaction.of(top.kind)?.emoji
            count = p.reactionCount
            spoken = count == 1 ? "1 club reaction" : "\(count) club reactions"
        } else {
            return nil
        }
    }
}
