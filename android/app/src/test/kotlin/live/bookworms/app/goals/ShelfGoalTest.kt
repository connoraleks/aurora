package live.bookworms.app.goals

import androidx.compose.foundation.layout.size
import androidx.compose.runtime.getValue
import androidx.compose.ui.semantics.SemanticsProperties
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.test.assertIsNotEnabled
import androidx.compose.ui.test.assertIsOff
import androidx.compose.ui.test.assertIsOn
import androidx.compose.ui.test.hasClickAction
import androidx.compose.ui.test.hasContentDescription
import androidx.compose.ui.test.hasSetTextAction
import androidx.compose.ui.test.hasText
import androidx.compose.ui.test.isHeading
import androidx.compose.ui.test.isToggleable
import androidx.compose.ui.test.onLast
import androidx.compose.ui.test.onNodeWithText
import androidx.compose.ui.test.performClick
import androidx.compose.ui.test.performScrollTo
import androidx.compose.ui.test.performTextReplacement
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.launch
import live.bookworms.app.data.BackendError
import live.bookworms.app.data.MyShelf
import live.bookworms.app.design.everyTargetIsBigEnough
import live.bookworms.app.library.row
import live.bookworms.app.stats.someStats
import live.bookworms.rules.ShelfGoal
import org.junit.Assert.assertEquals
import org.junit.Test
import org.robolectric.RuntimeEnvironment
import org.robolectric.annotation.Config

/** "Books to read" on the Goals page. */
class ShelfGoalTest : OnGoalsPage() {
    private val changes get() = service.asked.filter { "ShelfGoal" in it }

    init {
        service.books = listOf(
            row("Emma", "want_to_read", id = "e"), row("Piranesi", percent = 41.0, id = "p"), row("Dracula", "finished", 100.0, id = "d"), row("Walden", "want_to_read", id = "w"), row("Ulysses", "did_not_finish", 12.0, id = "u"),
        )
        service.mine = listOf(MyShelf("s1", "Winter reading", null, listOf("e", "p", "d", "u")), MyShelf("s2", "Cozy", null, listOf("w")), MyShelf("s3", "Nothing here"))
        service.stats = someStats.copy(shelfGoals = listOf(ShelfGoal("s1", "2027-03-20")))
    }

    private fun box(says: String) = page.onNode(isToggleable() and hasContentDescription(says))
    private fun hasDay() = page.onNode(isToggleable() and hasText("Finish by a day"))
    private fun boxes() = page.onAllNodes(isToggleable() and hasContentDescription("", substring = true)).fetchSemanticsNodes().map { it.config[SemanticsProperties.ContentDescription].single() }
    private fun name(words: String) = page.onNode(hasSetTextAction() and hasText("Name the list")).performTextReplacement(words)
    private fun open(button: String) {
        appears("Books to read")
        called(button).performScrollTo().performClick()
    }
    private fun new(says: String = "Add a list") {
        appears(says)
        button(says).performScrollTo().performClick()
        appears("Name the list")
    }

    // The card

    @Test fun `each list says how it's going`() {
        show()
        appears("Winter reading")
        assertEquals(listOf("Finish by", "Books to read"), listOf("Finish by", "Books to read").sortedBy { heading(it).place().top })
        page.onNode(hasText("Winter reading") and hasText("1 of 4 finished, by March 20")).assertExists()
        page.onNodeWithText("One every 3 weeks gets you there").assertExists()
        // Finished ones first, then what you're reading.
        val covers = listOf("Dracula, finished", "Piranesi", "Emma", "Ulysses").map { called(it).performScrollTo().place().left }
        assertEquals(covers.sorted(), covers)
        page.everyTargetIsBigEnough()
        called("Dracula, finished").performClick()
        assertEquals(listOf("book-d"), opened)
    }

    @Test fun `a long list shows eight covers and how many more there are`() {
        service.books = List(11) { row("Book $it", "want_to_read", id = "b$it") }
        service.mine = listOf(MyShelf("s1", "Winter reading", null, List(11) { "b$it" }))
        show()
        appears("Winter reading")
        called("Book 7").assertExists()
        page.onNode(hasContentDescription("Book 8")).assertDoesNotExist()
        page.onNode(hasContentDescription("and 3 more")).assertExists()
    }

