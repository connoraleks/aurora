package live.bookworms.app.friends

import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.ui.semantics.SemanticsActions
import androidx.compose.ui.semantics.SemanticsProperties
import androidx.compose.ui.test.SemanticsMatcher
import androidx.compose.ui.test.assertIsDisplayed
import androidx.compose.ui.test.assertIsEnabled
import androidx.compose.ui.test.assertIsNotEnabled
import androidx.compose.ui.test.hasAnyAncestor
import androidx.compose.ui.test.hasClickAction
import androidx.compose.ui.test.hasContentDescription
import androidx.compose.ui.test.hasText
import androidx.compose.ui.test.isDialog
import androidx.compose.ui.test.isHeading
import androidx.compose.ui.test.isPopup
import androidx.compose.ui.test.onFirst
import androidx.compose.ui.test.performClick
import androidx.compose.ui.test.performScrollTo
import androidx.compose.ui.test.performSemanticsAction
import androidx.test.espresso.Espresso
import java.time.ZoneOffset
import kotlinx.coroutines.CompletableDeferred
import live.bookworms.app.data.BackendError
import live.bookworms.app.data.ME
import live.bookworms.app.data.ShelfRow
import live.bookworms.app.design.everyTargetIsBigEnough
import live.bookworms.app.library.Layout
import live.bookworms.app.library.LocalBookMenu
import live.bookworms.app.library.pretendMenu
import live.bookworms.app.library.row
import live.bookworms.app.share.PictureFiles
import live.bookworms.app.share.PictureStudio
import live.bookworms.app.shell.TheirStackKey
import live.bookworms.app.usage.Counted
import live.bookworms.app.usage.LocalCounts
import live.bookworms.rules.BookGift
import live.bookworms.rules.Screen
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test
import org.robolectric.Shadows.shadowOf
import org.robolectric.annotation.Config

private const val TITLE = "Piranesi"
private const val ROW = "Print book, Bookshop.org. Your message is printed on the packing slip."
private const val FAILED = "Couldn't load the stores. Check your connection and try again."

/** A book a friend wants to read can be given to them, from the menu on their page. */
class GiveBookTest : OnPeople() {
    private val counted = Counted()
    private val models = mutableMapOf<String, PersonModel>()
    private val nowhere = PersonDoors({ opened += "book $it" }, { _, _, _ -> }, {}, { _, _ -> }, {}, {}, {}, {}, {}, {})
    private val gifts get() = service.asked.filter { it.startsWith("gift") }

    private fun model(id: String) = models.getOrPut(id) { PersonModel(service, store, copies, ME, "${id}_reads", { ZoneOffset.UTC }) { time } }

    private fun wants(vararg more: ShelfRow) {
        service.anaShows { it.copy(books = it.books + row(TITLE, "want_to_read", author = "Susanna Clarke") + more) }
        service.gift = giftOf()
    }

    private fun show(id: String = "ana", own: (String) -> ShelfRow? = { null }, layout: Layout = Layout.Covers) {
        model(id).show(layout)
        shows {
            CompositionLocalProvider(LocalBookMenu provides pretendMenu { opened += it }, LocalCounts provides counted) {
                PersonPage(model(id), store, AuthorPhotos(service), quotes, PictureStudio(service, PictureFiles(page.activity), copies, ME), nowhere, true, own, {}) {}
            }
        }
    }

    private val held = SemanticsMatcher.keyIsDefined(SemanticsActions.OnLongClick)
    private fun hold(title: String) {
        to(title)
        page.onNode(held and hasContentDescription(title, substring = true)).performSemanticsAction(SemanticsActions.OnLongClick)
        page.onNode(hasText("Share") and hasAnyAncestor(isPopup())).assertExists()
    }
    private fun menu() = page.onAllNodes(hasClickAction() and hasAnyAncestor(isPopup())).fetchSemanticsNodes().map { it.config[SemanticsProperties.Text].first().text }
    private val choice = hasText("Give to Ana") and hasClickAction() and hasAnyAncestor(isPopup())
    private fun noted(words: String) = until { has(choice and hasText(words)) }
    private fun closeMenu() {
        Espresso.pressBackUnconditionally()
        until { !has(hasAnyAncestor(isPopup())) }
    }

