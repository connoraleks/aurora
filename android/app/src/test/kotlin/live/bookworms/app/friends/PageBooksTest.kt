package live.bookworms.app.friends

import androidx.compose.ui.semantics.SemanticsActions
import androidx.compose.ui.test.assertIsNotEnabled
import androidx.compose.ui.test.assertIsSelected
import androidx.compose.ui.test.hasAnyAncestor
import androidx.compose.ui.test.hasClickAction
import androidx.compose.ui.test.hasContentDescription
import androidx.compose.ui.test.hasSetTextAction
import androidx.compose.ui.test.hasText
import androidx.compose.ui.test.isDialog
import androidx.compose.ui.test.isHeading
import androidx.compose.ui.test.performClick
import androidx.compose.ui.test.performImeAction
import androidx.compose.ui.test.performScrollTo
import androidx.compose.ui.test.performSemanticsAction
import kotlinx.coroutines.CompletableDeferred
import live.bookworms.app.data.MyPage
import live.bookworms.app.data.MyShelf
import live.bookworms.app.design.everyTargetIsBigEnough
import live.bookworms.app.library.row
import live.bookworms.rules.Favorites
import live.bookworms.rules.FoundBook
import live.bookworms.rules.SpaceBook
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

private const val FIND = "Search for a book you love"

/** The steps of Customize your page that are books, names, a review and a shelf. */
class PageBooksTest : OnYourPage() {
    private fun has(vararg titles: String) {
        service.myPage = MyPage(top = titles.map { SpaceBook("book-$it", it, listOf("Ana Writer")) })
    }

    init {
        service.books = listOf(row("Emma", updated = "2026-12-01T10:00:00Z"), row("Dune", updated = "2026-12-20T10:00:00Z"), row("Circe", "want_to_read", updated = "2026-12-10T10:00:00Z"))
        service.found = { q -> if (q == "saga") listOf(FoundBook("Saga", authors = listOf("Brian Vaughan"), openLibraryId = "OL1W", googleBooksId = "g1"), FoundBook("Saga Land", openLibraryId = "OL2W")) else listOf(FoundBook("Emma", authors = listOf("Ana Writer"), shelf = "reading"), FoundBook("Emma in Paris")) }
    }

    // Top 8

    @Test fun `your books by number, moved and taken off`() {
        has("Emma", "Dune", "Circe")
        open(PageStep.Top, "Add a book")
        assertEquals(listOf("1 Emma", "2 Dune", "3 Circe"), moves())
        assertTrue(has(hasText("Up to 8 all-time favorites. Drag the handles to put them in order. People who can see your library see them.")))
        page.everyTargetIsBigEnough()
        called("Move Circe").performClick()
        pick("Move to the top")
        until { moves() == listOf("1 Circe", "2 Emma", "3 Dune") }
        called("Remove Emma").performClick()
        until { moves() == listOf("1 Circe", "2 Dune") }
        assertEquals(listOf("saveTop book-Circe, book-Dune"), save())
    }

    @Test fun `a book is added from your library, and taken off again there`() {
        has("Dune")
        open(PageStep.Top, "Add a book")
        tap("Add a book")
        appears("Favorites, 1 of 8")
        appears("In your library")
        called("Added. Take Dune off your favorites").assertExists()
        called("Add Circe").performClick()
        appears("Favorites, 2 of 8")
        called("Added. Take Dune off your favorites").performClick()
        appears("Favorites, 1 of 8")
        page.everyTargetIsBigEnough()
        called("Close").performClick()
        until { moves() == listOf("1 Circe") }
        assertEquals(listOf("saveTop book-Circe"), save())
    }

    @Test fun `any other book is found too, and doesn't go in your library`() {
        open(PageStep.Top, "Add a book")
        tap("Add a book")
        appears("In your library")
        write(FIND, "saga")
        until { has(isHeading() and hasText("Books")) }
        assertFalse(has(hasText("In your library")))
        assertTrue(has(hasText("Some results powered by Google.")))
        called("Add Saga").performClick()
        appears("Favorites, 1 of 8")
        called("Added. Take Saga off your favorites").assertExists()
        assertEquals(listOf("addToCatalog Saga"), sent)
        called("Close").performClick()
        until { moves() == listOf("1 Saga") }
        assertEquals("saveTop cat-Saga", save().last())
        assertTrue(service.asked.none { it.startsWith("shelve ") })
    }

    @Test fun `a book of yours that's found shows once, as yours`() {
        open(PageStep.Top, "Add a book")
        tap("Add a book")
        appears("In your library")
        write(FIND, "emma")
        until { has(isHeading() and hasText("More books")) }
        assertEquals(1, page.onAllNodes(hasClickAction() and hasContentDescription("Add Emma")).fetchSemanticsNodes().size)
        called("Add Emma in Paris").assertExists()
    }