    @Test fun `without a list it says what one is for`() {
        service.stats = someStats
        show()
        appears("Pick the books you want to read next, or use one of your shelves, and watch the list fill up.")
        button("Pick books").assertExists()
        isGone("Add a list")
    }

    @Test fun `without a book there's nothing to pick`() {
        service.books = emptyList()
        service.mine = emptyList()
        service.stats = someStats
        show()
        appears("Add some books to your library, then pick the ones you want to read.")
        isGone("Pick books")
    }

    @Test fun `a goal whose shelf is gone is left out`() {
        service.stats = someStats.copy(shelfGoals = listOf(ShelfGoal("gone")))
        show()
        appears("Pick the books you want to read next")
    }

    @Test fun `shelves that can't be had say so`() {
        service.before = { if (it == "shelves") throw BackendError(503, "", "") }
        show()
        appears("Couldn't load your shelves. Check your connection and try again.")
        isGone("Pick books")
        service.before = {}
        button("Try again").performScrollTo().performClick()
        appears("Winter reading")
    }

    // A new list

    @Test fun `books you pick become a shelf with a goal`() {
        show()
        new()
        until { page.onAllNodes(isHeading() and hasText("Books to read")).fetchSemanticsNodes().size == 2 }
        // Reading now, then want to read. What's done isn't ahead anymore.
        assertEquals(listOf("Piranesi, Ana Writer", "Emma, Ana Writer", "Walden, Ana Writer"), boxes())
        page.onNodeWithText("It becomes a shelf in your library. Friends who can see your library see the shelf, but not your goal.").assertExists()
        button("Save").assertIsNotEnabled()
        box("Walden, Ana Writer").performScrollTo().performClick()
        box("Emma, Ana Writer").performScrollTo().performClick()
        appears("Books (2)")
        hasDay().performScrollTo().assertIsOff().performClick()
        called("Finish by: Jan 28, 2027").assertExists()
        page.onNodeWithText("One every 2 weeks gets you there").assertExists()
        page.everyTargetIsBigEnough()
        button("Save").performClick()
        appears("Give the shelf a name.")
        name(" Spring  reading ")
        button("Save").performClick()
        goes("Name the list")
        assertEquals(listOf("saveShelfGoal null Spring reading w,e 2027-01-28"), changes.map { it.replace("e,w", "w,e") })
        appears("Spring reading")
        page.onNode(hasText("Spring reading") and hasText("0 of 2 finished, by January 28")).assertExists()
    }

    @Test fun `a name you have is taken`() {
        show()
        new()
        box("Emma, Ana Writer").performScrollTo().performClick()
        name("winter reading")
        button("Save").performClick()
        appears("You already have a shelf with that name.")
        assertEquals(emptyList<String>(), changes)
        name("Spring reading")
        isGone("You already have a shelf with that name.")
    }

    @Test fun `a list whose answer got lost can be saved again under its name`() {
        show()
        new()
        box("Emma, Ana Writer").performScrollTo().performClick()
        name("Spring reading")
        val lost = BackendError(null, "offline", "")
        service.after = {
            if (it == "saveShelfGoal") {
                service.before = { throw lost }
                throw lost
            }
        }
        button("Save").performClick()
        appears("Check your connection")
        service.before = {}
        service.after = {}
        // It was made, and by now the phone has heard of it.
        CoroutineScope(Dispatchers.Main).launch { shelves.load() }
        until { shelves.all.value.orEmpty().any { it.name == "Spring reading" } }
        button("Save").performClick()
        goes("Name the list")
        assertEquals(1, service.mine.count { it.name == "Spring reading" })
    }

    @Test fun `everything on a shelf you have`() {
        show()
        new()
        called("Which books: Books I pick").performClick()
        appears("Everything on Cozy")
        // One with a goal has one, and an empty one has nothing to read.
        isGone("Everything on Winter reading")
        isGone("Everything on Nothing here")
        button("Everything on Cozy").performClick()
        goes("Name the list")
        assertEquals(emptyList<String>(), boxes())
        button("Save").performClick()
        goes("Which books")
        assertEquals(listOf("saveShelfGoal s2 null null null"), changes)
        appears("0 of 1 finished")
    }

