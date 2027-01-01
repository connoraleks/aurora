package live.bookworms.app.clubs

import androidx.compose.ui.semantics.SemanticsProperties
import androidx.compose.ui.test.assertIsEnabled
import androidx.compose.ui.test.assertIsNotEnabled
import androidx.compose.ui.test.hasClickAction
import androidx.compose.ui.test.hasText
import androidx.compose.ui.test.isSelectable
import androidx.compose.ui.test.onLast
import androidx.compose.ui.test.performTextClearance
import kotlinx.coroutines.CompletableDeferred
import live.bookworms.app.data.GoalRow
import live.bookworms.app.data.ME
import live.bookworms.app.design.everyTargetIsBigEnough
import live.bookworms.rules.ClubGoal
import live.bookworms.rules.ClubGoal.Kind
import live.bookworms.rules.ClubRole
import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Test
import org.robolectric.annotation.Config

/** The page of a club's goal, and the sheet that sets it. */
class ClubGoalPageTest : OnGoal() {
    private fun row(name: String) = page.onNode(hasClickAction() and hasText(name))
    private fun words(name: String) = row(name).fetchSemanticsNode().config[SemanticsProperties.Text].map { it.text }
    private fun kind(name: String) = page.onNode(isSelectable() and hasText(name))

    /** The one that answers a question lies over the sheet's. */
    private fun sure(name: String) = page.onAllNodes(hasText(name) and hasClickAction()).onLast().press()

    private fun sheet(button: String = "Change the goal") {
        appears(button)
        button(button).press()
        appears("Books finished")
    }

    // The page

    @Test fun `how far the club is, how that's going and what's from you`() {
        open()
        for (line in listOf("2026 club goal", "60 books together in 2026", "18 of 60 books", "12 books behind pace. About 6.9 a month gets you there.", "4 books from you", ClubGoal.RULES)) appears(line)
        assertTrue(has(hasText("30%")))
        without("2027")
        button("TIDEWATER").press()
        assertEquals(listOf("club tide"), opened)
        page.everyTargetIsBigEnough()
    }

    @Test fun `who adds to it, the most first`() {
        open()
        appears("3 of 4 members")
        assertEquals(listOf("Ana Reyes", "9 books"), words("Ana Reyes"))
        assertEquals(listOf("You", "4 books"), words("You"))
        row("Ana Reyes").press()
        assertEquals(listOf("person ana_reads"), opened)
    }

    @Test fun `who you can't see isn't named`() {
        open(SIXTY.copy(leaders = emptyList()))
        appears("Members you can see haven't added to it yet.")
    }

    @Test fun `nobody has added to it`() {
        open(SIXTY.copy(goal = SIXTY.goal!!.copy(progress = 0), leaders = emptyList(), contributors = 0, mine = 0))
        appears("Nobody has added to it yet. Log some reading and you'll be first.")
        appears("0 of 4 members")
        without("from you")
    }

    @Test fun `who keeps their reading to themselves isn't told they added nothing`() {
        open(SIXTY.copy(mine = null))
        appears("18 of 60 books")
        without("from you")
    }

    @Test fun `without a goal a member is told whom to ask`() {
        open { service.goals = emptyMap(); role(ClubRole.Member) }
        appears("Your club hasn't set a 2026 goal yet. The owner or an admin can set one.")
        appears("No goal yet")
        appears("Ask your club's owner or an admin to set one. Your reading will count from January 1.")
        without("Set the goal")
        without("Who's adding")
    }

    @Test fun `a member can't change it`() {
        open { role(ClubRole.Member) }
        appears("18 of 60 books")
        without("Change the goal")
    }

    @Test fun `a year that's over stays as it was`() {
        year = 2025
        open(SIXTY, GoalRow(2025, ClubGoal.Goal(Kind.Books, 40, 38, 2025), members = 4, contributors = 2))
        appears("2025 club goal")
        appears("The year ended 2 books short.")
        without("Change the goal")
    }

    @Test fun `in December there's next year's under it`() {
        open(day = "2026-12-20")
        appears("2027 starts January 1")
        sheet("Set a 2027 goal")
        appears("2027 club goal")
        button("Save").press()
        goes("Books finished")
        assertEquals("48 books", set(2027))
        appears("2027 goal: 48 books")
        called("Change the 2027 goal").press()
        appears("Books in 2027")
        assertEquals("48", reads())
    }

    @Test fun `a member sees next year's once it's set`() {
        open(SIXTY, PAGES, day = "2026-12-20") { role(ClubRole.Member) }
        appears("2027 goal: 50,000 pages")
        without("Change")
    }

    @Test fun `says when nobody could be asked, and keeps what it had`() {
        open { fails("clubGoal", lost) }
        appears("You're not connected. Connect to see the goal.")
        service.before = {}
        button("Try again").press()
        appears("18 of 60 books")
        fails("clubGoal", broken)
        later { model.load() }
        appears("These may be out of date. Couldn't load this goal.")
        appears("18 of 60 books")
    }

