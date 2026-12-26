@testable import Aurora
import XCTest

/// Comments and reactions on a spot in the book: same cases as src/domain/passages.test.ts,
/// and what only the reader needs.
final class PassagesTests: XCTestCase {
    private let chapters: [Chapters.Chapter] = [
        .init(index: 0, title: "1. The Lamp", startPercent: 0, endPercent: 20),
        .init(index: 1, title: "2. The Glass", startPercent: 20, endPercent: 40),
        .init(index: 2, title: "3. Weather", startPercent: 40, endPercent: 55),
    ]

    private func passage(_ anchor: Double, kind: String = "text", label: String? = "3. Weather", from: Double? = nil, comments: Int = 0,
                         reactions: [Passage.Tally] = [.init(kind: "wow", count: 1, mine: false)]) -> Passage {
        Passage(id: UUID(), kind: kind, quote: kind == "text" ? "The quiet was worse than the noise." : nil, label: label, fromPercent: from ?? anchor,
                anchorPercent: anchor, createdAt: "2026-12-25T00:00:00Z", commentCount: comments, reactions: reactions)
    }

    private func comment(_ anchor: Double, _ at: String, id: UUID = UUID(), parent: UUID? = nil, passage: UUID? = nil, deleted: Bool = false) -> DiscussionComment {
        DiscussionComment(
            id: id, parentId: parent, authorId: UUID(), body: "text", anchorPercent: anchor, anchorLabel: nil,
            createdAt: at, editedAt: nil, deletedAt: deleted ? at : nil, hiddenAt: nil, author: nil, passageId: passage
        )
    }

    // MARK: What a passage is called

    func testPagesAreCountedInTheViewersOwnCopy() {
        let one = Passages.pagesSpot(112, 112, totalPages: 270, chapters: [])
        XCTAssertEqual(Passages.pagesText(from: one.from, to: one.to, totalPages: 270), "Page 112")
        XCTAssertEqual(Passages.pagesText(from: one.from, to: one.to, totalPages: 540), "Pages 223 to 224")
        XCTAssertEqual(Passages.pagesText(from: one.from, to: one.to, totalPages: nil), "41%")
        let two = Passages.pagesSpot(109, 108, totalPages: 270, chapters: [])
        XCTAssertEqual(Passages.pagesText(from: two.from, to: two.to, totalPages: 270), "Pages 108 to 109")
        XCTAssertEqual(Passages.pagesText(from: 41.2, to: 41.2, totalPages: 270), "Page 111")
        XCTAssertEqual(Passages.pagesText(from: 0, to: 0.1, totalPages: 270), "Page 1")
    }

    func testAChapterIsItsTitleAndAudioItsPercent() {
        XCTAssertEqual(Passages.place(passage(41.3, kind: "chapter", from: 40), totalPages: 270), "3. Weather")
        XCTAssertEqual(Passages.place(passage(41.3, kind: "chapter", label: nil, from: 40), totalPages: nil), "41%")
        XCTAssertEqual(Passages.place(passage(41.3, kind: "audio", from: 40), totalPages: 270), "Heard at 41%")
    }

    // MARK: The discussion

    /// The parent is who hears about it, so Reply on the second comment must not reach the first's writer.
    func testAReplyGoesToTheCommentPicked() {
        let first = comment(41, "2026-12-25T00:00:01Z"), second = comment(41, "2026-12-25T00:00:02Z", parent: first.id)
        XCTAssertEqual(Passages.answered(picked: second.id, among: [first, second]), second.id)
        XCTAssertEqual(Passages.answered(picked: nil, among: [first, second]), first.id)
        XCTAssertEqual(Passages.answered(picked: UUID(), among: [first, second]), first.id, "the one picked was deleted")
        XCTAssertNil(Passages.answered(picked: nil, among: []))
    }

    func testThreadsAboutAPassageStayTogetherInBookOrder() {
        let p0 = passage(30), p1 = passage(41)
        let early = UUID(), b = UUID(), a = UUID(), late = UUID()
        let threads = CommentThread.build([
            comment(10, "2026-12-25T00:00:05Z", id: early),
            comment(41, "2026-12-25T00:00:01Z", id: b, passage: p1.id),
            comment(44, "2026-12-25T00:00:02Z", id: a, passage: p1.id),
            comment(41, "2026-12-25T00:00:03Z", parent: b, passage: p1.id),
            comment(60, "2026-12-25T00:00:04Z", id: late),
        ])
        let items = Passages.arrange(threads, [p1, p0])
        XCTAssertEqual(items.map(\.passage?.id), [nil, p0.id, p1.id, nil])
        XCTAssertEqual(items.map { $0.threads.map(\.id) }, [[early], [], [b, a], [late]])
        XCTAssertEqual(items[2].threads[0].replies.count, 1)
    }

