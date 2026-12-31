package live.bookworms.app.friends

import androidx.compose.ui.semantics.SemanticsActions
import androidx.compose.ui.test.assertIsDisplayed
import androidx.compose.ui.test.hasAnyAncestor
import androidx.compose.ui.test.hasClickAction
import androidx.compose.ui.test.hasContentDescription
import androidx.compose.ui.test.hasText
import androidx.compose.ui.test.isDialog
import androidx.compose.ui.test.isHeading
import androidx.compose.ui.test.performClick
import androidx.compose.ui.test.performSemanticsAction
import kotlinx.coroutines.runBlocking
import live.bookworms.app.data.BackendError
import live.bookworms.app.data.ME
import live.bookworms.app.design.everyTargetIsBigEnough
import live.bookworms.rules.Trophy
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

/** All of somebody's achievements on a page of their own, or of yours. */
class TrophiesPageTest : OnPeople() {
    private val ana = NumbersReader("ana", "Ana")
    private val worm = Trophy("bookworm", "milestones", listOf(1, 5, 10, 25, 50), value = 12.0, levels = listOf(1, 2, 3), earnedAt = "2026-12-20T12:00:00Z")
    private val critic = Trophy("critic", "social", listOf(1, 10), value = 1.0, levels = listOf(1), earnedAt = "2026-12-01T12:00:00Z")
    private val tome = Trophy("doorstopper", "range", listOf(1), value = 0.0)
    private val models = mutableMapOf<String, TrophiesModel>()

    /** Ana's, whose library you see, or yours. */
    private fun show(reader: NumbersReader? = null, opensOn: String? = null, all: List<Trophy> = listOf(worm, critic, tome)) {
        service.anaShows()
        val whose = reader?.id ?: ME
        service.boards = mapOf(whose to all)
        shows { TrophiesPage(models.getOrPut(whose) { TrophiesModel(service, whose) }, reader, opensOn, moves.takeIf { reader == null }) { opened += "back" } }
        page.waitForIdle()
    }

    private fun heading(words: String) = isHeading() and hasText(words)

    @Test fun `yours says how many you've earned, and how far along you are with the others`() {
        show()
        page.onNode(heading("Your trophies")).assertIsDisplayed()
        page.onNode(hasText("2 earned")).assertIsDisplayed()
        assertTrue(has(says("Doorstopper")))
        assertTrue(has(says("Finish 25 books")))
        page.everyTargetIsBigEnough()
        called("Back").performClick()
        assertEquals(listOf("back"), opened)
    }

    @Test fun `theirs says what they've earned and nothing of the rest`() {
        show(ana)
        page.onNode(heading("Ana's trophies")).assertIsDisplayed()
        page.onNode(hasText("2 earned")).assertIsDisplayed()
        assertTrue(has(says("Finish 10 books")))
        assertFalse(has(says("Doorstopper")))
        assertFalse(has(says("Finish 25 books")))
    }

    @Test fun `the one you came for stands on top, and the others are there too`() {
        show(ana, opensOn = "critic")
        page.onNode(heading("Critic")).assertIsDisplayed()
        page.onNode(says("Earned December 1, 2026")).assertIsDisplayed()
        page.onNode(says("Next: Write 10 reviews")).assertIsDisplayed()
        assertFalse(has(says("Pin to front")))
        assertTrue(has(says("Finish 10 books")))
    }

    @Test fun `one they haven't earned isn't shown for them`() {
        show(ana, opensOn = "doorstopper")
        page.onNode(hasText("2 earned")).assertIsDisplayed()
        assertFalse(has(says("Doorstopper")))
    }

    @Test fun `one of the list opens up close, and closes again`() {
        show(ana)
        page.onNode(hasClickAction() and says("Finish 10 books")).performSemanticsAction(SemanticsActions.OnClick)
        until { has(hasText("Bookworm") and hasAnyAncestor(isDialog())) }
        page.onNode(hasContentDescription("Close")).performClick()
        until { !has(isDialog()) }
    }

    @Test fun `one of yours can be pinned on top of the page`() {
        show(opensOn = "critic")
        button("Pin to front").performSemanticsAction(SemanticsActions.OnClick)
        appears("Unpin")
        assertEquals(listOf("pinTrophies critic"), service.asked.filter { it.startsWith("pin") })
    }

    @Test fun `what they don't share says so, and what they shared until now goes`() {
        show(ana)
        service.boards = emptyMap()
        runBlocking { models.getValue("ana").load() }
        appears("These trophies aren't shared with you.")
        assertFalse(has(says("Finish 10 books")))
        assertFalse(has(says("earned")))
    }

    @Test fun `nothing earned yet is said too`() {
        show(ana, all = listOf(tome))
        appears("Ana hasn't earned any yet.")
        assertFalse(has(says("Doorstopper")))
    }

    @Test fun `without an answer it says so and asks again`() {
        service.before = { if (it.startsWith("trophies")) throw BackendError(500, "", "") }
        show(ana)
        appears("Couldn't load these trophies.")
        service.before = {}
        button("Try again").performClick()
        appears("2 earned")
    }

    @Test fun `offline it says that, and yours are yours`() {
        service.before = { if (it.startsWith("trophies")) throw lost }
        show()
        appears("You're not connected. Connect to see your trophies.")
    }

    @Test fun `what was there stays when it can't be asked again, and says it may be old`() {
        show(ana)
        service.before = { if (it.startsWith("trophies")) throw lost }
        runBlocking { models.getValue("ana").load() }
        appears("These may be out of date. You're not connected.")
        page.onNode(hasText("2 earned")).assertExists()
    }
}
