package live.bookworms.app.clubs

import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.SemanticsActions
import androidx.compose.ui.semantics.SemanticsProperties
import androidx.compose.ui.state.ToggleableState
import androidx.compose.ui.test.assertIsEnabled
import androidx.compose.ui.test.assertIsNotEnabled
import androidx.compose.ui.test.hasClickAction
import androidx.compose.ui.test.hasContentDescription
import androidx.compose.ui.test.hasSetTextAction
import androidx.compose.ui.test.hasText
import androidx.compose.ui.test.onLast
import androidx.compose.ui.test.longClick
import androidx.compose.ui.test.performTextReplacement
import androidx.compose.ui.test.performTouchInput
import androidx.test.espresso.Espresso
import kotlinx.coroutines.CompletableDeferred
import live.bookworms.app.data.ME
import live.bookworms.app.data.Poll
import live.bookworms.app.design.everyTargetIsBigEnough
import live.bookworms.rules.ClubRole
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test
import org.robolectric.annotation.Config

/** What a club asks itself, and asking it. */
class PollsPageTest : OnTide() {
    private val model by lazy { PollsModel(service, club, store, "tide", ME, notes) { time } }

    init {
        service.withPolls()
    }

    private fun all() {
        inRoom { PollsPage(model, club, ME, clubDoors) { opened += "back" } }
        appears("Polls")
    }

    private fun said(id: String) = service.polls.getValue("tide").find { it.id == id }
    private fun option(label: String) = page.onNode(hasText(label) and hasClickAction())
    private fun config(label: String) = option(label).fetchSemanticsNode().config
    private fun change(id: String, change: (Poll) -> Poll?) { service.polls += "tide" to service.polls.getValue("tide").mapNotNull { if (it.id == id) change(it) else it } }
    private fun options() = page.onAllNodes(hasContentDescription("Poll options"))
    private fun field(name: String) = page.onNode(hasSetTextAction() and hasText(name))
    private fun write(name: String, words: String) = field(name).performTextReplacement(words)
    private fun form() {
        all()
        appears("What should I bring?")
        button("Start a poll").press()
        appears("New poll")
    }

    // All of them

    @Test fun `each says who asked, how many you may pick and how many voted`() {
        all()
        appears("Hardcover or paperback?")
        for (words in listOf("When should we meet in February?", "Ana Reyes", "Pick any", "Pick one", "Pick one · Closed", "2 people voted", "1 person voted", "3 people voted")) assertTrue(words, has(hasText(words)))
        button("Ana Reyes").press()
        assertEquals(listOf("person ana_reads"), opened)
        page.everyTargetIsBigEnough()
    }

    @Test fun `TalkBack hears what each answer is, and how many want it`() {
        all()
        appears("Paperback")
        assertEquals(Role.Checkbox to ToggleableState.Off, config("Saturday afternoons").let { it[SemanticsProperties.Role] to it[SemanticsProperties.ToggleableState] })
        assertEquals(Role.RadioButton to false, config("Cheese").let { it[SemanticsProperties.Role] to it[SemanticsProperties.Selected] })
        assertEquals(true, config("Paperback")[SemanticsProperties.Selected])
        assertEquals(listOf("Saturday afternoons", "2 votes"), config("Saturday afternoons")[SemanticsProperties.Text].map { it.text })
        assertEquals(listOf("Cheese", "1 vote"), config("Cheese")[SemanticsProperties.Text].map { it.text })
        assertEquals(listOf("Cake", "0 votes"), config("Cake")[SemanticsProperties.Text].map { it.text })
        option("Paperback").assertIsNotEnabled()
    }

    @Test fun `a tap votes, and another takes it back`() {
        all()
        appears("Cheese")
        option("Cake").press()
        until { said("p-cake")?.picksOf(ME) == setOf("p-cake-0") }
        assertEquals(true, config("Cake")[SemanticsProperties.Selected])
        option("Sunday evenings").press()
        option("A weeknight").press()
        until { said("p-when")?.picksOf(ME) == setOf("p-when-1", "p-when-2") }
        option("Cake").press()
        until { said("p-cake")?.picksOf(ME) == emptySet<String>() }
        assertEquals(false, config("Cake")[SemanticsProperties.Selected])
    }

    @Test fun `without any it says what to ask`() {
        service.polls = emptyMap()
        all()
        appears("No polls yet")
        assertTrue(has(hasText("Ask the club anything: when to meet, snacks, the next genre.")))
    }

    @Test fun `without a connection it says so, and keeps what it had`() {
        fails("polls", lost)
        all()
        appears("You're not connected. Connect to see polls.")
        service.before = {}
        button("Try again").press()
        appears("What should I bring?")
        fails("polls", broken)
        later { model.load() }
        appears("these polls")
        assertTrue(has(hasText("What should I bring?")))
    }

    @Test fun `out of the club there's nothing of it`() {
        service.clubs = emptyList()
        service.clubPages = emptyMap()
        all()
        appears("Club not found")
        assertFalse(has(hasText("Start a poll")))
    }

    // Looking after them

    @Test fun `who asked may close and delete it, and who runs the club any`() {
        role(ClubRole.Member)
        all()
        appears("What should I bring?")
        until { options().fetchSemanticsNodes().size == 1 }
        role(ClubRole.Admin)
        later { model.load() }
        until { options().fetchSemanticsNodes().size == 3 }
        options()[2].press()
        appears("Delete poll")
        assertFalse("it's closed already", has(hasText("Close poll")))
    }