    @Test fun `who isn't in the club finds none`() {
        open { service.clubs = service.clubs.filter { it.id != "tide" }; service.clubPages = emptyMap() }
        appears("Goal not found")
        appears("You may have left this club.")
    }

    @Test fun `it goes with the sheet when you're out of the club`() {
        open()
        sheet()
        service.clubs = service.clubs.filter { it.id != "tide" }
        service.clubPages = emptyMap()
        later { model.load() }
        appears("Goal not found")
        without("Books finished")
    }

    // Setting it

    @Test fun `the first one starts from a book a month for everyone`() {
        open { service.goals = emptyMap() }
        appears("Pick a number of books or pages for 2026 and everyone's reading adds to it.")
        sheet("Set the goal")
        appears("About a book a month each is 48 for 4 members.")
        assertEquals("48", reads())
        without("Remove the goal")
        called("More, Books in 2026").press()
        button("Save").press()
        goes("Books finished")
        assertEquals("49 books", set(2026))
        appears("0 of 49 books")
    }

    @Test fun `books and pages keep a number each`() {
        open()
        sheet()
        assertEquals("60", reads())
        type("70")
        kind("Pages read").press()
        appears("About 300 pages a month each is 14,500 for 4 members.")
        assertEquals("14,500", reads())
        called("Less, Pages in 2026").press()
        assertEquals("14,000", reads())
        kind("Books finished").press()
        assertEquals("70", reads())
        kind("Pages read").press()
        assertEquals("14,000", reads())
        page.everyTargetIsBigEnough()
        button("Save").press()
        goes("Books finished")
        assertEquals("14,000 pages", set(2026))
    }

    @Test fun `a number it can't be isn't saved`() {
        open()
        sheet()
        number().performTextClearance()
        button("Save").assertIsNotEnabled()
        type("5001")
        button("Save").assertIsNotEnabled()
        appears("Pick 5,000 or fewer.")
        kind("Pages read").press()
        type("99")
        appears("Pick 100 or more.")
        button("Save").assertIsNotEnabled()
        type("5000000")
        button("Save").assertIsEnabled()
    }

    @Test fun `a number that isn't saved asks before it goes, and stays when the phone turns`() {
        open()
        sheet()
        type("75")
        turn.emulateSavedInstanceStateRestore()
        appears("Books finished")
        assertEquals("75", reads())
        called("Cancel").press()
        appears("Save your changes?")
        sure("Discard")
        goes("Books finished")
        assertEquals("60 books", set(2026))
        // Nothing was changed this time.
        sheet()
        assertEquals("60", reads())
        called("Cancel").press()
        goes("Books finished")
    }

    @Test fun `a save that fails stays in the sheet`() {
        open()
        sheet()
        type("75")
        fails("setClubGoal", broken)
        button("Save").press()
        appears("Couldn't save the goal. Try again.")
        assertEquals("75", reads())
        service.before = {}
        button("Save").press()
        goes("Books finished")
        assertEquals("75 books", set(2026))
    }

    @Test fun `a second tap while it saves does nothing`() {
        open()
        sheet()
        type("75")
        val held = CompletableDeferred<Unit>()
        service.before = { if (it.startsWith("setClubGoal")) held.await() }
        service.asked.clear()
        val save = button("Save").fetchSemanticsNode().config[androidx.compose.ui.semantics.SemanticsActions.OnClick].action!!
        page.runOnUiThread { save(); save() }
        held.complete(Unit)
        goes("Books finished")
        assertEquals(1, asked("setClubGoal").size)
    }

    @Test fun `taking it away asks first`() {
        open()
        sheet()
        button("Remove the goal").press()
        appears("Remove the 2026 goal?")
        appears("What everyone has read so far still counts if you set one again.")
        sure("Cancel")
        goes("Remove the 2026 goal?")
        assertEquals("60 books", set(2026))
        button("Remove the goal").press()
        appears("Remove the 2026 goal?")
        sure("Remove")
        goes("Books finished")
        assertEquals(null, set(2026))
        appears("Set the goal")
    }

    @Test @Config(fontScale = 2f, qualifiers = "w320dp-h700dp-xhdpi")
    fun `fits the largest text on a narrow phone`() {
        open(GoalRow(2026, ClubGoal.Goal(Kind.Pages, 5_000_000, 4_999_999, 2026), 1_200, 1_100, 1_234_567, leaders = listOf(GoalRow.Added(ME, 1_234_567), GoalRow.Added("leo", 1))))
        appears("4,999,999 of 5,000,000 pages")
        assertTrue(has(hasText("99%")))
        assertEquals(listOf("Leo Park", "1 page"), words("Leo Park"))
        page.everyTargetIsBigEnough()
        sheet()
        assertEquals("5,000,000", reads())
        page.everyTargetIsBigEnough()
    }
}
