package live.bookworms.app.stats

import androidx.activity.ComponentActivity
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.requiredWidth
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.mutableStateOf
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.asAndroidBitmap
import androidx.compose.ui.test.SemanticsMatcher
import androidx.compose.ui.test.assertCountEquals
import androidx.compose.ui.test.assertIsSelected
import androidx.compose.ui.test.captureToImage
import androidx.compose.ui.test.getUnclippedBoundsInRoot
import androidx.compose.ui.test.hasClickAction
import androidx.compose.ui.test.hasContentDescription
import androidx.compose.ui.test.hasContentDescriptionExactly
import androidx.compose.ui.test.hasScrollAction
import androidx.compose.ui.test.hasText
import androidx.compose.ui.test.hasTextExactly
import androidx.compose.ui.test.isHeading
import androidx.compose.ui.test.junit4.StateRestorationTester
import androidx.compose.ui.test.junit4.v2.createAndroidComposeRule
import androidx.compose.ui.test.onNodeWithText
import androidx.compose.ui.test.performClick
import androidx.compose.ui.test.performScrollTo
import androidx.compose.ui.test.performTouchInput
import androidx.compose.ui.test.swipeDown
import androidx.compose.ui.unit.dp
import kotlinx.coroutines.CompletableDeferred
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.launch
import live.bookworms.app.data.ALL_TIME
import live.bookworms.app.data.BackendError
import live.bookworms.app.data.FakeBackend
import live.bookworms.app.data.ME
import live.bookworms.app.data.THIS_YEAR
import live.bookworms.app.data.copiesHere
import live.bookworms.app.design.BookWormsTheme
import live.bookworms.app.design.Theme
import live.bookworms.app.design.everyTargetIsBigEnough
import live.bookworms.app.friends.NumbersReader
import live.bookworms.app.library.ShelfModel
import live.bookworms.app.shell.LocalPageRoom
import live.bookworms.app.shell.NumbersBooksKey
import live.bookworms.rules.BookNumbers
import live.bookworms.rules.NumbersChart
import live.bookworms.rules.NumbersScope
import live.bookworms.rules.ReaderNumbers
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNotEquals
import org.junit.Assert.assertTrue
import org.junit.Rule
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.RuntimeEnvironment
import org.robolectric.annotation.Config
import org.robolectric.annotation.GraphicsMode

@RunWith(RobolectricTestRunner::class)
@Config(qualifiers = "w411dp-h891dp-xhdpi")
class NumbersPageTest {
    @get:Rule val page = createAndroidComposeRule<ComponentActivity>()

    private val service = FakeBackend()
    private val lists = mutableListOf<NumbersBooksKey>()
    private val books = mutableListOf<String>()
    private var library = 0
    private lateinit var shelf: ShelfModel
    private val turning = StateRestorationTester(page)

    private fun show(reader: NumbersReader? = null) {
        shelf = ShelfModel(service, copiesHere(), ME)
        val model = NumbersModel(service)
        turning.setContent {
            BookWormsTheme { CompositionLocalProvider(LocalPageRoom provides PaddingValues(horizontal = 20.dp)) { NumbersPage(model.of(reader), shelf, NumbersDoors(lists::add, books::add) { library++ }, reader) {} } }
        }
    }

    private fun there(what: SemanticsMatcher) = page.waitUntil(5_000) { page.waitForIdle(); page.onAllNodes(what).fetchSemanticsNodes().isNotEmpty() }
    private fun appears(words: String) = there(hasText(words, substring = true))
    private fun isGone(words: String) = page.onNodeWithText(words).assertDoesNotExist()
    private fun heading(name: String) = page.onNode(isHeading() and hasText(name))
    private fun button(name: String) = page.onNode(hasClickAction() and hasText(name))

