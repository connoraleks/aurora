package live.bookworms.app.friends

import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.collectAsState
import androidx.compose.runtime.getValue
import androidx.compose.runtime.key
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import androidx.compose.ui.semantics.SemanticsActions
import androidx.compose.ui.test.assert
import androidx.compose.ui.test.assertIsDisplayed
import androidx.compose.ui.test.hasClickAction
import androidx.compose.ui.test.hasContentDescription
import androidx.compose.ui.test.hasText
import androidx.compose.ui.test.isHeading
import androidx.compose.ui.test.performClick
import androidx.compose.ui.test.performSemanticsAction
import live.bookworms.app.data.BackendError
import live.bookworms.app.data.ME
import live.bookworms.app.design.everyTargetIsBigEnough
import live.bookworms.rules.Keepsake
import live.bookworms.rules.ShelfLook
import live.bookworms.rules.Trophy
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test


/** The achievements on a page, and one of them up close. */
class TrophyCaseTest : OnPeople() {
    private val worm = Trophy("bookworm", "milestones", listOf(1, 5, 10, 25, 50), value = 12.0, levels = listOf(1, 2, 3), earnedAt = "2026-12-20T12:00:00Z")
    private val critic = Trophy("critic", "social", listOf(1, 10), value = 1.0, levels = listOf(1), earnedAt = "2026-12-01T12:00:00Z")
    private val goal = Trophy("goal_getter", "milestones", listOf(1), yearly = true, value = 1.0, levels = listOf(2025, 2026), earnedAt = "2026-11-01T12:00:00Z")
    private val owl = Trophy("night_owl", "hidden", listOf(1), value = 1.0, levels = listOf(1), earnedAt = "2026-01-05T12:00:00Z")
    private val tome = Trophy("doorstopper", "range", listOf(1), value = 0.0)
    private val duel = Trophy("duelist", "competition", listOf(1, 10), value = 0.0)
    private val all = listOf(worm, goal, tome, critic, duel, owl)

    private var board by mutableStateOf(all)

    private fun case(yours: Boolean = true) = shows { TrophyCase(board, if (yours) null else "Ana") { opened += it.key } }
    private fun heading(words: String) = isHeading() and hasText(words)
    private fun stamp(words: String) = page.onNode(hasClickAction() and hasContentDescription(words))

    private var open by mutableStateOf<String?>(null)

    /** One up close, on your page or somebody else's. What changed is asked again, as the page does. */
    private fun close(key: String, yours: Boolean = true) {
        service.boards = mapOf(ME to board)
        open = key
        shows {
            val times by trophies.changed.collectAsState()
            LaunchedEffect(times) { if (times > 0) board = service.boards.getValue(ME) }
            board.find { it.key == open }?.let { TrophySheet(it, board, moves.takeIf { yours }) { open = null } }
        }
        page.waitForIdle()
    }

    private val sent get() = service.asked.filter { it.startsWith("pin") || it.startsWith("save") || it.startsWith("putAway") }

    // The panel

    @Test fun `three stand in front, with how far each has come`() {
        case()
        page.onNode(heading("Achievements")).assertIsDisplayed()
        assertTrue(has(hasText("4 earned")))
        stamp("Bookworm, Finish 10 books").assert(hasText("Level 3 of 5"))
        stamp("Critic, Write your first review").assert(hasText("Level 1 of 2"))
        stamp("Goal getter, Reach your yearly reading goal: 2025, 2026").assert(!hasText("Level", substring = true)).performClick()
        assertEquals(listOf("goal_getter"), opened)
        assertFalse(has(says("Night owl")))
        page.everyTargetIsBigEnough()
    }

    @Test fun `the rest are there when you ask, by what they're for`() {
        case()
        for (words in listOf("Doorstopper", "Milestones")) assertFalse(has(hasText(words, ignoreCase = true)))
        button("See all achievements").performClick()
        for (kind in listOf("Milestones", "Range", "Friends and clubs", "Competition", "Surprises")) assertTrue(kind, has(heading(kind.uppercase())))
        val row = page.onNode(hasClickAction() and says("Finish 25 books"))
        row.assert(hasText("Level 3", substring = true)).performSemanticsAction(SemanticsActions.OnClick)
        assertTrue("none reached yet, so it's no level", has(hasClickAction() and hasText("Duelist") and hasText("Win a duel") and !hasText("Level", substring = true)))
        assertEquals(listOf("bookworm"), opened)
        page.everyTargetIsBigEnough()
        button("Hide").performSemanticsAction(SemanticsActions.OnClick)
        assertFalse(has(hasText("Doorstopper")))
    }

