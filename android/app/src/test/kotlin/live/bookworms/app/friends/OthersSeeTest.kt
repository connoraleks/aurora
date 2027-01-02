package live.bookworms.app.friends

import androidx.compose.ui.semantics.SemanticsActions
import androidx.compose.ui.semantics.SemanticsProperties
import androidx.compose.ui.test.SemanticsMatcher
import androidx.compose.ui.test.SemanticsNodeInteraction
import androidx.compose.ui.test.assertIsNotEnabled
import androidx.compose.ui.test.assertIsOff
import androidx.compose.ui.test.assertIsOn
import androidx.compose.ui.test.assertIsSelected
import androidx.compose.ui.test.hasAnyAncestor
import androidx.compose.ui.test.hasClickAction
import androidx.compose.ui.test.hasText
import androidx.compose.ui.test.isDialog
import androidx.compose.ui.test.isSelectable
import androidx.compose.ui.test.isToggleable
import androidx.compose.ui.test.performClick
import androidx.compose.ui.test.performSemanticsAction
import java.time.ZoneOffset
import kotlinx.coroutines.CompletableDeferred
import live.bookworms.app.data.BackendError
import live.bookworms.app.data.ME
import live.bookworms.app.data.Me
import live.bookworms.app.design.everyTargetIsBigEnough
import live.bookworms.app.library.BookActions
import live.bookworms.app.library.row
import live.bookworms.app.share.PictureFiles
import live.bookworms.app.share.PictureStudio
import live.bookworms.rules.GroupBy
import live.bookworms.rules.ProfileBookcase
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test


/** How others see your own bookcase, from your page. */
class OthersSeeTest : OnPeople() {
    private val studio by lazy { PictureStudio(service, PictureFiles(page.activity), copies, ME) }
    private val photos by lazy { AuthorPhotos(service) }
    private val ways = PersonDoors(book = { opened += "book $it" }, stack = { _, _, _ -> }, numbers = {}, finished = { _, _ -> }, author = {}, trophies = {}, person = {}, club = { opened += "club $it" }, shelf = {}, message = {})
    private val model by lazy { PersonModel(service, store, copies, ME, "sam", { ZoneOffset.UTC }) { time } }
    private val sent get() = service.asked.filter { it.startsWith("savePageBookcase") }

    init {
        service.me = Me("Sam Reed", "sam")
        service.books = listOf(
            row("Emma", "finished", author = "Jane Austen", finished = "2026-02-01"), row("Persuasion", "finished", author = "Jane Austen", finished = "2025-02-01"),
            row("Dune", "finished", author = "Frank Herbert", finished = "2026-03-02"), row("Whipping Star", "finished", author = "Frank Herbert", finished = "2026-04-02"), row("Saga", "want_to_read"),
        )
    }

    private fun show(yours: Boolean = true) {
        shows {
            PersonPage(model, store, photos, quotes, studio, ways, true, { null }, {}, OwnPage(worn = false, toTop = 0, again = {}, privacy = {}, goals = {}, stats = {}, themeBook = {}, moves) { opened += "change $it" }.takeIf { yours }) {}
        }
        appears("@sam")
    }

    /** The sheet, over the page. */
    private fun sheet() {
        show()
        to("How others see it").performClick()
        appears(TITLE)
    }

    private fun radio(name: String) = page.onNode(isSelectable() and hasText(name))
    private fun switch(name: String) = page.onNode(isToggleable() and says(name))
    private fun pin(name: String) = page.onNode(hasClickAction() and hasText(name) and hasAnyAncestor(isDialog()))
    private fun press(node: SemanticsNodeInteraction) = node.performSemanticsAction(SemanticsActions.OnClick)
    private fun pins() = page.onAllNodes(SemanticsMatcher.keyIsDefined(SemanticsProperties.StateDescription) and hasAnyAncestor(isDialog()) and !isToggleable()).fetchSemanticsNodes()
        .sortedBy { it.boundsInRoot.top }.map { "${it.config[SemanticsProperties.Text].first()}, ${it.config[SemanticsProperties.StateDescription]}" }

    @Test fun `your bookcase says how others see it`() {
        service.pageBookcase = ProfileBookcase(GroupBy.Author, stackSeries = true)
        show()
        to("How others see it: Author · series stacked")
    }

    @Test fun `nobody else's page has it`() {
        show(yours = false)
        nowhere(says("How others see it"))
    }

    @Test fun `it's grouped anew at once, and that's saved by itself`() {
        sheet()
        radio("Status").assertIsSelected()
        assertTrue(has(hasText("Your own Library keeps its own arrangement.")))
        page.everyTargetIsBigEnough()
        val gate = CompletableDeferred<Unit>()
        service.before = { if (it.startsWith("savePageBookcase")) gate.await() }
        press(radio("Author"))
        until { model.view.value!!.sections.any { "Austen" in it.title } }
        radio("Author").assertIsSelected()
        gate.complete(Unit)
        until { service.pageBookcase.arrange == GroupBy.Author }
        assertEquals(listOf("""savePageBookcase {"bookcase_arrange":"author"}"""), sent)
        called("Close").performClick()
        goes(TITLE)
        to("How others see it: Author")
    }

