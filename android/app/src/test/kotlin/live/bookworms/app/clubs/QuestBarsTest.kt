package live.bookworms.app.clubs

import androidx.compose.ui.semantics.SemanticsProperties
import androidx.compose.ui.test.hasText
import androidx.compose.ui.test.isHeading
import live.bookworms.app.friends.without
import live.bookworms.rules.Quest
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test
import org.robolectric.annotation.Config

/** How far a club's quests are: on its Books page, and for all your clubs together. */
class QuestBarsTest : OnTide() {
    private val pages = Quest("q-dec", pages = true, month = "2026-12-01", bookTitle = null, target = 1_200, earned = false, progress = 640, readers = 3, mine = 27)
    private val halfway = Quest("q-road", pages = false, month = null, bookTitle = "The Salt Road", target = 50, earned = false, progress = 1, readers = 3)
    private val earned = Quest("q-nov", pages = true, month = "2026-11-01", bookTitle = null, target = 900, earned = true, progress = 950)
    private val quests by lazy { YourQuestsModel(service, yourClubs) }

    private fun words(part: String) = page.onNode(hasText(part, substring = true)).fetchSemanticsNode().config[SemanticsProperties.Text].map { it.text }
    private fun without(words: String) = assertFalse(words, has(hasText(words, substring = true)))
    private fun of() = quests.quests.value.map { one -> one.club.name to one.quests.map { it.id } }

    @Test fun `each with how far it is, and what came from you`() {
        inRoom { QuestBars(listOf(pages, halfway, earned)) }
        appears("Club quests")
        assertTrue(has(isHeading() and hasText("Club quests")))
        assertEquals(listOf("Read 1,200 pages together in December", "640 of 1,200 pages", "27 from you"), words("Read 1,200"))
        assertEquals(listOf("Everyone past halfway in The Salt Road by the meeting", "1 of 3 readers past halfway"), words("Everyone past halfway"))
        without("900 pages")
    }

    @Test fun `without one that's on there's nothing, heading included`() {
        inRoom { QuestBars(listOf(earned)) }
        without("Club quests")
        without("900 pages")
    }

    @Test @Config(fontScale = 2f, qualifiers = "w320dp-h700dp-xhdpi")
    fun `in the largest text what came from you is under it`() {
        inRoom { QuestBars(listOf(pages.copy(progress = 1_199, mine = 1_199)), heading = false) }
        without("Club quests")
        val (all, yours) = listOf("1,199 of 1,200 pages", "1,199 from you").map { page.onNode(hasText(it), useUnmergedTree = true).fetchSemanticsNode().boundsInRoot }
        assertTrue("$all $yours", yours.top >= all.bottom)
    }

    @Test fun `in every club of yours that has one on`() {
        service.withGoal()
        service.quests = mapOf("tide" to listOf(pages, earned), "quiet" to listOf(earned))
        later { quests.load() }
        until { of() == listOf("Tidewater" to listOf("q-dec")) }
        fails("clubQuests tide", broken)
        service.quests = mapOf("tide" to listOf(halfway), "quiet" to listOf(halfway))
        later { quests.load() }
        until { of() == listOf("Tidewater" to listOf("q-dec"), "Quiet Pages" to listOf("q-road")) }
        service.clubs = service.clubs.filter { it.id != "tide" }
        service.before = {}
        later { yourClubs.load(force = true) }
        until { of() == listOf("Quiet Pages" to listOf("q-road")) }
    }
}