    @Test fun `it's in the short menu before Share, and opens how to send it`() {
        wants()
        show()
        hold(TITLE)
        assertEquals(listOf("Want to read", "Reading now", "Read", "Recommend to a friend", "Give to Ana", "Share"), menu())
        noted("Print book · Bookshop.org")
        page.onNode(choice).performClick()
        appears("Pick how to give it")
        page.onNode(isHeading() and hasText("Give to Ana") and hasAnyAncestor(isDialog())).assertExists()
        appears("Susanna Clarke · Ana wants to read this")
        appears("Ana isn't told you looked. You buy from the store.")
        page.everyTargetIsBigEnough()
        page.onNode(hasClickAction() and hasContentDescription(ROW)).performClick()
        assertEquals("https://bookshop.org/book/9781635577808", shadowOf(page.activity).nextStartedActivity.dataString)
        assertEquals(listOf("Store.opened · bookshop"), counted.signals)
        assertTrue(counted.screens.toString(), Screen.GiveABook in counted.screens)
        // There's nothing in it to cancel.
        page.onNode(hasClickAction() and hasContentDescription("Close")).assertExists()
        // Once for the menu, and once more as it's picked.
        assertEquals(List(2) { "gift book-$TITLE to ana_reads" }, gifts)
    }

    @Test fun `it's in the menu of your own copy too, before Share`() {
        wants()
        show(own = { id -> row(TITLE, "want_to_read").copy(id = "mine").takeIf { it.bookId == id } })
        hold(TITLE)
        val all = menu()
        assertEquals(listOf("Recommend to a friend", "Give to Ana", "Share"), all.subList(all.indexOf("Share") - 2, all.indexOf("Share") + 1))
    }

    @Test fun `so it is behind the dots of a list, and on a stack of theirs`() {
        wants()
        models["ana"] = PersonModel(service, store, copies, ME, "ana_reads", { ZoneOffset.UTC }) { time }
        service.anaShows { it.copy(stacks = mapOf("s" to "Soon"), books = it.books + row(TITLE, "want_to_read").copy(stackId = "s", stackPlace = 1) + row("Emma", "finished").copy(id = "e2", stackId = "s", stackPlace = 2)) }
        shows {
            CompositionLocalProvider(LocalBookMenu provides pretendMenu { opened += it }) { TheirStackPage(TheirStackKey("ana_reads", stackId = "s", layout = Layout.List), model("ana"), { null }, {}) {} }
        }
        appears(TITLE)
        called("More options for $TITLE").performClick()
        noted("Print book · Bookshop.org")
        closeMenu()
        called("More options for Emma").performClick()
        assertFalse(has(choice))
        assertEquals(1, gifts.size)
    }

    @Test fun `nobody is asked before a menu opens, and then once`() {
        wants()
        val answer = CompletableDeferred<Unit>()
        show()
        to(TITLE)
        assertEquals(emptyList<String>(), gifts)
        service.before = { if (it.startsWith("gift")) answer.await() }
        hold(TITLE)
        noted("Looking for a print edition")
        page.onNode(choice).assertIsNotEnabled()
        closeMenu()
        hold(TITLE)
        assertEquals(1, gifts.size)
        answer.complete(Unit)
        noted("Print book · Bookshop.org")
        page.onNode(choice).assertIsEnabled()
        closeMenu()
        hold(TITLE)
        noted("Print book · Bookshop.org")
        assertEquals(1, gifts.size)
    }

    @Test fun `without a print edition it says so`() {
        wants()
        service.gift = BookGift(footnote = "x")
        show()
        hold(TITLE)
        noted("No print edition found")
        page.onNode(choice).assertIsNotEnabled()
    }

    @Test fun `nothing but the page of a printed book is led to`() {
        wants()
        service.gift = giftOf("https://libro.fm/search?q=piranesi")
        show()
        hold(TITLE)
        noted("No print edition found")
    }

