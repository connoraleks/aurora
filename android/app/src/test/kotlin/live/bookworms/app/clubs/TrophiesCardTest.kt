package live.bookworms.app.clubs

import androidx.compose.foundation.layout.Column
import androidx.compose.runtime.collectAsState
import androidx.compose.runtime.getValue
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.SemanticsProperties
import androidx.compose.ui.test.hasClickAction
import androidx.compose.ui.test.hasContentDescription
import androidx.compose.ui.test.hasText
import java.time.Instant
import live.bookworms.app.design.everyTargetIsBigEnough
import live.bookworms.rules.ClubRole
import live.bookworms.rules.Quest
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test
import org.robolectric.annotation.Config

/** What a club earned together, on its page and in its room. */
class TrophiesCardTest : OnTide() {
    private fun cards(room: Boolean = true, prepare: () -> Unit) {
        service.withGoal().withQuests()
        service.itIs = Instant.parse("2026-07-01T12:00:00Z")
        prepare()
        later { yourClubs.load(); club.load() }
        inRoom {
            val known by club.page.collectAsState()
            val its = known.club ?: return@inRoom
            Column {
                if (room) ClubRoomCard(its, known.room, known.quests, clubDoors)
                TrophiesCard(its, known.quests, known.goal, clubDoors)
            }
        }
        if (room) appears("Club room")
    }

    private fun seals(words: String) = page.onAllNodes(hasContentDescription(words)).fetchSemanticsNodes().size
    private fun goal() = page.onNode(hasClickAction() and hasText("2026 club goal"))

    private val november = "November 2026: 900 pages together"
    private val halfway = "Halfway together: Persuasion"
    private val december = "Not yet: Read 1,200 pages together in December"

    @Test fun `what it earned, what's next and its goal`() {
        cards {}
        appears("Trophies")
        appears("2 earned")
        assertEquals("in the room and on the card", listOf(2, 2, 1), listOf(november, halfway, december).map(::seals))
        appears("Next: read 1,200 pages together in December")
        assertEquals(Role.Image, page.onAllNodes(hasContentDescription(december)).fetchSemanticsNodes().single().config[SemanticsProperties.Role])
        assertEquals(listOf("2026 club goal", "18 of 60 books"), goal().fetchSemanticsNode().config[SemanticsProperties.Text].map { it.text })
        goal().press()
        assertEquals(listOf("goal of tide"), opened)
        page.everyTargetIsBigEnough()
    }

    @Test fun `who runs it is asked to set a goal, and nobody else`() {
        cards { service.goals = emptyMap() }
        assertTrue(has(hasText("2026 club goal") and hasText("Set one")))
        role(ClubRole.Member)
        later { club.load() }
        goes("2026 club goal")
        appears("2 earned")
    }

    @Test fun `with neither there's no card`() {
        cards { service.goals = emptyMap(); service.quests = emptyMap(); role(ClubRole.Member) }
        assertFalse(has(hasText("Trophies")))
    }

    @Test fun `a goal alone says nothing of seals`() {
        cards { service.quests = emptyMap() }
        appears("18 of 60 books")
        assertFalse(has(says("earned")))
    }

    @Test fun `a room has two seals at most, and the card six`() {
        cards { service.quests = mapOf("tide" to List(30) { Quest("q-$it", pages = true, month = "2026-%02d-01".format(it % 12 + 1), bookTitle = null, target = 900 + it, earned = it > 0) }) }
        appears("29 earned")
        assertEquals("the one to earn has its place", 2 + 6 + 1, page.onAllNodes(says("pages together") and !hasText("Next:", substring = true)).fetchSemanticsNodes().size)
    }

    @Test @Config(fontScale = 2f, qualifiers = "w320dp-h700dp-xhdpi")
    fun `fits the largest text on a narrow phone`() {
        // The portraits are smaller on so narrow a phone.
        cards(room = false) { service.quests = mapOf("tide" to listOf(Quest("q", pages = false, month = null, bookTitle = "The Personal History, Adventures, Experience and Observation of David Copperfield the Younger", target = 50, earned = false))) }
        appears("Next: everyone past halfway in The Personal History")
        page.everyTargetIsBigEnough()
    }
}
