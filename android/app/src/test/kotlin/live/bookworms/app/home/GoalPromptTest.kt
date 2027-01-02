package live.bookworms.app.home

import androidx.compose.ui.semantics.SemanticsActions
import androidx.compose.ui.test.SemanticsNodeInteraction
import androidx.compose.ui.test.hasText
import androidx.compose.ui.test.isHeading
import androidx.compose.ui.test.performScrollTo
import androidx.compose.ui.test.performSemanticsAction
import java.time.Instant
import live.bookworms.app.data.BackendError
import live.bookworms.app.data.Invitation
import live.bookworms.app.data.ReadingStats
import live.bookworms.app.design.everyTargetIsBigEnough
import live.bookworms.app.stats.someStats
import live.bookworms.rules.UpcomingGoal
import kotlinx.coroutines.CompletableDeferred
import kotlinx.coroutines.awaitCancellation
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test
import org.robolectric.annotation.Config

/** Home asks for the new year's goal, in December and January. */
class GoalPromptTest : OnHome() {
    private val asked = service.asked
    private fun SemanticsNodeInteraction.press() = performSemanticsAction(SemanticsActions.OnClick)
    private val saves get() = asked.filter { "Goal" in it }

    /** The last of December, when next year's can be set. */
    private fun december() {
        service.stats = someStats.copy(yearGoal = null, upcomingGoal = UpcomingGoal(2027), goalPrompt = 2027)
    }

    private fun january() {
        time = Instant.parse("2027-01-02T12:00:00Z")
        service.stats = someStats.copy(today = "2027-01-02", year = ReadingStats.Year(2027), yearGoal = null, goalPrompt = 2027)
    }

    @Test fun `in December it asks for next year's, and says when that starts`() {
        december()
        show(CARD)
        page.onNode(isHeading() and hasText(CARD)).assertExists()
        appears("Pick a number of books, pages or hours for the year. It starts January 1.")
        page.everyTargetIsBigEnough()
        button("Set a goal").press()
        appears("Reading goal")
        appears("Starts January 1.")
        assertFalse("this year's isn't what it asks for", has(hasText("2026")))
        button("Save").press()
        goes("Reading goal")
        goes(CARD)
        assertEquals(listOf("setYearGoal 2027 12 books"), saves)
    }

    @Test fun `in January it's for the year that began, and closing the sheet leaves the card`() {
        january()
        show(CARD)
        appears("Pick a number of books, pages or hours for the year, and we'll tell you if you're on pace.")
        button("Set a goal").press()
        appears("Counts books marked finished this year.")
        called("Cancel").press()
        goes("Counts books marked finished this year.")
        appears(CARD)
        assertEquals(emptyList<String>(), saves)
    }

    @Test fun `closed it's gone at once, for that year on all your devices`() {
        january()
        show(CARD)
        called("Hide reading goal card").press()
        goes(CARD)
        until { saves == listOf("closeGoalPrompt 2027") }
        // Then the week has its own way to set one.
        appears("Set a goal")
    }

    @Test fun `when closing it didn't save it's back, and says so`() {
        january()
        show(CARD)
        service.before = { if (it.startsWith("closeGoalPrompt")) throw BackendError(500, "", "") }
        called("Hide reading goal card").press()
        appears("That didn't save")
        appears(CARD)
    }

    @Test fun `while it asks the week doesn't, and a goal you have still shows`() {
        january()
        show(CARD)
        appears("This week")
        assertEquals(1, page.onAllNodes(hasText("Set a goal")).fetchSemanticsNodes().size)
        assertFalse(has(says("See your goals")))
        page.everyTargetIsBigEnough()
    }

    @Test fun `in December this year's goal stays with the week`() {
        service.stats = someStats.copy(upcomingGoal = UpcomingGoal(2027), goalPrompt = 2027)
        show(CARD)
        assertTrue(has(says("23 of 24 books in 2026")) && has(says("See your goals")))
    }

    @Test fun `it comes before everything else Home asks`() {
        january()
        service.friendIds = emptyList()
        service.clubs = emptyList()
        service.invitation = Invitation(hasLogged = true, done = false)
        show(CARD)
        until { store.lists.value != null && "invitation" in asked }
        assertFalse(has(says("Reading's better together")))
        called("Hide reading goal card").press()
        appears("Reading's better together")
        assertFalse(has(says(CARD)))
    }

    @Test fun `nothing else is asked before it's known whether it asks`() {
        january()
        service.friendIds = emptyList()
        service.clubs = emptyList()
        service.invitation = Invitation(hasLogged = true, done = false)
        val answer = CompletableDeferred<Unit>()
        service.before = { if (it.startsWith("stats")) answer.await() }
        show("Arrange Home")
        until { store.lists.value != null && "invitation" in asked }
        assertFalse(has(says("Reading's better together")))
        answer.complete(Unit)
        appears(CARD)
    }

    @Test fun `in the other ten months nothing waits for it`() {
        time = Instant.parse("2027-03-02T12:00:00Z")
        service.friendIds = emptyList()
        service.clubs = emptyList()
        service.invitation = Invitation(hasLogged = true, done = false)
        service.before = { if (it.startsWith("stats")) awaitCancellation() }
        show("Arrange Home")
        appears("Reading's better together")
    }

    @Test fun `what the phone kept from January doesn't ask in March`() {
        january()
        time = Instant.parse("2027-03-02T12:00:00Z")
        show()
        assertFalse(has(says(CARD)))
        appears("Set a goal")
    }

    @Test @Config(qualifiers = "w320dp-h640dp-xhdpi", fontScale = 2f)
    fun `with large text on a small phone all of it is there`() {
        january()
        show(CARD)
        button("Set a goal").performScrollTo()
        page.everyTargetIsBigEnough()
    }

    private companion object {
        const val CARD = "Set your 2027 reading goal"
    }
}
