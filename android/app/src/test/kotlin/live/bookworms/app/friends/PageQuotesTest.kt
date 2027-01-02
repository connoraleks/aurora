package live.bookworms.app.friends

import android.content.ClipboardManager
import androidx.compose.ui.semantics.SemanticsActions
import androidx.compose.ui.semantics.SemanticsProperties
import androidx.compose.ui.semantics.getOrNull
import androidx.compose.ui.test.assertIsDisplayed
import androidx.compose.ui.test.hasAnyAncestor
import androidx.compose.ui.test.hasClickAction
import androidx.compose.ui.test.hasContentDescription
import androidx.compose.ui.test.hasSetTextAction
import androidx.compose.ui.test.hasText
import androidx.compose.ui.test.isPopup
import androidx.compose.ui.test.isSelectable
import androidx.compose.ui.test.onFirst
import androidx.compose.ui.test.performClick
import androidx.compose.ui.test.performScrollTo
import androidx.compose.ui.test.performSemanticsAction
import androidx.compose.ui.test.performTextReplacement
import java.time.ZoneOffset
import live.bookworms.app.data.BackendError
import live.bookworms.app.data.BookQuotes
import live.bookworms.app.data.ME
import live.bookworms.app.data.PageQuote
import live.bookworms.app.data.SavedQuote
import live.bookworms.app.data.Someone
import live.bookworms.app.data.TheirQuotes
import live.bookworms.app.data.TheirReading
import live.bookworms.app.design.everyTargetIsBigEnough
import live.bookworms.app.library.row
import live.bookworms.app.share.PictureFiles
import live.bookworms.app.share.PictureStudio
import live.bookworms.rules.PagePanels
import live.bookworms.rules.Panel
import live.bookworms.rules.Person
import live.bookworms.rules.SpaceBook
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

/** The lines somebody saved, on their page. */
class PageQuotesTest : OnPeople() {
    private val studio by lazy { PictureStudio(service, PictureFiles(page.activity), copies, ME) }
    private val photos by lazy { AuthorPhotos(service) }
    private val ways = PersonDoors(book = { opened += "book $it" }, stack = { _, _, _ -> }, numbers = {}, finished = { _, _ -> }, author = {}, trophies = {}, person = {}, club = { opened += "club $it" }, shelf = {}, message = {})
    private val models = mutableMapOf<String, PersonModel>()

    private val salt = SpaceBook("salt", "The Salt Road", listOf("Ines Duarte"))
    private val emma = SpaceBook("emma", "Emma", listOf("Jane Austen"))
    private val tide = SavedQuote("q1", "ana", "Oh shit, the tide.", "Shit!", 10.0, "The harbor", username = "ana_reads", displayName = "Ana Reyes", pinned = true)
    private val badly = SavedQuote("q2", "ana", "Badly done!", percent = 72.0)

    private fun open(username: String, yours: OwnPage? = null) = shows {
        PersonPage(models.getOrPut(username) { PersonModel(service, store, copies, ME, username, { ZoneOffset.UTC }) { time } }, store, photos, quotes, studio, ways, true, { null }, {}, yours) {}
    }

    private fun anas(quotes: TheirQuotes, hidden: List<Panel> = emptyList()) {
        service.anaShows { it.copy(quotes = quotes) }
        service.people = service.people.map { if (it.person.id == "ana") it.copy(space = it.space.copy(showsBooks = true, panels = PagePanels(hidden = hidden))) else it }
        open("ana_reads")
        to("Ana's bookcase")
    }

    private val mine = SavedQuote("m1", ME, "Beware.", "A shiver", 12.0, "Statues", mine = true, username = "sam", displayName = "Sam")
    private val secret = SavedQuote("m2", ME, "Hush.", visibility = "private", mine = true)

    /** Your own page, with these on it. The book has them too. */
    private fun yours(vararg all: SavedQuote) {
        service.people += Someone(Person(ME, "sam", "Sam"), seesShelf = true).let { it.copy(space = it.space.copy(showsBooks = true)) }
        service.readings += ME to TheirReading(listOf(row("Emma", "reading", 40.0)), quotes = TheirQuotes(all.map { PageQuote(it, emma) }, all.size))
        service.quotes = BookQuotes(all.toList())
        open("sam", OwnPage(worn = false, toTop = 0, again = {}, privacy = {}, goals = {}, stats = {}, themeBook = {}, moves, change = {}))
        to("Your quotes")
    }

    private fun offered(): List<String> {
        page.waitForIdle()
        return page.onAllNodes(hasClickAction() and hasAnyAncestor(isPopup())).fetchSemanticsNodes().mapNotNull { node -> node.config.getOrNull(SemanticsProperties.Text)?.joinToString("") { it.text } }
    }
    private fun menu(words: String): List<String> {
        to(words)
        to("Quote options")
        page.onAllNodes(hasContentDescription("Quote options")).onFirst().performClick()
        return offered()
    }
    private fun asked(what: String) = service.asked.filter { it.startsWith(what) }

    // Theirs

    @Test fun `the last they saved, how many there are, and where the rest is`() {
        anas(TheirQuotes(listOf(PageQuote(tide, salt), PageQuote(badly, emma)), total = 4, locked = 2))
        to("Ana's quotes")
        page.onNode(hasText("4")).assertExists()
        to("“Oh s•••, the tide.”")
        for (words in listOf("S•••!", "The harbor · 10%", "Pinned")) page.onNode(hasText(words)).assertExists()
        to("“Badly done!”")
        to("2 more on their books' pages. 2 more are from further on in books you're reading.")
        page.everyTargetIsBigEnough()
        to("the tide")
        assertTrue("Whose they are is said once, at the top", page.onAllNodes(hasText("Ana Reyes")).fetchSemanticsNodes().size <= 1)
    }