    @Test fun `one they took off their list says that, and is asked for again`() {
        wants()
        service.gift = null
        show()
        hold(TITLE)
        noted("Not on their list anymore")
        page.onNode(choice).assertIsNotEnabled()
        service.gift = giftOf()
        closeMenu()
        hold(TITLE)
        noted("Print book · Bookshop.org")
    }

    @Test fun `one they took off their list since the menu was opened isn't sold`() {
        wants()
        show()
        hold(TITLE)
        noted("Print book · Bookshop.org")
        service.gift = null
        page.onNode(choice).performClick()
        appears("Not on their list anymore.")
        assertFalse(has(hasContentDescription(ROW)))
    }

    @Test fun `what's known stays while it's asked again, and when nobody can say`() {
        wants()
        show()
        hold(TITLE)
        noted("Print book · Bookshop.org")
        val answer = CompletableDeferred<Unit>()
        service.before = { if (it.startsWith("gift")) { answer.await(); throw lost } }
        page.onNode(choice).performClick()
        appears("Pick how to give it")
        assertTrue(has(hasContentDescription(ROW)))
        answer.complete(Unit)
        page.waitForIdle()
        assertTrue(has(hasContentDescription(ROW)))
        assertFalse(has(hasText(FAILED)))
    }

    @Test fun `when nobody could say, it can be tried again`() {
        wants()
        service.before = { if (it.startsWith("gift")) throw lost }
        show()
        hold(TITLE)
        noted("Couldn't load the stores")
        page.onNode(choice).performClick()
        appears(FAILED)
        service.before = {}
        dialog("Try again").performClick()
        until { has(hasContentDescription(ROW)) }
        assertFalse(has(hasText(FAILED)))
    }

    @Test fun `what's found out later than the menu stands in the sheet too`() {
        wants()
        service.before = { if (it.startsWith("gift")) throw BackendError(503, "website", "no") }
        show()
        hold(TITLE)
        noted("Couldn't load the stores")
        service.before = {}
        service.gift = BookGift()
        page.onNode(choice).performClick()
        appears("No print edition found.")
    }

    @Test fun `the sheet stays when the phone turns, and comes back after Android closed the app`() {
        wants()
        show()
        hold(TITLE)
        noted("Print book · Bookshop.org")
        page.onNode(choice).performClick()
        appears("Pick how to give it")
        turn.emulateSavedInstanceStateRestore()
        until { has(hasContentDescription(ROW)) }
        assertEquals(2, gifts.size)
        models.clear()
        turn.emulateSavedInstanceStateRestore()
        until { has(hasContentDescription(ROW)) }
        appears("Susanna Clarke · Ana wants to read this")
        assertEquals(3, gifts.size)
    }

    private fun hasNone(title: String) {
        hold(title)
        assertFalse(menu().toString(), menu().any { it.startsWith("Give to") })
        closeMenu()
    }

    @Test fun `a book they read or finished, and a comic, can't be given`() {
        wants()
        show()
        listOf("The Salt Road", "Emma", "Saga").forEach(::hasNone)
        assertEquals(emptyList<String>(), gifts)
    }

    @Test fun `nor by who isn't their friend`() {
        wants()
        service.friendIds -= "ana"
        show()
        hasNone(TITLE)
        assertEquals(emptyList<String>(), gifts)
    }

    @Test @Config(qualifiers = "en-rGB-w411dp-h891dp-xhdpi") fun `nor outside the US`() {
        wants()
        show()
        hasNone(TITLE)
        assertEquals(emptyList<String>(), gifts)
    }

    @Test @Config(qualifiers = "w320dp-h640dp-xhdpi", fontScale = 2f) fun `all of it is there on a small phone with large words`() {
        wants()
        show()
        hold(TITLE)
        noted("Print book · Bookshop.org")
        page.onNode(choice).performScrollTo().performClick()
        until { has(hasContentDescription(ROW)) }
        page.onNode(hasContentDescription(ROW)).performScrollTo().assertIsDisplayed()
        page.onAllNodes(hasText("Ana isn't told you looked. You buy from the store.")).onFirst().performScrollTo().assertIsDisplayed()
    }
}
