package live.bookworms.app.book

import androidx.activity.ComponentActivity
import androidx.activity.compose.setContent
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.verticalScroll
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.ui.Modifier
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.test.assertIsDisplayed
import androidx.compose.ui.test.hasClickAction
import androidx.compose.ui.test.hasContentDescription
import androidx.compose.ui.test.hasText
import androidx.compose.ui.test.isHeading
import androidx.compose.ui.test.junit4.v2.createAndroidComposeRule
import androidx.compose.ui.test.onNodeWithText
import androidx.compose.ui.test.performClick
import androidx.compose.ui.test.performScrollTo
import kotlinx.coroutines.flow.drop
import live.bookworms.app.design.BookWormsTheme
import live.bookworms.app.design.everyTargetIsBigEnough
import live.bookworms.app.library.Note
import live.bookworms.app.library.row
import live.bookworms.app.usage.Counted
import live.bookworms.app.usage.LocalCounts
import live.bookworms.rules.GetACopy
import live.bookworms.rules.Screen
import org.junit.Assert.assertEquals
import org.junit.Rule
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.Shadows.shadowOf
import org.robolectric.annotation.Config

@RunWith(RobolectricTestRunner::class)
@Config(qualifiers = "w411dp-h891dp-xhdpi")
class GetACopyTest {
    @get:Rule val page = createAndroidComposeRule<ComponentActivity>()

    private fun link(id: String, name: String, detail: String, tag: String, tone: String = "plain") = GetACopy.Link(id, name, name.take(2), detail, "https://$id.example/q", tag, tone)
    private val card = GetACopy(
        GetACopy.Note("good", "Free to read.", "This book is in the public domain in the US.", purchase = false),
        listOf(
            GetACopy.Group("free", "Free", purchase = false, links = listOf(link("gutenberg", "Project Gutenberg", "Ebook · download the EPUB there", "Free", "good"))),
            GetACopy.Group("library", "Borrow from your library", purchase = false, GetACopy.Note("plain", null, "Read or listen in the library's app and log your progress here.", purchase = false), listOf(link("libby", "Libby", "Searches OverDrive's site", "Library card"))),
            GetACopy.Group("audiobook", "Audiobook", links = listOf(link("libro", "Libro.fm", "Every audiobook is DRM-free", "DRM-free", "good"))),
            GetACopy.Group("ebook", "Ebook", links = listOf(link("kobo", "Kobo", "Biggest catalog", "Check store", "warn"), link("shop", "Bookshop.org", "Supports local bookshops", "Check store", "warn"))),
        ),
        foldPurchases = true,
    )
    private val problems = mutableListOf<String>()
    private val counted = Counted(Screen.Book)

    private fun put(card: GetACopy, short: Boolean = true) = page.setContent {
        CompositionLocalProvider(LocalCounts provides counted) {
            BookWormsTheme { Column(Modifier.verticalScroll(rememberScrollState())) { if (short) GetACopyCard(card, null, problems::add) else GetACopyRow(card, null, problems::add) } }
        }
    }
    private fun named(name: String) = page.onNode(hasClickAction() and hasContentDescription(name))
    private fun button(name: String) = page.onNode(hasClickAction() and hasText(name))

    @Test fun `free copies and the library, and nothing about buying`() {
        put(card.shown(shops = false)!!)
        page.onNodeWithText("Free to read. This book is in the public domain in the US.").assertIsDisplayed()
        for (heading in listOf("Get a copy", "FREE", "BORROW FROM YOUR LIBRARY")) page.onNode(isHeading() and hasText(heading)).assertExists()
        page.onNodeWithText("Buy another edition").assertDoesNotExist()
        page.onNodeWithText("Opens the store's site").assertDoesNotExist()
        page.onNodeWithText("Kobo").assertDoesNotExist()
        named("Libby. Searches OverDrive's site. Library card.").performScrollTo().performClick()
        assertEquals("https://libby.example/q", shadowOf(page.activity).nextStartedActivity.dataString)
        assertEquals(listOf("Store.opened · libby"), counted.signals)
        assertEquals(emptyList<String>(), problems)
        page.everyTargetIsBigEnough()
    }

    @Test fun `with shops, they wait behind a line when it's free to read`() {
        put(card.shown(shops = true)!!)
        page.onNodeWithText("Kobo").assertDoesNotExist()
        page.onNodeWithText("3 stores").assertExists()
        page.onNode(hasClickAction() and hasText("Buy another edition")).performScrollTo().performClick()
        named("Kobo. Biggest catalog. Check store.").assertExists()
    }

    @Test fun `with shops, the first two, then all of them`() {
        put(card.copy(note = null, groups = card.groups.drop(1), foldPurchases = false).shown(shops = true)!!)
        page.onNodeWithText("Opens the store's site").assertExists()
        page.onNodeWithText("Libro.fm").assertExists()
        page.onNodeWithText("Kobo").assertExists()
        page.onNodeWithText("Bookshop.org").assertDoesNotExist()
        button("All 3 stores").performScrollTo().performClick()
        page.onNodeWithText("Bookshop.org").assertExists()
        page.onNode(isHeading() and hasText("EBOOK")).assertExists()
    }

    @Test fun `as a row it says what's in it, and opens`() {
        put(card.shown(shops = false)!!, short = false)
        page.onNodeWithText("Libby").assertDoesNotExist()
        page.onNode(hasClickAction() and hasText("Free copies")).performClick()
        page.onNodeWithText("Libby").assertExists()
    }

    private val printed = card.copy(groups = card.groups + GetACopy.Group(
        "print", "Print book", links = listOf(GetACopy.Link("bookshop", "Bookshop.org", "B", "Supports local bookshops", "https://bookshop.org/book/9781635577808", "Buy")), footnote = "Book Worms doesn't sell books; you buy from the store.",
    )).shown(shops = false, print = true)!!

    @Test fun `the print book is the one shop, with who sells it under it`() {
        put(printed)
        page.onNode(isHeading() and hasText("PRINT BOOK")).assertExists()
        page.onNodeWithText("Book Worms doesn't sell books; you buy from the store.").assertExists()
        for (words in listOf("Buy another edition", "Opens the store's site", "STORES", "Kobo")) page.onNodeWithText(words).assertDoesNotExist()
        named("Bookshop.org. Supports local bookshops. Buy.").performScrollTo().performClick()
        assertEquals("https://bookshop.org/book/9781635577808", shadowOf(page.activity).nextStartedActivity.dataString)
        assertEquals(listOf("Store.opened · bookshop"), counted.signals)
        page.everyTargetIsBigEnough()
    }

    @Test fun `what a row holds`() {
        assertEquals("Free copies and the print book", rowWords(printed))
        assertEquals("Libraries and the print book", rowWords(printed.copy(groups = printed.groups.drop(1))))
        assertEquals("The print book", rowWords(printed.copy(groups = printed.groups.takeLast(1))))
        val library = card.copy(groups = card.groups.filter { it.isLibrary })
        assertEquals("Free copies", rowWords(card.shown(shops = false)!!))
        assertEquals("Stores and free copies", rowWords(card.shown(shops = true)!!))
        assertEquals("Libraries", rowWords(library))
        assertEquals("Libraries and stores", rowWords(card.copy(groups = card.groups.drop(1))))
        assertEquals("Stores", rowWords(card.copy(groups = card.groups.drop(2))))
    }
}