    @Test fun `leaving asks when something was picked or written`() {
        show()
        new()
        box("Emma, Ana Writer").performScrollTo().performClick()
        called("Cancel").performClick()
        appears("Save your changes?")
        // It still needs a name.
        page.onAllNodes(hasClickAction() and hasText("Save")).onLast().performClick()
        appears("Give the shelf a name.")
        goes("Save your changes?")
        box("Emma, Ana Writer").performScrollTo().performClick()
        name("Spring")
        // It couldn't be saved like this.
        called("Cancel").performClick()
        appears("Discard what you wrote?")
        button("Discard").performClick()
        goes("Name the list")
        assertEquals(emptyList<String>(), changes)
    }

    @Test fun `more than ten books can be searched`() {
        service.books += List(80) { row("Volume $it", "want_to_read", author = "Bo Quill", id = "v$it") }
        show()
        new()
        assertEquals(60, boxes().size)
        page.onNodeWithText("Type a title or an author to find the others.").assertExists()
        val search = page.onNode(hasSetTextAction() and hasText("Search your library"))
        search.performScrollTo().performTextReplacement("volume 79")
        until { boxes() == listOf("Volume 79, Bo Quill") }
        box("Volume 79, Bo Quill").performScrollTo().performClick()
        search.performTextReplacement("zzz")
        appears("No matches in your library.")
        // What you picked stays picked.
        page.onNodeWithText("Books (1)").assertExists()
    }

    @Test fun `with nothing ahead there's nothing to pick`() {
        service.books = service.books.filter { it.id == "d" }
        service.stats = someStats
        show()
        new("Pick books")
        appears("Add books to Want to read and they show up here.")
    }

    // One you have

    @Test fun `its books are ticked, and one more goes on`() {
        show()
        open("Change Winter reading")
        appears("Remove the goal")
        isGone("Name the list")
        isGone("Which books")
        assertEquals(listOf("Emma, Ana Writer", "Piranesi, Ana Writer", "Dracula, Finished", "Ulysses, Ana Writer", "Walden, Ana Writer"), boxes())
        box("Dracula, Finished").assertIsOn()
        box("Walden, Ana Writer").performScrollTo().performClick()
        box("Emma, Ana Writer").performScrollTo().performClick()
        hasDay().performScrollTo().assertIsOn().performClick()
        button("Save").performClick()
        goes("Remove the goal")
        assertEquals(listOf("saveShelfGoal s1 null w,p,d,u null"), changes)
        appears("1 of 4 finished")
    }

    @Test fun `saving it as it was changes nothing`() {
        show()
        open("Change Winter reading")
        appears("Remove the goal")
        button("Save").performClick()
        goes("Remove the goal")
        assertEquals(emptyList<String>(), changes)
    }

    @Test fun `the goal goes, the shelf stays`() {
        show()
        open("Change Winter reading")
        appears("The shelf and its books stay in your library.")
        button("Remove the goal").performScrollTo().performClick()
        goes("Remove the goal")
        assertEquals(listOf("removeShelfGoal s1"), changes)
        appears("Pick the books you want to read next")
        assertEquals(3, service.mine.size)
    }

    @Test fun `a book that left your library is told, and saving again goes on without it`() {
        show()
        new()
        name("Spring reading")
        box("Emma, Ana Writer").performScrollTo().performClick()
        box("Walden, Ana Writer").performScrollTo().performClick()
        service.books = service.books.filter { it.id != "e" }
        button("Save").performClick()
        appears(Goals.BOOK_GONE)
        appears("Books (1)")
        button("Save").performClick()
        goes("Name the list")
        assertEquals("saveShelfGoal null Spring reading w null", changes.last())
    }

    @Test fun `turning the phone keeps what you picked and wrote`() {
        show()
        new()
        name("Spring")
        box("Emma, Ana Writer").performScrollTo().performClick()
        turn.emulateSavedInstanceStateRestore()
        appears("Books (1)")
        box("Emma, Ana Writer").assertIsOn()
        page.onNode(hasSetTextAction() and hasText("Spring")).assertExists()
    }

    @Test @Config(qualifiers = "w320dp-h600dp-xhdpi")
    fun `at the largest text on a small phone everything can still be pressed`() {
        RuntimeEnvironment.setFontScale(2f)
        show()
        appears("Winter reading")
        page.everyTargetIsBigEnough()
        open("Change Winter reading")
        appears("Remove the goal")
        page.everyTargetIsBigEnough()
    }
}