    /** Something that opens books, as TalkBack hears it. */
    private fun books(says: String) = page.onNode(hasClickAction() and hasContentDescriptionExactly(says))
    private fun opens(says: String) = books(says).performScrollTo().performClick()
    private fun pill(name: String) = page.onNode(hasClickAction() and hasTextExactly(name))
    private fun tile(name: String, value: String) = page.onNode(hasText(name) and hasText(value))
    private fun of(chart: NumbersChart, key: String = "", scope: String = "2026") = NumbersBooksKey(scope, chart, key)
    private val narrow = hasContentDescription(" books", substring = true) or hasContentDescription(" book", substring = true)
    private fun ReaderNumbers.with(change: BookNumbers.() -> BookNumbers) = copy(numbers = numbers.change())

    @Test fun `the latest year, its totals and a card for each question`() {
        show()
        appears("27")
        pill("2026").assertIsSelected()
        for (it in listOf("BOOKS FINISHED" to "27", "AVERAGE RATING" to "4.0", "PAGES IN THOSE BOOKS" to "7,712", "LISTENED" to "38h")) tile(it.first, it.second).assertExists()
        val tops = listOf("Ratings", "Genres", "Authors", "Decades", "Length").map { heading(it).getUnclippedBoundsInRoot().top }
        assertEquals(tops.sorted(), tops)
        for (note in listOf("25 rated", "when the books first came out", "average 331 pages")) page.onNodeWithText(note).assertExists()
        page.everyTargetIsBigEnough(narrow)
    }

    @Test fun `every number opens the books behind it`() {
        show()
        appears("27")
        button("BOOKS FINISHED").performClick()
        opens("4.5 stars: 6 books")
        opens("You give most often: 4 stars")
        opens("Five stars: 2 books")
        opens("Not rated yet: 2 books. Rate them")
        opens("Fantasy: 6 books, average 4.3 stars")
        opens("1 book has no genre yet. Sort them")
        opens("Mara Ellison: 3 books, average 4.3 stars")
        opens("New to you this year: 8")
        opens("2010s: 11 books")
        opens("You rated highest: 2010s, average 4.0 stars")
        opens("Under 200 pages: 3 books")
        button("13 paper").performScrollTo().performClick()
        assertEquals(
            listOf(
                of(NumbersChart.ALL), of(NumbersChart.RATING, "9"), of(NumbersChart.RATING, "8"), of(NumbersChart.RATING, "10"), of(NumbersChart.RATING, "unrated"), of(NumbersChart.GENRE, "fantasy"), of(NumbersChart.GENRE, "none"),
                of(NumbersChart.AUTHOR, "mara ellison"), of(NumbersChart.AUTHOR, "new"), of(NumbersChart.DECADE, "2010"), of(NumbersChart.DECADE, "2010"), of(NumbersChart.LENGTH, "under-200"), of(NumbersChart.FORMAT, "physical"),
            ),
            lists,
        )
        opens("Oldest: Frankenstein, 1818")
        opens("Longest: The Salt Roads, 624 pages")
        assertEquals(listOf("00000000-0000-4000-8000-000000000121", "00000000-0000-4000-8000-000000009021"), books)
    }

    @Test fun `a bar without books says so and opens nothing`() {
        show()
        appears("27")
        page.onNode(hasContentDescriptionExactly("1 star: no books")).assertExists()
        page.onNode(hasClickAction() and hasContentDescription("1 star: no books")).assertDoesNotExist()
    }

    @Test fun `five of a list, then all of it, by either order`() {
        show()
        appears("27")
        books("Literary fiction: 3 books, average 4.0 stars").assertExists()
        books("Memoir: 2 books, average 4.0 stars").assertDoesNotExist()
        button("Show all 9 genres").performScrollTo().performClick()
        books("Memoir: 2 books, average 4.0 stars").assertExists()
        isGone("Show all 9 genres")
        // Turned on its side it stays open, and so does the order.
        page.onAllNodes(hasClickAction() and hasText("Highest rated"))[1].performScrollTo().performClick()
        button("Show more authors").assertExists()
        turning.emulateSavedInstanceStateRestore()
        there(hasContentDescription("Memoir: 2 books", substring = true))
        page.onAllNodes(hasClickAction() and hasText("Highest rated"))[1].assertIsSelected()
        books("Ines Calder: 2 books, average 4.5 stars").assertExists()
        books("Theo Vance: 3 books, average 4.0 stars").assertDoesNotExist()
    }