    func testAPassageWithNothingLeftIsDropped() {
        let empty = passage(42, reactions: [])
        let threads = CommentThread.build([
            comment(41, "2026-12-25T00:00:01Z", passage: UUID()),
            comment(42, "2026-12-25T00:00:02Z", passage: empty.id, deleted: true),
        ])
        XCTAssertEqual(Passages.arrange(threads, [empty]).map(\.passage?.id), [nil])
    }

    // MARK: What a new comment is about

    func testStartsWhereTheWriterIsThenPagesThenChaptersReached() {
        let choices = Passages.aboutChoices(chapters, viewerPercent: 41.48, totalPages: 270)
        XCTAssertEqual(choices.map(\.label), ["Page 112, where I am", "A page or pages", "3. Weather", "2. The Glass", "1. The Lamp"])
        XCTAssertEqual(choices[0].spot, PassageSpot(kind: .pages, from: 41.11, to: 41.48, label: "3. Weather"))
        XCTAssertEqual(choices[2].spot, PassageSpot(kind: .chapter, from: 40, to: 55, label: "3. Weather"))
    }

    func testIsNeverLockedBeforeTheWritersOwnPlace() {
        XCTAssertEqual(Passages.aboutChoices([], viewerPercent: 41.6, totalPages: 100)[0].label, "Page 42, where I am")
        let spot = Passages.aboutChoices([], viewerPercent: 41.4, totalPages: 100)[0].spot
        XCTAssertEqual(spot?.from, 40)
        XCTAssertEqual(spot?.to, 41.4)
    }

    func testPercentsWithoutAPageCountAndTheWholeBookAtEitherEnd() {
        XCTAssertEqual(Passages.aboutChoices([], viewerPercent: 41.48, totalPages: nil).map(\.label), ["41%, where I am", "Another place"])
        XCTAssertEqual(Passages.aboutChoices([], viewerPercent: 0, totalPages: 270)[0].label, "The start")
        XCTAssertEqual(Passages.aboutChoices([], viewerPercent: 0, totalPages: 270)[0].spot?.kind, .book)
        XCTAssertEqual(Passages.aboutChoices(chapters, viewerPercent: 100, totalPages: 270)[0].label, "The whole book")
        XCTAssertNil(Passages.percentSpot(80, chapters: chapters).label)
        XCTAssertEqual(Passages.percentSpot(50, chapters: chapters).label, "3. Weather")
    }

    func testSaysWhenItOpens() {
        func opens(_ kind: PassageSpot.Kind, _ to: Double) -> String { Passages.opensText(PassageSpot(kind: kind, from: 0, to: to)) }
        XCTAssertEqual(opens(.pages, 41.01), "Opens for each person at 42%.")
        XCTAssertEqual(opens(.chapter, 55), "Opens for each person once they finish this chapter.")
        XCTAssertEqual(opens(.book, 0), "Everyone in the club can read this.")
        XCTAssertEqual(opens(.book, 100), "Opens for each person once they finish the book.")
        XCTAssertEqual(opens(.text, 41.2), "Opens for each person once they've read this sentence.")
        XCTAssertEqual(opens(.audio, 40.6), "Opens for each person at 41%, in their book or their audio.")
    }

    /// Rounded down, a passage would open a word before it ends.
    func testPlacesAreNeverRoundedDown() {
        XCTAssertEqual(Passages.up(41.2301), 41.24)
        XCTAssertEqual(Passages.up(41.23), 41.23)
        XCTAssertEqual(Passages.up(99.999), 100)
        XCTAssertEqual(Passages.up(-1), 0)
        XCTAssertEqual(Passages.up(.nan), 0)
    }

    // MARK: Reactions

    func testEveryReactionIsKnownOnce() {
        XCTAssertEqual(Set(PassageReaction.all.map(\.emoji)).count, PassageReaction.all.count)
        XCTAssertEqual(PassageReaction.panel.map(\.emoji), ["❤️", "😂", "😮", "😢", "🔥", "🤔"])
        XCTAssertNil(PassageReaction.of("newer"))
    }