    @Test fun `closing takes no question`() {
        all()
        appears("What should I bring?")
        options()[1].press()
        pick("Close poll")
        until { said("p-cake")?.closedAt != null }
        until { page.onAllNodes(hasText("Pick one · Closed")).fetchSemanticsNodes().size == 2 }
        option("Cake").assertIsNotEnabled()
    }

    @Test fun `deleting asks first`() {
        all()
        appears("What should I bring?")
        options()[1].press()
        pick("Delete poll")
        appears("Delete this poll?")
        assertTrue(has(hasText("Its votes go with it.")))
        dialog("Cancel").press()
        assertEquals(3, service.polls.getValue("tide").size)
        options()[1].press()
        pick("Delete poll")
        appears("Delete this poll?")
        dialog("Delete poll").press()
        goes("What should I bring?")
        assertEquals(listOf("deletePoll p-cake"), asked("deletePoll"))
    }

    @Test fun `holding one opens the same menu, and only for who may`() {
        role(ClubRole.Member)
        all()
        appears("What should I bring?")
        until { options().fetchSemanticsNodes().size == 1 }
        page.onNode(hasText("When should we meet in February?")).performTouchInput { longClick() }
        page.waitForIdle()
        assertFalse(has(hasText("Close poll")))
        page.onNode(hasText("What should I bring?")).performTouchInput { longClick() }
        appears("Close poll")
    }

    @Test fun `what can't be done is said`() {
        fails("closePoll", broken)
        all()
        appears("What should I bring?")
        options()[1].press()
        pick("Close poll")
        appears("Couldn't close the poll.")
        dialog("OK").press()
        goes("Couldn't close the poll.")
        fails("closePoll", lost)
        options()[1].press()
        pick("Close poll")
        appears("You're offline.")
    }

    // Asking

    @Test fun `it takes a question and two answers`() {
        form()
        button("Create").assertIsNotEnabled()
        write("Question", "Snacks?")
        write("Option 1", "Yes")
        button("Create").assertIsNotEnabled()
        write("Option 3", "No")
        button("Create").assertIsEnabled()
        write("Question", "  ")
        button("Create").assertIsNotEnabled()
        write("Question", "Snacks?")
        option("Allow picking more than one").press()
        button("Create").press()
        goes("New poll")
        assertEquals(listOf("createPoll tide Snacks? [Yes, No] true"), asked("createPoll"))
        assertTrue(has(hasText("Snacks?")))
    }

    @Test fun `there's room for ten answers`() {
        form()
        for (at in 4..10) {
            button("Add option").press()
            appears("Option $at")
        }
        assertFalse(has(hasText("Add option")))
        page.everyTargetIsBigEnough()
    }

    @Test fun `too many letters are said, and not cut`() {
        form()
        write("Question", "a".repeat(301))
        write("Option 1", "b".repeat(121))
        write("Option 2", "No")
        appears("That's 301 characters. This can have 300.")
        appears("That's 121 characters. This can have 120.")
        button("Create").assertIsNotEnabled()
        write("Question", "a".repeat(300))
        goes("That's 301 characters.")
        button("Create").assertIsNotEnabled()
        write("Option 1", "b".repeat(120))
        button("Create").assertIsEnabled()
    }

    @Test fun `what fails stays written`() {
        fails("createPoll", broken)
        form()
        write("Question", "Snacks?")
        write("Option 1", "Yes")
        write("Option 2", "No")
        button("Create").press()
        appears("Couldn't create the poll. Try again.")
        service.before = {}
        button("Create").press()
        goes("New poll")
        assertEquals(1, service.polls.getValue("tide").count { it.question == "Snacks?" })
    }

    @Test fun `two taps start one`() {
        val held = CompletableDeferred<Unit>()
        service.before = { if (it.startsWith("createPoll")) held.await() }
        form()
        write("Question", "Snacks?")
        write("Option 1", "Yes")
        write("Option 2", "No")
        val create = button("Create").fetchSemanticsNode().config[SemanticsActions.OnClick].action!!
        page.runOnUiThread { repeat(2) { create() } }
        held.complete(Unit)
        goes("New poll")
        assertEquals(1, asked("createPoll").size)
    }

    @Test fun `what's written isn't thrown away unasked, also when the phone turns`() {
        form()
        called("Cancel").press()
        goes("New poll")
        button("Start a poll").press()
        appears("New poll")
        button("Add option").press()
        write("Option 4", "Maybe")
        turn.emulateSavedInstanceStateRestore()
        appears("Maybe")
        page.runOnUiThread { Espresso.pressBackUnconditionally() }
        appears("Discard what you wrote?")
        page.onAllNodes(hasText("Discard") and hasClickAction()).onLast().press()
        goes("New poll")
        button("Start a poll").press()
        appears("New poll")
        assertFalse("a new one is empty", has(hasText("Maybe")))
    }

    @Test @Config(fontScale = 2f) fun `large words leave room for the longest`() {
        change("p-cake") { it.copy(question = "a word ".repeat(42).trim(), options = it.options.map { option -> option.copy(label = "an answer ".repeat(12).trim()) }) }
        all()
        appears("a word a word")
        page.everyTargetIsBigEnough()
    }
}