    @Test fun `another year, all time and back`() {
        val before = THIS_YEAR.with { copy(scope = NumbersScope("year", 2025), pages = 1_234) }
        service.numbers = service.numbers + ("2025" to before)
        show()
        appears("27")
        pill("All time").performClick()
        appears("9,786")
        pill("All time").assertIsSelected()
        opens("Fantasy: 7 books, average 4.4 stars")
        assertEquals(of(NumbersChart.GENRE, "fantasy", scope = "all"), lists.last())
        // The years clear of the way back.
        heading("Your books in numbers").performScrollTo()
        page.onNode(hasClickAction() and hasContentDescription("Earlier years")).performClick()
        button("2024").assertExists()
        button("2025").performClick()
        appears("1,234")
        turning.emulateSavedInstanceStateRestore()
        appears("1,234")
        page.onNode(hasContentDescription("2025. Choose another year")).assertIsSelected()
        pill("2026").performClick()
        appears("7,712")
    }

    @Test fun `an answer for a year you left doesn't replace the one you picked`() {
        show()
        appears("27")
        val late = CompletableDeferred<Unit>()
        service.numbers = service.numbers + ("2025" to THIS_YEAR.with { copy(scope = NumbersScope("year", 2025), pages = 1_234) })
        service.before = { if (it == "numbers 2025") late.await() }
        page.onNode(hasClickAction() and hasContentDescription("Earlier years")).performClick()
        button("2025").performClick()
        page.waitForIdle()
        // Yours show until the picked year's are here.
        appears("7,712")
        pill("All time").performClick()
        appears("9,786")
        late.complete(Unit)
        page.waitForIdle()
        appears("9,786")
        isGone("1,234")
    }

    @Test fun `a year that doesn't come says so, and the one before stays`() {
        show()
        appears("27")
        service.before = { if (it == "numbers all") throw BackendError(null, "offline", "") }
        pill("All time").performClick()
        appears("Couldn't load all time.")
        appears("7,712")
        pill("2026").assertIsSelected()
        service.before = {}
        pill("All time").performClick()
        appears("9,786")
        isGone("Couldn't load all time.")
    }

    @Test fun `an old question that fails doesn't undo a newer pick`() {
        show()
        appears("27")
        val old = CompletableDeferred<Unit>()
        service.numbers = service.numbers + ("2025" to THIS_YEAR.with { copy(scope = NumbersScope("year", 2025), pages = 1_234) })
        service.before = { if (it == "numbers 2025") old.await() }
        page.onNode(hasClickAction() and hasContentDescription("Earlier years")).performClick()
        button("2025").performClick()
        page.waitUntil(5_000) { page.waitForIdle(); "numbers 2025" in service.asked }
        page.onNode(hasScrollAction()).performTouchInput { swipeDown(startY = top + 50, endY = bottom - 50, durationMillis = 600) }
        page.waitUntil(5_000) { page.waitForIdle(); service.asked.count { it == "numbers 2025" } == 2 }
        pill("All time").performClick()
        appears("9,786")
        old.completeExceptionally(BackendError(500, "x", "No"))
        page.waitForIdle()
        appears("9,786")
        isGone("Couldn't load 2025.")
        pill("All time").assertIsSelected()
    }

    @Test fun `the order and what's open stay when the page gets another layout`() {
        val width = mutableStateOf(400.dp)
        shelf = ShelfModel(service, copiesHere(), ME)
        val model = NumbersModel(service)
        page.setContent {
            BookWormsTheme { Box(Modifier.requiredWidth(width.value)) { CompositionLocalProvider(LocalPageRoom provides PaddingValues(horizontal = 20.dp)) { NumbersPage(model, shelf, NumbersDoors({}, {}) {}) {} } } }
        }
        appears("27")
        button("Show all 9 genres").performScrollTo().performClick()
        page.onAllNodes(hasClickAction() and hasText("Highest rated"))[1].performScrollTo().performClick()
        val apart = { heading("Authors").getUnclippedBoundsInRoot().left - heading("Genres").getUnclippedBoundsInRoot().left }
        assertEquals(0.dp, apart())
        width.value = 900.dp
        page.waitForIdle()
        assertTrue(apart() > 300.dp)
        books("Memoir: 2 books, average 4.0 stars").assertExists()
        page.onAllNodes(hasClickAction() and hasText("Highest rated"))[1].assertIsSelected()
    }