    func testReactingShowsAtOnce() {
        let start = passage(41)
        let mine = start.reacting("wow", on: true)
        XCTAssertEqual(mine.reactions, [.init(kind: "wow", count: 2, mine: true)])
        XCTAssertEqual(mine.reacting("wow", on: true), mine, "a second tap changes nothing")
        XCTAssertEqual(mine.reacting("wow", on: false), start)
        let more = start.reacting("fire", on: true)
        XCTAssertEqual(more.reactionCount, 2)
        XCTAssertEqual(more.reacting("fire", on: false), start)
    }

    // MARK: Marks on the page

    func testTheChipCountsCommentsFirst() {
        XCTAssertEqual(ClubMarkChip(passage(41, comments: 2), showsReactions: true).map { [$0.emoji ?? "bubble", "\($0.count)", $0.spoken] }, ["bubble", "2", "2 club comments"])
        let several = passage(41, reactions: [.init(kind: "wow", count: 1, mine: false), .init(kind: "fire", count: 3, mine: true)])
        XCTAssertEqual(ClubMarkChip(several, showsReactions: true).map { [$0.emoji ?? "bubble", "\($0.count)", $0.spoken] }, ["🔥", "4", "4 club reactions"])
        XCTAssertNil(ClubMarkChip(several, showsReactions: false))
        XCTAssertNil(ClubMarkChip(passage(41, reactions: [.init(kind: "newer", count: 1, mine: false)]), showsReactions: true))
    }

    func testTheSwitches() {
        let reacted = passage(41), said = passage(41, comments: 1)
        XCTAssertTrue(ClubMarkPrefs().marks(reacted, chapterEnd: 55, reached: 41))
        XCTAssertFalse(ClubMarkPrefs(show: false).marks(said, chapterEnd: 55, reached: 100))
        XCTAssertFalse(ClubMarkPrefs(reactions: false).marks(reacted, chapterEnd: 55, reached: 41))
        XCTAssertTrue(ClubMarkPrefs(reactions: false).marks(said, chapterEnd: 55, reached: 41))
        XCTAssertFalse(ClubMarkPrefs(waitForChapter: true).marks(said, chapterEnd: 55, reached: 54.9))
        XCTAssertTrue(ClubMarkPrefs(waitForChapter: true).marks(said, chapterEnd: 55, reached: 55))
        XCTAssertFalse(ClubMarkPrefs().marks(passage(41, reactions: []), chapterEnd: 55, reached: 100), "nothing left on it")
    }

    func testSwitchesAreKeptAndStartOn() throws {
        let defaults = try XCTUnwrap(UserDefaults(suiteName: "passages-\(UUID())"))
        XCTAssertEqual(ClubMarkPrefs.load(defaults), ClubMarkPrefs(show: true, reactions: true, waitForChapter: false))
        defaults.set(false, forKey: ClubMarkPrefs.reactionsKey)
        XCTAssertEqual(ClubMarkPrefs.load(defaults), ClubMarkPrefs(show: true, reactions: false, waitForChapter: false))
    }

    func testAgo() {
        let now = Date()
        func ago(_ seconds: Double) -> String { Passages.ago(now.addingTimeInterval(-seconds), now: now) }
        let waits: [Double] = [20, 300, 7_300, 86_400 * 3, 86_400 * 15]
        XCTAssertEqual(waits.map(ago), ["now", "5m", "2h", "3d", "2w"])
        XCTAssertEqual(ago(-50), "now", "a phone clock that runs behind")
    }

    // MARK: What the database sends

    func testDecodesWhatTheDatabaseSends() throws {
        let id = UUID()
        let json = """
        {"passages": [{"id": "\(id)", "kind": "text", "quote": "The quiet", "label": null, "from_percent": 41.2, "anchor_percent": 41.25,
          "created_at": "2026-12-25T04:00:00.123456+00:00", "comment_count": 2, "reactions": [{"kind": "wow", "count": 3, "mine": true}]}], "next": 58.4}
        """
        let marks = try JSONDecoder().decode(ClubPassages.self, from: Data(json.utf8))
        XCTAssertEqual(marks.passages.first?.id, id)
        XCTAssertEqual(marks.passages.first?.reactions, [.init(kind: "wow", count: 3, mine: true)])
        XCTAssertEqual(marks.next, 58.4)
        XCTAssertNil(try JSONDecoder().decode(ClubPassages.self, from: Data(#"{"passages": [], "next": null}"#.utf8)).next)
        XCTAssertNil(try JSONDecoder().decode(PassageThread?.self, from: Data("null".utf8)))
    }
}
