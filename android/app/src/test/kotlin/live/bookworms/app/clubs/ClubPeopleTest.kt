package live.bookworms.app.clubs

import androidx.compose.ui.semantics.SemanticsActions
import androidx.compose.ui.test.hasContentDescription
import androidx.compose.ui.test.hasText
import androidx.compose.ui.test.isHeading
import androidx.compose.ui.test.performClick
import androidx.compose.ui.test.performSemanticsAction
import java.time.ZoneOffset
import kotlinx.coroutines.CompletableDeferred
import live.bookworms.app.data.BackendError
import live.bookworms.app.data.ME
import live.bookworms.app.design.everyTargetIsBigEnough
import live.bookworms.rules.ClubRole
import live.bookworms.rules.Race
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test
import org.robolectric.annotation.Config

/** Everyone in a club, and who read most this week. */
class ClubPeopleTest : OnClubs() {
    private val model by lazy { ClubModel(service, yourClubs, copies, ME, "tide") { ZoneOffset.UTC } }

    private fun show() = onClubs { ClubPeople(model, ME, clubDoors) { opened += "back" } }
    private fun top(words: String) = page.onNode(says(words)).fetchSemanticsNode().boundsInRoot.top
    private fun fails(question: String, error: BackendError = BackendError(500, "XX000", "no")) {
        service.before = { if (it.startsWith(question)) throw error }
    }

    @Test fun `who runs it can invite people, and a member can't`() {
        show()
        appears("Members")
        button("Invite").performSemanticsAction(SemanticsActions.OnClick)
        button("Manage").performSemanticsAction(SemanticsActions.OnClick)
        assertEquals(listOf("invite to tide", "settings of tide"), opened)
        service.clubPages = service.clubPages.mapValues { (_, club) -> club.copy(role = ClubRole.Member) }
        later { model.load() }
        until { !has(hasText("Invite")) && !has(hasText("Manage")) }
    }

    @Test fun `its members with their username and what they are`() {
        show()
        appears("Members")
        for (words in listOf("People", "4 members", "@ana_reads", "Owner", "Admin", "Former member")) assertTrue(words, has(hasText(words)))
        assertFalse("nobody is told that they're only a member", has(hasText("Member")))
        page.onNode(hasText("Leo Park") and hasText("@leo_reads")).performSemanticsAction(SemanticsActions.OnClick)
        assertEquals(listOf("person leo_reads"), opened)
        assertFalse(page.onNode(hasText("Former member")).fetchSemanticsNode().config.contains(SemanticsActions.OnClick))
        page.everyTargetIsBigEnough()
    }

    @Test fun `who read most this week comes first, and TalkBack hears one line of each`() {
        show()
        appears("Leaderboard")
        assertTrue(has(hasText("This week")))
        assertTrue(has(hasContentDescription("1, Ana, 5 of 7 days, 12-day streak, 31 books this year")))
        assertTrue(has(hasContentDescription("2, You, 3 of 7 days, 1-day streak, 1 book this year")))
        assertTrue(has(hasContentDescription("3, Leo, 0 of 7 days, no streak, 0 books this year")))
        assertTrue(top("1, Ana") < top("2, You") && top("2, You") < top("3, Leo"))
        page.onNode(says("1, Ana")).performSemanticsAction(SemanticsActions.OnClick)
        assertEquals(listOf("person ana_reads"), opened)
        assertTrue("clubWeeks tide Z" in service.asked)
    }

    @Test fun `who left isn't in it anymore, though their week still came`() {
        service.weeks = service.weeks.mapValues { (_, all) -> all + Race.Week("gone", 7, 1, 9) }
        show()
        appears("Leaderboard")
        assertFalse(has(says("7 of 7 days")))
        assertTrue(has(says("1, Ana")))
    }

    @Test fun `nobody has read yet`() {
        service.weeks = emptyMap()
        show()
        appears("Nobody has logged any reading yet.")
    }

    @Test fun `a leaderboard that can't be asked isn't said to be empty`() {
        fails("clubWeeks")
        show()
        appears("Couldn't load the leaderboard.")
        assertFalse(has(hasText("Nobody has logged any reading yet.")))
        assertTrue("the members are there", has(hasText("Leo Park")))
        service.before = {}
        button("Try again").performClick()
        until { has(says("1, Ana")) }
        assertFalse(has(hasText("Couldn't load the leaderboard.")))
    }

    @Test fun `the week it had stays when the next one can't be asked`() {
        show()
        until { has(says("1, Ana")) }
        fails("clubWeeks", BackendError(null, "offline", ""))
        later { model.loadBoard() }
        appears("These may be out of date. You're not connected.")
        assertTrue(has(says("1, Ana")))
    }

    @Test fun `while the week is on its way it says neither`() {
        val hold = CompletableDeferred<Unit>()
        service.before = { if (it.startsWith("clubWeeks")) hold.await() }
        show()
        appears("Leaderboard")
        assertFalse(has(hasText("Nobody has logged any reading yet.")) || has(hasText("Couldn't load the leaderboard.")))
        hold.complete(Unit)
        until { has(says("1, Ana")) }
    }

    @Test fun `you were taken out of it while it was open`() {
        show()
        appears("Leo Park")
        service.clubs = service.clubs.filter { it.id != "tide" }
        later { model.load() }
        appears("Club not found")
        assertFalse("nobody of it is left on the page", has(hasText("Leo Park")) || has(says("1, Ana")))
    }

    @Test fun `when the club can't be asked it says so, and can be tried again`() {
        fails("club")
        show()
        appears("Couldn't load this club.")
        service.before = {}
        button("Try again").performClick()
        appears("Leo Park")
        until { has(says("1, Ana")) }
    }

    @Config(qualifiers = "w320dp-h640dp-xhdpi", fontScale = 2f)
    @Test fun `with large text the numbers stand under the name, in words`() {
        show()
        appears("5 of 7 days · 12-day streak · 31 books this year")
        assertTrue(has(isHeading() and hasText("Leaderboard")))
        page.everyTargetIsBigEnough()
    }
}