    @Test @GraphicsMode(GraphicsMode.Mode.NATIVE)
    fun `one book of hundreds still shows on its bar`() {
        page.setContent { BookWormsTheme { Box(Modifier.background(Theme.colors.bg)) { NumberBar(THIS_YEAR.numbers.genres.most.first().copy(books = 1, average = null, bar = 0.004)) {} } } }
        page.waitForIdle()
        val picture = page.onNode(hasContentDescription("Fantasy: 1 book")).captureToImage().asAndroidBitmap()
        // From below, the line comes first: its start is filled, its end isn't.
        val x = picture.width - 20
        val line = (0 until picture.height).last { picture.getPixel(x, it) != picture.getPixel(x, picture.height - 1) } - 5
        assertNotEquals(picture.getPixel(x, line), picture.getPixel(6, line))
    }

    @Test fun `one year has no other to pick, and without a day there's none`() {
        service.numbers = mapOf(null to THIS_YEAR.with { copy(years = listOf(2026)) })
        show()
        appears("27")
        pill("All time").assertExists()
        page.onNode(hasContentDescription("Earlier years")).assertDoesNotExist()
        service.numbers = mapOf(null to ALL_TIME.with { copy(years = emptyList()) })
        loads()
        appears("9,786")
        isGone("All time")
    }

    private fun loads() = page.runOnUiThread { CoroutineScope(Dispatchers.Main).launch { shelf.refresh() } }

    @Test fun `it's asked again when your books come again`() {
        show()
        appears("27")
        service.numbers = mapOf(null to THIS_YEAR.with { copy(pages = 8_000) })
        loads()
        appears("8,000")
    }

    @Test fun `nothing finished yet leads to your library`() {
        val none = ALL_TIME.numbers.all.copy(books = 0, rated = 0, average = null, ids = emptyList())
        service.numbers = mapOf(null to ALL_TIME.with { copy(years = emptyList(), all = none) })
        show()
        appears("Nothing finished yet")
        page.onNodeWithText("Finish a book and it is counted here: by rating, genre, author, decade and length.").assertExists()
        button("Go to your library").performClick()
        assertEquals(1, library)
    }

    // Somebody else's

    private val ana = NumbersReader("ana", "Ana")

    @Test fun `somebody else's are said of them, and nothing asks them to do your part`() {
        show(ana)
        appears("27")
        heading("Ana's books in numbers").assertExists()
        for (says in listOf("Gives most often: 4 stars", "Not rated yet: 2 books", "1 book has no genre yet. See them", "New this year: 8", "Rated highest: 2010s, average 4.0 stars")) books(says).assertExists()
        page.onNode(hasContentDescription("Authors read: ", substring = true)).assertExists()
        page.onNodeWithText("How they were read").assertExists()
        for (yours in listOf("You", "Rate them", "Sort them")) page.onAllNodes(hasText(yours, substring = true) or hasContentDescription(yours, substring = true)).assertCountEquals(0)
        button("BOOKS FINISHED").performClick()
        assertEquals(listOf(NumbersBooksKey("2026", NumbersChart.ALL, reader = ana)), lists)
        assertEquals(listOf("numbers latest of ana"), service.asked.filter { it.startsWith("numbers") }.distinct())
    }

    @Test fun `days they hide are said to be hidden`() {
        service.numbers = mapOf(null to ALL_TIME.with { copy(years = emptyList()) }.copy(datesShown = false))
        show(ana)
        appears("All time. Ana keeps when they read each book to themselves.")
        isGone("All time")
    }