    @Test fun `the eighth closes it, and then it's full`() {
        has(*(1..7).map { "Book $it" }.toTypedArray())
        open(PageStep.Top, "Add a book")
        tap("Add a book")
        appears("Favorites, 7 of 8")
        called("Add Emma").performClick()
        until { !has(hasText(FIND)) && moves().size == 8 }
        appears("That's all eight. Remove one to swap it out.")
        assertFalse(has(hasText("Add a book")))
    }

    @Test fun `one that can't be added says why, and nothing is added twice`() {
        open(PageStep.Top, "Add a book")
        tap("Add a book")
        appears("In your library")
        write(FIND, "saga")
        until { has(hasContentDescription("Add Saga")) }
        service.before = { if (it.startsWith("addToCatalog")) throw lost }
        called("Add Saga").performClick()
        until { has(hasText("You're offline.") and hasAnyAncestor(isDialog())) }
        page.onNode(hasClickAction() and hasText("OK")).performClick()
        val gate = CompletableDeferred<Unit>()
        service.before = { if (it.startsWith("addToCatalog")) gate.await() }
        service.asked.clear()
        called("Add Saga").performClick()
        until { has(hasContentDescription("Adding Saga")) }
        called("Adding Saga").assertIsNotEnabled()
        gate.complete(Unit)
        appears("Favorites, 1 of 8")
        assertEquals(1, service.asked.count { it == "addToCatalog Saga" })
    }

    @Test fun `one still on its way comes when the finder is closed, and saving waits for it`() {
        has("Emma")
        open(PageStep.Top, "Add a book")
        tap("Add a book")
        appears("In your library")
        write(FIND, "saga")
        until { has(hasContentDescription("Add Saga")) }
        val gate = CompletableDeferred<Unit>()
        service.before = { if (it.startsWith("addToCatalog")) gate.await() }
        called("Add Saga").performClick()
        until { has(hasContentDescription("Adding Saga")) }
        called("Close").performClick()
        until { !has(hasSetTextAction()) }
        page.onNode(hasClickAction() and hasText("Save")).assertIsNotEnabled()
        gate.complete(Unit)
        until { moves() == listOf("1 Emma", "2 Saga") }
        assertEquals("saveTop book-Emma, cat-Saga", save().last())
    }

    @Test fun `turning the phone doesn't lose one that's on its way`() {
        has("Emma")
        open(PageStep.Top, "Add a book")
        tap("Add a book")
        appears("In your library")
        write(FIND, "saga")
        until { has(hasContentDescription("Add Saga")) }
        val gate = CompletableDeferred<Unit>()
        service.before = { if (it.startsWith("addToCatalog")) gate.await() }
        called("Add Saga").performClick()
        until { has(hasContentDescription("Adding Saga")) }
        turn.emulateSavedInstanceStateRestore()
        gate.complete(Unit)
        appears("Favorites, 2 of 8")
        called("Close").performClick()
        until { moves() == listOf("1 Emma", "2 Saga") }
    }

    @Test fun `with no books of yours it says what to do`() {
        service.books = emptyList()
        open(PageStep.Top, "Add a book")
        tap("Add a book")
        appears("Type a title or an author to find your favorites.")
        write(FIND, "nothing at all")
        service.found = { emptyList() }
        write(FIND, "nothing here")
        appears("No books match. Try fewer words.")
    }

    // Favorites

    @Test fun `authors and series, typed or from your library`() {
        service.books = listOf(row("Emma", author = "Jane Austen"), row("Persuasion", author = "Jane Austen"), row("Dune", author = "Frank Herbert").let { it.copy(book = it.book.copy(seriesName = "Dune")) }, row("Leviathan Wakes", author = "James Corey").copy(ownSeriesName = "The Expanse"))
        open(PageStep.Favorites, "Favorite authors")
        assertTrue(has(hasText("Up to 5. Anyone who can see your profile sees your favorites, like your bio.")))
        until { has(hasContentDescription("Jane Austen, add")) }
        page.everyTargetIsBigEnough()
        called("Jane Austen, add").performScrollTo().performClick()
        until { has(hasContentDescription("Remove Jane Austen")) }
        assertFalse(has(hasContentDescription("Jane Austen, add")))
        write("Add an author", "  Ursula   Le Guin ")
        field("Add an author").performImeAction()
        until { has(hasContentDescription("Remove Ursula Le Guin")) }
        called("The Expanse, add").performScrollTo().performClick()
        until { has(hasContentDescription("Remove The Expanse")) }
        called("Remove Jane Austen").performScrollTo().performClick()
        until { !has(hasContentDescription("Remove Jane Austen")) }
        assertEquals(listOf("""savePage {"favorite_authors":["Ursula Le Guin"],"favorite_series":["The Expanse"]}"""), save())
    }