    @Test fun `of somebody else only what they earned`() {
        case(yours = false)
        button("See all").performClick()
        assertTrue(has(hasText("Night owl")))
        assertTrue(has(hasText("Finish 10 books")))
        for (words in listOf("Doorstopper", "Duelist", "Finish 25 books", "Competition")) assertFalse(words, has(hasText(words, ignoreCase = true, substring = true)))
    }

    @Test fun `there's no way to see all when all of them stand in front`() {
        board = listOf(worm, critic, tome)
        case(yours = false)
        assertFalse(has(says("See all")))
    }

    @Test fun `nothing earned yet says what earns one`() {
        board = listOf(tome, duel)
        case()
        assertTrue(has(hasText("Log some reading to earn your first stamp.")))
        assertTrue(has(hasText("0 earned")))
        button("See all achievements").performClick()
        assertTrue(has(hasText("Doorstopper")))
    }

    @Test fun `and of somebody else that they haven't`() {
        board = listOf(tome, duel)
        case(yours = false)
        assertTrue(has(hasText("Ana hasn't earned any yet.")))
        assertFalse(has(says("See all")))
    }

    // One of them

    @Test fun `it says what it took, when, and what's next`() {
        close("bookworm")
        for (words in listOf("Bookworm", "Finish 10 books", "Earned December 20, 2026", "Next: Finish 25 books", "12 of 25")) assertTrue(words, has(hasText(words)))
        page.everyTargetIsBigEnough()
    }

    @Test fun `one you don't have says what it takes`() {
        close("doorstopper")
        for (words in listOf("Finish a book of 600 pages or more", "0 of 1", "Comes with a keepsake: the tome", "Earn this stamp to set it out among your books.")) assertTrue(words, has(hasText(words)))
        for (words in listOf("Next: ", "Earned ", "Pin to front", "Set it out")) assertFalse(words, has(hasText(words, substring = true) and !says("Earn this stamp")))
    }

    @Test fun `once all of it is reached there's nothing next`() {
        close("night_owl")
        assertFalse(has(hasText("Next: ", substring = true)))
        assertFalse(has(says("keepsake")))
    }

    @Test fun `pinned it stands in front, and the sheet goes`() {
        close("night_owl")
        button("Pin to front").performClick()
        until { open == null }
        assertEquals(listOf("pinTrophies night_owl"), sent)
        until { board.first { it.key == "night_owl" }.pinned }
        page.runOnIdle { open = "night_owl" }
        until { has(hasText("Unpin")) }
        button("Unpin").performClick()
        until { open == null }
        assertEquals("pinTrophies ", sent.last())
    }

    @Test fun `a fourth says why not, and stays`() {
        board = all.map { it.copy(pinned = it.key != "night_owl" && it.earned) }
        close("night_owl")
        button("Pin to front").performClick()
        appears("You can pin three. Unpin one first.")
        assertEquals("night_owl", open)
        assertEquals(emptyList<String>(), sent)
    }

    @Test fun `what fails says so, and is gone the next time`() {
        service.before = { if (it.startsWith("pin")) throw BackendError(500, "XX000", "no") }
        close("night_owl")
        button("Pin to front").performClick()
        appears("Couldn't pin that. Try again.")
        page.onNode(hasContentDescription("Close")).performClick()
        until { open == null }
        page.runOnIdle { open = "night_owl" }
        appears("Read between midnight and 4 am")
        assertFalse(has(says("Couldn't pin that.")))
    }

    @Test fun `its keepsake is set out and put away right there`() {
        service.built = ShelfLook(keepsakes = listOf(Keepsake.Plant))
        service.earned = listOf(Keepsake.Plant, Keepsake.Bookends)
        close("bookworm")
        appears("Set it out among the books on your shelf.")
        page.everyTargetIsBigEnough()
        button("Set it out").performClick()
        appears("It's on your shelf. Tap it there to move it.")
        assertEquals(listOf(Keepsake.Plant, Keepsake.Bookends), service.built.keepsakes)
        assertEquals("it stays open", "bookworm", open)
        button("Put away").performClick()
        appears("Set it out among the books on your shelf.")
        assertEquals(listOf(Keepsake.Plant), service.built.keepsakes)
    }

    @Test fun `until your shelf is known there's no way to change it`() {
        service.before = { if (it == "bookcase") throw lost }
        close("bookworm")
        assertTrue(has(hasText("Comes with a keepsake: the right bookend")))
        assertFalse(has(hasText("Set it out") or hasText("Put away")))
    }

    @Test fun `of somebody else's there's nothing to change`() {
        close("bookworm", yours = false)
        assertTrue(has(hasText("It can stand among the books on a bookcase.")))
        assertFalse(has(hasText("Pin to front") or hasText("Set it out")))
        assertTrue("as on the iPhone", has(hasText("Next: Finish 25 books")))
    }
}
