package live.bookworms.rules

import kotlinx.serialization.SerialName
import kotlinx.serialization.Serializable
import org.junit.Assert.assertEquals
import org.junit.Test

/** What achievements are called and take, and which stand where, as the website has them. */
class AchievementsTest {
    /** A row of the database's. */
    @Serializable
    private data class Row(
        val key: String, val category: String, val position: Int, val thresholds: List<Int>, val yearly: Boolean, val hidden: Boolean, val value: Double,
        val levels: List<Int>, @SerialName("earned_at") val earnedAt: String?, val pinned: Boolean,
    ) {
        val trophy get() = Trophy(key, category, thresholds, yearly, value, levels, earnedAt, pinned)
    }

    @Serializable
    private data class Next(val goal: String, val value: Double, val target: Int, val fraction: Double)

    @Serializable
    private data class Told(
        val key: String, val name: String, val category: String, val earned: Boolean, val level: Int, val levelCount: Int, val tone: String,
        val next: Next?, val earnedText: String?, val earnedAt: String?, val pinned: Boolean,
    )

    @Test fun `each says what it is, what it took and what's next`() = replay<Row, Told>("achievements") { row ->
        row.trophy.run { Told(key, name, kind.key, earned, level, levelCount, tone.name.lowercase(), next?.run { Next(goal, value, target, fraction) }, earnedText, earnedAt, pinned) }
    }

    @Test fun `the kinds, in the website's order`() {
        assertEquals(known<String>("achievement-kinds").toList(), TrophyKind.entries.map { it.key to it.title })
        assertEquals("one from a newer version", TrophyKind.Milestones, Trophy("bookworm", "seasons", listOf(1)).kind)
    }

    @Test fun `which three stand in front`() = replay<List<Row>, List<String>>("achievement-front") { board -> Achievements.front(board.map { it.trophy }).map { it.key } }

    @Test fun `which one is almost there`() = replay<List<Row>, String?>("achievement-nearest") { board -> Achievements.nearest(board.map { it.trophy })?.key }

    @Serializable
    private data class Unseen(val key: String, val level: Int, val backfilled: Boolean)

    @Serializable
    private data class Entry(val key: String, val thresholds: List<Int>, val yearly: Boolean)

    @Serializable
    private data class Asked(val unseen: List<Unseen>, val catalog: List<Entry>)

    @Serializable
    private data class New(val title: String, val text: String, val backfilled: Boolean)

    @Test fun `the words of a new one`() = replay<Asked, List<New>>("achievement-unlock") { (unseen, catalog) ->
        unseen.map { (key, level, backfilled) ->
            val entry = catalog.find { it.key == key }
            Unlock.of(key, level, backfilled, entry?.thresholds, entry?.yearly == true).run { New(title, text, this.backfilled) }
        }
    }

    // The website and the iPhone build these where they show them.
    @Test fun `what's almost there is called by the level you'd reach`() {
        fun called(thresholds: List<Int>, levels: List<Int>, yearly: Boolean = false) = Trophy("bookworm", "milestones", thresholds, yearly, levels = levels).nextName
        assertEquals("Bookworm", called(listOf(1, 10), emptyList()))
        assertEquals("Bookworm, Level 2", called(listOf(1, 10), listOf(1)))
        assertEquals("Bookworm", called(listOf(1), emptyList()))
        assertEquals("Bookworm", called(listOf(1), emptyList(), yearly = true))
    }

    @Test fun `what's still to earn is yours alone to see`() {
        val board = listOf(Trophy("bookworm", "milestones", listOf(1), levels = listOf(1)), Trophy("critic", "milestones", listOf(1)))
        assertEquals(board, Achievements.shown(board, yours = true))
        assertEquals(board.take(1), Achievements.shown(board, yours = false))
    }

    @Test fun `a new one shines as it does on your page`() {
        assertEquals(StampTone.Bronze, Unlock.of("bookworm", 1, false, listOf(1, 10, 25, 50), false).tone)
        assertEquals(StampTone.Aurora, Unlock.of("bookworm", 4, false, listOf(1, 10, 25, 50), false).tone)
        assertEquals(StampTone.Gold, Unlock.of("goal_getter", 2026, false, listOf(1), true).tone)
    }
}