    @Test fun `five at most, and one name once`() {
        service.myPage = MyPage(favorites = Favorites(authors = listOf("A", "B", "C", "D")))
        open(PageStep.Favorites, "Favorite authors")
        write("Add an author", "a")
        field("Add an author").performImeAction()
        page.waitForIdle()
        assertEquals(4, page.onAllNodes(hasContentDescription("Remove ", substring = true)).fetchSemanticsNodes().size)
        write("Add an author", "E")
        field("Add an author").performImeAction()
        appears("That's all five. Remove one to add another.")
        assertFalse(has(hasSetTextAction() and hasText("Add an author")))
        assertTrue(has(hasSetTextAction() and hasText("Add a series")))
    }

    @Test fun `a name you typed and didn't add is saved too, and closing asks about it`() {
        open(PageStep.Favorites, "Favorite authors")
        write("Add a series", "Dune")
        page.waitForIdle()
        called("Cancel").performClick()
        appears("Save your changes?")
        button("Keep editing").performClick()
        goes("Save your changes?")
        assertEquals(listOf("""savePage {"favorite_series":["Dune"]}"""), save())
    }

    @Test fun `genres are picked as in Settings, and saved to your profile`() {
        service.profile = service.profile.copy(genres = listOf("Fantasy", "Cozy crime"))
        open(PageStep.Favorites, "Favorite genres")
        page.onNode(hasClickAction() and hasText("Cozy crime")).performScrollTo().assertIsSelected()
        page.onNode(hasClickAction() and hasText("Fantasy")).performSemanticsAction(SemanticsActions.OnClick)
        appears("1 of 12 picked")
        page.onNode(hasClickAction() and hasText("Horror")).performSemanticsAction(SemanticsActions.OnClick)
        appears("2 of 12 picked")
        save()
        assertEquals(listOf("Cozy crime", "Horror"), service.profile.genres)
        assertTrue(sent.none { it.startsWith("savePage") })
    }

    // A review and a shelf

    @Test fun `a review is picked from those you wrote, and taken off`() {
        service.books = listOf(row("Emma", "finished", rating = 9).copy(review = "Sharp and kind."), row("Dune", "finished").copy(review = " "), row("Circe", "finished").copy(review = "Slow.\nThen not."))
        open(PageStep.Featured, "Pick one of your reviews")
        assertTrue(has(hasText("One review you're proud of, shown on your page. People who can see your library see it.")))
        tap("Pick one of your reviews")
        appears("Feature a review")
        until { has(hasContentDescription("Emma, Ana Writer")) }
        assertFalse(has(hasContentDescription("Dune, Ana Writer")))
        called("Emma, Ana Writer").performClick()
        appears("Sharp and kind.")
        assertTrue(has(says("4.5")))
        page.everyTargetIsBigEnough()
        button("Remove").performClick()
        appears("Pick one of your reviews")
        tap("Pick one of your reviews")
        until { has(hasContentDescription("Circe, Ana Writer")) }
        called("Circe, Ana Writer").performClick()
        appears("Slow.")
        assertEquals(listOf("""savePage {"featured_review_id":"Circe"}"""), save())
    }

    @Test fun `a review you deleted since and a shelf that's gone are none`() {
        service.mine = listOf(MyShelf("s", "Cozy"))
        service.books = listOf(row("Emma", "finished").copy(review = "Kind."))
        service.myPage = MyPage(reviewId = "Dune", shelfId = "gone")
        open(PageStep.Featured, "Pick one of your reviews")
        until { has(hasContentDescription("Shelf: None")) }
    }

    @Test fun `a shelf is picked with how many books it has, or none`() {
        service.mine = listOf(MyShelf("s", "Cozy", books = listOf("Emma")), MyShelf("e", "Everything", books = listOf("Emma", "Dune")))
        service.myPage = MyPage(shelfId = "e")
        open(PageStep.Featured, "Featured shelf")
        until { has(hasContentDescription("Shelf: Everything · 2 books")) }
        called("Shelf: Everything · 2 books").performSemanticsAction(SemanticsActions.OnClick)
        page.onNode(hasText("Cozy · 1 book")).performClick()
        until { has(hasContentDescription("Shelf: Cozy · 1 book")) }
        called("Shelf: Cozy · 1 book").performClick()
        page.onNode(hasText("None")).performClick()
        until { has(hasContentDescription("Shelf: None")) }
        assertEquals(listOf("""savePage {"featured_collection_id":null}"""), save())
    }

    @Test fun `without a review or a shelf it says how to make one`() {
        open(PageStep.Featured, "Write a review on any book's page and you can feature it here.")
        appears("Make a shelf in your Library and you can feature it here.")
        assertFalse(has(hasText("Pick one of your reviews")))
    }

    @Test fun `books that didn't load are asked for again`() {
        service.before = { if (it == "library" || it == "shelves") throw lost }
        open(PageStep.Featured, "Couldn't load your books. Check your connection and try again.")
        assertFalse(has(says("Write a review")))
        service.before = {}
        button("Try again").performSemanticsAction(SemanticsActions.OnClick)
        appears("Write a review on any book's page")
        appears("Make a shelf in your Library")
    }
}
