package live.bookworms.rules

import java.time.Instant
import kotlinx.serialization.SerialName
import kotlinx.serialization.Serializable
import kotlinx.serialization.json.Json
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Test

/** A club's goal for the year, and the seals of its quests, as the website says them. */
class ClubGoalTest {
    private fun kind(key: String) = ClubGoal.Kind.of(key)!!

    @Serializable
    private data class One(val kind: String, val target: Int, val progress: Int, val year: Int, val today: String = "")

    private val One.goal get() = ClubGoal.Goal(kind(kind), target, progress, year)

    @Serializable
    private data class Said(val title: String, val progress: String, val share: Double, val ahead: String, val mine: String)

    @Test fun `what it is and how far`() = replay<One, Said>("club-goal-words") { one -> one.goal.let { Said(it.title, it.progressText, it.share, ClubGoal.ahead(it.year, it), ClubGoal.mine(it.kind, it.progress)) } }

    @Serializable
    private data class Pace(val status: String, val line: String)

    @Test fun `how it's going`() = replay<One, Pace>("club-goal-pace") { one -> one.goal.pace(one.today).let { Pace(it.status.key, it.line) } }

    @Serializable
    private data class Club(val kind: String, val members: Int)

    @Test fun `where to start`() = replay<Club, Int>("club-goal-suggested") { ClubGoal.suggested(kind(it.kind), it.members) }

    @Serializable
    private data class Limits(val min: Int, val max: Int)

    @Test fun `how much it can be`() = replay<String, Limits>("club-goal-limits") { key -> kind(key).range.let { Limits(it.first, it.last) } }

    @Serializable
    private data class None(val prompt: String, val ahead: String, val rules: String)

    @Test fun `without one`() = replay<Boolean, None>("club-goal-none") { None(ClubGoal.prompt(2027, it), ClubGoal.ahead(2028, null), ClubGoal.RULES) }

    @Test fun `a link's year`() = replay<String, Int?>("club-goal-years") { ClubGoal.yearOf(it) }
    @Test fun `the year to plan ahead for`() = replay<String, Int?>("club-goal-next-year") { ClubGoal.nextYear(Instant.parse(it)) }

    @Test fun `the year it is where the database counts`() {
        assertEquals(2026, ClubGoal.year(Instant.parse("2026-12-31T23:59:59Z")))
        assertEquals(2027, ClubGoal.year(Instant.parse("2027-01-01T00:00:00Z")))
    }

    /** As the iPhone's editor says it. */
    @Test fun `what a goal for everyone would be`() {
        assertEquals("About a book a month each is 48 for 4 members.", ClubGoal.hint(ClubGoal.Kind.Books, 4))
        assertEquals("About 300 pages a month each is 3,500 for 1 member.", ClubGoal.hint(ClubGoal.Kind.Pages, 1))
    }

    @Serializable
    private data class Asked(val kind: String, val month: String?, val target: Int, @SerialName("book_title") val title: String?)

    @Serializable
    private data class Seal(val title: String, val seal: String, val next: String?)

    private fun quest(id: String, earned: Boolean) = Quest(id, pages = true, month = "2026-12-01", bookTitle = null, target = 900, earned = earned)

    @Test fun `its quests and their seals`() = replay<Asked, Seal>("club-seals") { one -> Quest("q", one.kind == "pages", one.month, one.title, one.target, earned = false).let { Seal(it.title, it.seal, Trophies.of(listOf(it)).next) } }

    @Test fun `a seal says what it is`() {
        assertEquals("December 2026: 900 pages together", quest("q", earned = true).says)
        assertEquals("Not yet: Read 900 pages together in December", quest("q", earned = false).says)
    }

    @Serializable
    private data class Far(val kind: String, val target: Int, val progress: Int, val participants: Int)

    @Serializable
    private data class Shown(val title: String, val progress: String, val share: Float)

    @Test fun `how far a quest is`() = replay<Far, Shown>("club-quests") { one -> Quest("q", one.kind == "pages", null, null, one.target, earned = false, progress = one.progress, readers = one.participants).let { Shown(it.title, it.progressText, it.share) } }

    @Test fun `what came from you, for pages alone`() {
        val pages = quest("q", earned = false)
        assertNull(pages.yours)
        assertNull(pages.copy(mine = 0).yours)
        assertEquals("1,227 from you", pages.copy(mine = 1_227).yours)
        assertNull(pages.copy(pages = false, mine = 27).yours)
    }

    /** A club's page is kept on the phone, and was before this was known. */
    @Test fun `one from before`() = assertEquals(quest("q", earned = false).copy(progress = 0, readers = 0), Json.decodeFromString<Quest>("""{"id":"q","pages":true,"month":"2026-12-01","bookTitle":null,"target":900,"earned":false}"""))

    @Test fun `as many seals as there's room for, and always one to earn`() {
        fun shown(earned: Int, open: Int) = Trophies.of(List(open) { quest("open $it", false) } + List(earned) { quest("earned $it", true) }).let { it.seals.count(Quest::earned) to it.seals.count { one -> !one.earned } }
        assertEquals(0 to 0, shown(0, 0))
        assertEquals(0 to 2, shown(0, 2))
        assertEquals(1 to 2, shown(1, 2))
        assertEquals(5 to 1, shown(5, 2))
        assertEquals(6 to 1, shown(6, 2))
        assertEquals(6 to 1, shown(29, 1))
        assertEquals(6 to 0, shown(7, 0))
        val all = Trophies.of(listOf(quest("open", false)) + List(7) { quest("$it", true) })
        assertEquals("the earned ones first", listOf("0", "1", "2", "3", "4", "5", "open"), all.seals.map { it.id })
        assertEquals(7, all.earned)
        assertNull(Trophies.of(listOf(quest("q", true))).next)
    }
}
