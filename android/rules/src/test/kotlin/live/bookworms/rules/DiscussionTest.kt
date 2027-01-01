package live.bookworms.rules

import kotlinx.serialization.Serializable
import kotlinx.serialization.json.JsonNull
import org.junit.Assert.assertEquals
import org.junit.Test

/** A club's discussion of its book as the website arranges and words it. */
class DiscussionTest {
    @Serializable
    private data class Said(val comments: List<Comment>, val passages: List<Listed>) {
        /** As the website's own tests have it, with its count of comments. */
        @Serializable
        data class Listed(
            val id: String, val kind: String, val quote: String?, val label: String?, @kotlinx.serialization.SerialName("from_percent") val from: Double,
            @kotlinx.serialization.SerialName("anchor_percent") val anchor: Double, @kotlinx.serialization.SerialName("created_at") val at: String,
            @kotlinx.serialization.SerialName("comment_count") val count: Int, val reactions: List<Tally>,
        ) {
            val passage get() = Passage(id, kind, quote, label, from, anchor, at, reactions)
        }
    }

    @Serializable
    private data class Shown(val passage: String?, val threads: List<Threaded>) {
        @Serializable
        data class Threaded(val comment: String, val replies: List<String>, val orphan: Boolean)
    }

    @Test fun `puts a discussion in the website's order`() = replay<Said, List<Shown>>("discussion-items") { said ->
        Passages.arrange(Discussion.threads(said.comments), said.passages.map { it.passage }).map { item ->
            Shown(item.passage?.id, item.threads.map { Shown.Threaded(it.comment.id, it.replies.map(Comment::id), it.orphan) })
        }
    }

    @Serializable
    private data class Tagged(val percent: Double, val label: String?)

    @Serializable
    private data class Chip(val chip: String, val place: String)

    @Test fun `says how far a comment goes like the website`() = replay<Tagged, Chip>("discussion-chip") { Chip(Discussion.chip(it.percent, it.label), Discussion.place(it.percent)) }

    @Serializable
    private data class Span(val index: Int, val title: String, val startPercent: Double, val endPercent: Double) {
        val chapter get() = Chapter(index, title, startPercent, endPercent, null, null)
    }

    @Serializable
    private data class Tagging(val chapters: List<Span>, val percent: Double, val floor: Double)

    @Test fun `offers a reply the website's chapters`() = replay<Tagging, Discussion.Choices>("discussion-chapters") { asked -> Discussion.chapterChoices(asked.chapters.map(Span::chapter), asked.percent, asked.floor) }

    @Serializable
    private data class NewsAsked(val news: Since, val comments: List<Comment>) {
        @Serializable
        data class Since(val newSince: String?, val unlockedFrom: Double?)
    }

    @Serializable
    private data class NewsSaid(val unlocked: String?, val fresh: List<String>)

    @Test fun `marks as new what the website does`() = replay<NewsAsked, NewsSaid>("discussion-news") { (news, comments) ->
        val since = LastHere(news.newSince, news.unlockedFrom)
        NewsSaid(Discussion.unlocked(comments, since, "me"), comments.filter { Discussion.isNew(it, since, "me") }.map { it.id })
    }

    @Test fun `counts reactions like the website`() = replay<List<Given>, List<Tally>>("discussion-reactions") { Discussion.tally(it, "me") }

    @Test fun `has the website's reactions`() = assertEquals(known<String>("discussion-words").toList(), Discussion.REACTIONS.toList())

    @Test fun `says why a comment didn't go up`() = replay<String?, String>("discussion-problem") { Discussion.postProblem(it) }

    @Serializable
    private data class Locked(val count: Int, val next: Double?)

    @Test fun `says what's locked like the website`() = replay<Locked, String?>("discussion-locked") { Discussion.locked(it.count, it.next) }

    @Serializable
    private data class Reader(val percent: Double, val finished: Boolean, val spoilerShield: Boolean)

    @Test fun `opens as much as the website`() = replay<Reader, Double>("discussion-position") { Discussion.reached(it.percent, if (it.finished) "finished" else "reading", it.spoilerShield) }

    @Serializable
    private data class Emoji(val emoji: String, val label: String)

    @Test fun `has the website's emoji`() = assertEquals(known<Emoji>("passage-emoji").map { (kind, has) -> Passages.Emoji(kind, has.emoji, has.label) }, Passages.EMOJI)

    @Serializable
    private data class Placed(val passage: Where, val pages: Int?) {
        @Serializable
        data class Where(val kind: String, val label: String?, @kotlinx.serialization.SerialName("from_percent") val from: Double, @kotlinx.serialization.SerialName("anchor_percent") val anchor: Double)
    }

    @Test fun `names a place like the website`() = replay<Placed, String>("passage-place") { (at, pages) -> Passages.place(Passage("p", at.kind, null, at.label, at.from, at.anchor, ""), pages) }

    @Serializable
    private data class Pages(val first: Int, val last: Int, val pages: Int)

    private val chapters = listOf(Chapter(0, "Chapter 1", 0.0, 12.4, null, null), Chapter(1, "The Tide", 12.4, 50.0, null, null), Chapter(2, "Chapter 3", 50.0, 98.2, null, null))

    @Test fun `turns pages into the website's place`() = replay<Pages, Spot>("passage-spots") { Passages.pagesSpot(it.first, it.last, it.pages, chapters) }

    @Test fun `turns a percent into the website's place`() = replay<Double, Spot>("passage-percents") { Passages.percentSpot(it, chapters) }

    @Serializable
    private data class Asked(val percent: Double, val pages: Int?, val chapters: List<Span>)

    @Test fun `offers what the website offers to write about`() = replay<Asked, List<About>>("passage-about") { asked -> Passages.about(asked.chapters.map(Span::chapter), asked.percent, asked.pages) }

    @Serializable
    private data class Opening(val kind: SpotKind, val to: Double)

    @Test fun `says when it opens like the website`() = replay<Opening, String>("passage-opens") { Passages.opens(it.kind, it.to) }

    @Test fun `opens words with their sentence and audio in the book or the audio`() {
        assertEquals("Opens for each person once they've read this sentence.", Passages.opens(SpotKind.Text, 40.0))
        assertEquals("Opens for each person at 41%, in their book or their audio.", Passages.opens(SpotKind.Audio, 40.2))
    }

    @Test fun `your emoji counts once, and goes with its last`() {
        val none = Passage("p", "pages", null, null, 1.0, 2.0, "")
        val yours = none.reacting("love", true)
        assertEquals(listOf(Tally("love", 1, true)), yours.reactions)
        assertEquals(yours, yours.reacting("love", true))
        assertEquals(none, yours.reacting("love", false))
        assertEquals(none, none.reacting("love", false))
        assertEquals(listOf(Tally("love", 3, true)), none.copy(reactions = listOf(Tally("love", 2, false))).reacting("love", true).reactions)
    }

    @Serializable
    private data class Fast(val title: String, val detail: String)

    @Serializable
    private data class Row(
        val user_id: String, val username: String, val display_name: String, val avatar_url: String?, val format: String?, val place: Int?, val days: Int?,
    )

    @Test fun `names the club's fastest like the website`() = replay<List<Row>, Fast?>("finish-fastest") { rows ->
        FinishTimes.fastest(rows.map { FinishTime(it.user_id, it.username, it.display_name, it.avatar_url, it.format, it.place, it.days) }, "me")?.let { Fast(it.title, it.detail) }
    }

    @Test fun `says what the club's times count`() = replay<JsonNull, String>("finish-club-note") { FinishTimes.CLUB_NOTE }
}