    @Test fun `its book's name leads there`() {
        anas(TheirQuotes(listOf(PageQuote(tide, salt)), 1))
        to("“Oh s•••, the tide.”")
        page.onNode(hasClickAction() and hasText("The Salt Road")).performSemanticsAction(SemanticsActions.OnClick)
        assertEquals(listOf("book salt"), opened)
        assertFalse(has(says("more on their books' pages")))
    }

    @Test fun `one of a book you haven't started waits for a tap`() {
        anas(TheirQuotes(listOf(PageQuote(tide.copy(covered = true), salt)), 1))
        to("A quote from a book you haven't started.")
        assertFalse(has(says("the tide")))
        assertFalse(has(hasContentDescription("Quote options")))
        page.onNode(hasClickAction() and hasText("The Salt Road")).assertExists()
        page.everyTargetIsBigEnough()
        to("Tap to reveal").performClick()
        appears("“Oh s•••, the tide.”")
    }

    @Test fun `with all of them further on, only how many`() {
        anas(TheirQuotes(locked = 1))
        to("Ana's quotes")
        to("1 more is from further on in a book you're reading.")
        assertFalse(has(hasText("0")))
    }

    @Test fun `somebody who saved none has nothing about it`() {
        anas(TheirQuotes())
        nowhere(says("quotes"))
    }

    @Test fun `nor somebody who hid it`() {
        anas(TheirQuotes(listOf(PageQuote(tide, salt)), 1), hidden = listOf(Panel.Quotes))
        nowhere(says("Ana's quotes"))
    }

    @Test fun `what you can do with theirs`() {
        anas(TheirQuotes(listOf(PageQuote(tide, salt)), 1))
        assertEquals(listOf("Share", "Share as picture", "Copy", "Report"), menu("the tide"))
        pick("Copy")
        assertEquals("“Oh shit, the tide.”\nInes Duarte, The Salt Road", page.activity.getSystemService(ClipboardManager::class.java).primaryClip!!.getItemAt(0).text.toString())
        menu("the tide")
        pick("Share as picture")
        until { asked("picture").isNotEmpty() }
        assertTrue(asked("picture").single(), "Quote(body=Oh shit, the tide., title=The Salt Road, author=Ines Duarte," in asked("picture").single() && "bookId=salt" in asked("picture").single())
        turn.emulateSavedInstanceStateRestore()
        appears("Share as picture")
        called("Close").performClick()
        goes("Share as picture")
        menu("the tide")
        pick("Report")
        appears("Report quote")
        page.onNode(isSelectable() and hasText("Spam")).performScrollTo().performClick()
        button("Send report").performScrollTo().performClick()
        appears("Reported. Thanks.")
        assertEquals(1, asked("reportQuote q1").size)
    }

    // Your own

    @Test fun `with none of your own it says where they come from`() {
        yours()
        to("Lines you save from your books show here. Add one from any book's page. Pin up to three favorites to the top.")
    }

    @Test fun `what's offered for yours`() {
        yours(mine)
        assertEquals(listOf("Share", "Share as picture", "Copy", "Edit", "Pin to profile", "Delete"), menu("Beware."))
    }

    @Test fun `one that's only yours can't be pinned`() {
        yours(secret)
        assertEquals(listOf("Share", "Share as picture", "Copy", "Edit", "Delete"), menu("Hush."))
        to("Only me").assertIsDisplayed()
    }

    @Test fun `one that's pinned shows so once the page has it`() {
        yours(mine)
        val pinned = service.readings.getValue(ME).let { it.copy(quotes = it.quotes.copy(quotes = listOf(PageQuote(mine.copy(pinned = true), emma)))) }
        service.after = { if (it == "pinQuote m1 true") service.readings += ME to pinned }
        menu("Beware.")
        pick("Pin to profile")
        appears("Pinned")
        assertTrue("Unpin" in menu("Beware."))
    }

    @Test fun `one that couldn't be pinned stays as it was, and says why`() {
        yours(mine)
        service.before = { if (it.startsWith("pinQuote")) throw BackendError(400, "P0001", "You can pin up to 3 quotes.", forReader = "You can pin up to 3 quotes.") }
        menu("Beware.")
        pick("Pin to profile")
        appears("You can pin up to 3 quotes.")
        assertFalse(has(hasText("Pinned")))
    }

    @Test fun `a changed one is saved to its book, and the page asked again`() {
        yours(mine)
        menu("Beware.")
        pick("Edit")
        appears("Edit quote")
        page.onNode(hasSetTextAction() and hasText("Beware.")).performTextReplacement("Beware, traveler.")
        service.after = { if (it.startsWith("changeQuote m1")) service.readings += ME to service.readings.getValue(ME).copy(quotes = TheirQuotes(listOf(PageQuote(mine.copy(body = "Beware, traveler."), emma)), 1)) }
        button("Save").performClick()
        goes("Edit quote")
        appears("“Beware, traveler.”")
        assertEquals(1, asked("changeQuote m1").size)
    }

    @Test fun `one is deleted once you're sure`() {
        yours(mine)
        service.after = { if (it == "deleteQuote m1") service.readings += ME to service.readings.getValue(ME).copy(quotes = TheirQuotes()) }
        menu("Beware.")
        pick("Delete")
        appears("Delete this quote?")
        assertTrue(asked("deleteQuote").isEmpty())
        dialog("Delete").performClick()
        goes("“Beware.”")
        assertEquals(1, asked("deleteQuote m1").size)
    }
}