    @Test fun `what they stopped sharing says so, and doesn't blame the connection`() {
        show(ana)
        appears("27")
        service.before = { if (it.startsWith("numbers")) throw BackendError(404, "not_found", "") }
        loads()
        appears("Ana's library isn't shared with you.")
        isGone("Try again")
        isGone("27")
    }

    @Test fun `books of theirs without a day don't say that they hide it`() {
        service.numbers = mapOf(null to ALL_TIME.with { copy(years = emptyList()) })
        show(ana)
        appears("9,786")
        page.onNodeWithText("keeps when", substring = true).assertDoesNotExist()
    }

    @Test fun `nothing finished, nothing rated, and nothing that came, of theirs`() {
        service.before = { throw BackendError(null, "offline", "") }
        show(ana)
        appears("Couldn't load these books in numbers")
        service.before = {}
        val none = ALL_TIME.numbers.all.copy(books = 0, rated = 0, average = null, ids = emptyList())
        service.numbers = mapOf(null to ALL_TIME.with { copy(years = emptyList(), all = none) })
        button("Try again").performClick()
        appears("Nothing finished yet")
        page.onNodeWithText("Ana hasn't finished a book here yet.").assertExists()
        isGone("Go to your library")
        service.numbers = mapOf(null to THIS_YEAR.with { copy(ratings = ratings.copy(rated = 0, most = null, five = ratings.five.copy(books = 0))) })
        loads()
        appears("Nothing rated yet.")
    }

    @Test fun `without a rating it says what to do, and shows no empty chart`() {
        val unrated = THIS_YEAR.numbers.all.copy(key = "unrated", rated = 0, average = null)
        service.numbers = mapOf(
            null to THIS_YEAR.with {
                copy(
                    all = all.copy(rated = 0, average = null), ratings = ratings.copy(rated = 0, most = null, five = ratings.five.copy(books = 0), unrated = unrated),
                    genres = genres.copy(best = emptyList()), authors = authors.copy(best = emptyList()),
                )
            },
        )
        show()
        appears("Rate a book you finished and your ratings line up here.")
        tile("AVERAGE RATING", "None").assertExists()
        page.onNode(hasContentDescription("4.5 stars:", substring = true)).assertDoesNotExist()
        page.onNode(hasContentDescription("Five stars", substring = true)).assertDoesNotExist()
        books("Not rated yet: 27 books. Rate them").assertExists()
        for (at in 0..1) page.onAllNodes(hasClickAction() and hasText("Highest rated"))[at].performScrollTo().performClick()
        page.onNodeWithText("A genre is ranked here once three of its books are rated.").assertExists()
        page.onNodeWithText("An author is ranked here once two of their books are rated.").assertExists()
    }

    @Test fun `offline with nothing seen it can be tried again, and with something that stays`() {
        service.before = { throw BackendError(null, "offline", "") }
        show()
        appears("Couldn't load your books in numbers")
        service.before = {}
        button("Try again").performClick()
        appears("27")
        service.before = { if (it.startsWith("numbers")) throw BackendError(null, "offline", "") }
        loads()
        appears("These may be out of date. You're not connected.")
        tile("PAGES IN THOSE BOOKS", "7,712").assertExists()
    }

    @Test @Config(qualifiers = "w700dp-h960dp-xhdpi")
    fun `from 600 wide authors stand beside your ratings`() {
        show()
        appears("27")
        assertTrue(heading("Authors").getUnclippedBoundsInRoot().left > heading("Ratings").getUnclippedBoundsInRoot().right)
        assertTrue(heading("Authors").getUnclippedBoundsInRoot().top < heading("Ratings").getUnclippedBoundsInRoot().top)
    }

    @Test fun `with large text everything can still be tapped`() {
        RuntimeEnvironment.setFontScale(2f)
        show()
        appears("27")
        assertTrue(tile("BOOKS FINISHED", "27").getUnclippedBoundsInRoot().bottom <= tile("AVERAGE RATING", "4.0").getUnclippedBoundsInRoot().top)
        page.everyTargetIsBigEnough(narrow)
    }
}