    @Test fun `picking what it is already asks nothing`() {
        sheet()
        press(radio("Status"))
        page.waitForIdle()
        assertEquals(emptyList<String>(), sent)
    }

    @Test fun `without the dates there are no years, and it says why`() {
        service.pageBookcase = ProfileBookcase(GroupBy.Year)
        sheet()
        assertFalse(has(hasText("Needs your reading dates shown")))
        assertTrue(has(says("Your profile shows the years and dates")))
        press(switch("Show when I read each book"))
        appears("No years or dates on your profile's bookcase")
        radio("Status").assertIsSelected()
        radio("Year read").assertIsNotEnabled()
        assertTrue(has(hasText("Needs your reading dates shown")))
        until { sent == listOf("""savePageBookcase {"bookcase_arrange":"status","bookcase_show_dates":false}""") }
    }

    @Test fun `your own page then doesn't show them either`() {
        service.pageBookcase = ProfileBookcase(showDates = false)
        show()
        until { model.view.value != null }
        assertTrue(model.view.value!!.sections.flatMap { it.books }.none { it.row.finishedOn != null })
        assertEquals("they're still yours", "2026-02-01", model.page.value.reading!!.books.first { it.id == "Emma" }.finishedOn)
    }

    @Test fun `series can stand as stacks`() {
        sheet()
        switch("Stack series").assertIsOff()
        press(switch("Stack series"))
        until { sent == listOf("""savePageBookcase {"bookcase_stack_series":true}""") }
        switch("Stack series").assertIsOn()
    }

    @Test fun `what's pinned comes first, in the order it was pinned`() {
        service.pageBookcase = ProfileBookcase(GroupBy.Author)
        sheet()
        until { pins() == listOf("Jane Austen, Not pinned", "Frank Herbert, Not pinned") || pins() == listOf("Frank Herbert, Not pinned", "Jane Austen, Not pinned") }
        val last = pins().last().substringBefore(",")
        press(pin(last))
        until { pins().first() == "$last, Pinned" }
        until { sent.size == 1 }
        until { last.substringAfter(" ") in model.view.value!!.sections.first().title }
        press(pin(last))
        until { service.pageBookcase.pinned.isEmpty() && sent.size == 2 }
        until { pins().none { it.endsWith(", Pinned") } }
    }

    @Test fun `groups that can't be pinned say what can`() {
        sheet()
        appears("Group by series, author or your shelves to pin your favorite groups to the top.")
    }

    @Test fun `a thirteenth isn't pinned`() {
        service.books = ('A'..'M').flatMap { listOf(row("One $it", "finished", author = "Ann ${it}son"), row("Two $it", "finished", author = "Ann ${it}son")) }
        sheet()
        press(radio("Author"))
        until { pins().size == 13 }
        for (i in 'A'..'L') {
            press(pin("Ann ${i}son"))
            until { pins().count { it.endsWith(", Pinned") } == i - 'A' + 1 }
        }
        press(pin("Ann Mson"))
        until { has(hasText("You can pin 12 groups.")) }
        assertTrue(has(hasText("Unpin one first.")))
        button("OK").performClick()
        until { service.pageBookcase.pinned.size == 12 }
        assertEquals(12, pins().count { it.endsWith(", Pinned") })
    }

    @Test fun `what didn't save goes back and says so`() {
        sheet()
        service.before = { if (it.startsWith("savePageBookcase")) throw BackendError(500, "XX000", "no") }
        press(radio("Author"))
        until { has(hasText("That didn't save.")) }
        button("OK").performClick()
        radio("Status").assertIsSelected()
        assertEquals(GroupBy.Status, service.pageBookcase.arrange)
    }

    @Test fun `one that fails after you closed it is told too`() {
        sheet()
        val gate = CompletableDeferred<Unit>()
        service.before = {
            if (it.startsWith("savePageBookcase")) {
                gate.await()
                throw lost
            }
        }
        press(radio("Author"))
        // The sheet grows when the authors come, and its ✕ goes up with it.
        until { pins().size == 2 }
        called("Close").performClick()
        goes(TITLE)
        gate.complete(Unit)
        until { notes.now.value?.text == BookActions.OFFLINE }
    }

    @Test fun `the look is changed from there`() {
        sheet()
        page.onNode(hasClickAction() and says("Shelf style and keepsakes")).performClick()
        until { opened == listOf("change Look") }
    }

    private companion object {
        const val TITLE = "How others see your bookcase"
    }
}
