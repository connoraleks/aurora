package live.bookworms.app.stats

import androidx.activity.ComponentActivity
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.ui.test.assertIsSelected
import androidx.compose.ui.test.getUnclippedBoundsInRoot
import androidx.compose.ui.test.hasClickAction
import androidx.compose.ui.test.hasContentDescription
import androidx.compose.ui.test.hasText
import androidx.compose.ui.test.isHeading
import androidx.compose.ui.test.isSelectable
import androidx.compose.ui.test.junit4.StateRestorationTester
import androidx.compose.ui.test.junit4.v2.createAndroidComposeRule
import androidx.compose.ui.test.onNodeWithText
import androidx.compose.ui.test.performClick
import androidx.compose.ui.test.performScrollTo
import androidx.compose.ui.unit.dp
import kotlinx.coroutines.CompletableDeferred
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.launch
import kotlinx.coroutines.runBlocking
import live.bookworms.app.data.ALL_TIME
import live.bookworms.app.data.BackendError
import live.bookworms.app.data.FakeBackend
import live.bookworms.app.data.ME
import live.bookworms.app.data.THIS_YEAR
import live.bookworms.app.data.copiesHere
import live.bookworms.app.design.BookWormsTheme
import live.bookworms.app.design.everyTargetIsBigEnough
import live.bookworms.app.design.heard
import live.bookworms.app.friends.NumbersReader
import live.bookworms.app.library.ShelfModel
import live.bookworms.app.shell.LocalPageRoom
import live.bookworms.app.shell.NumbersBooksKey
import live.bookworms.rules.NumbersChart
import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Rule
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.RuntimeEnvironment
import org.robolectric.annotation.Config

@RunWith(RobolectricTestRunner::class)
@Config(qualifiers = "w411dp-h891dp-xhdpi")
class NumbersBooksPageTest {
    @get:Rule val page = createAndroidComposeRule<ComponentActivity>()

    private val service = FakeBackend()
    private val books = mutableListOf<String>()
    private val authors = mutableListOf<String>()
    private lateinit var shelf: ShelfModel
    private val turning = StateRestorationTester(page)

    private fun show(chart: NumbersChart, key: String = "", scope: String = "2026", model: NumbersModel = NumbersModel(service)) {
        shelf = ShelfModel(service, copiesHere(), ME)
        turning.setContent {
            BookWormsTheme { CompositionLocalProvider(LocalPageRoom provides PaddingValues(horizontal = 20.dp)) { NumbersBooksPage(NumbersBooksKey(scope, chart, key), model, shelf, books::add, authors::add) {} } }
        }
    }

    private fun appears(words: String) = page.waitUntil(5_000) { page.waitForIdle(); page.onAllNodes(hasText(words, substring = true)).fetchSemanticsNodes().isNotEmpty() }
    private fun isGone(words: String) = page.onNodeWithText(words).assertDoesNotExist()
    private fun heading(name: String) = page.onNode(isHeading() and hasText(name))
    private fun button(name: String) = page.onNode(hasClickAction() and hasText(name))
    private fun loads() = page.runOnUiThread { CoroutineScope(Dispatchers.Main).launch { shelf.refresh() } }

    /** The books' titles from the top. */
    private fun shown(vararg titles: String) = titles.sortedBy { button(it).getUnclippedBoundsInRoot().top }

    @Test fun `a genre's books, best rated first, or by when or by name`() {
        show(NumbersChart.GENRE, "mystery")
        appears("4 books · average 4.0 stars")
        heading("Mystery in 2026").assertExists()
        heading("4 books").assertExists()
        val titles = arrayOf("The Paper Garden", "Hollow Pines", "Nine Bells for Marrow Lane", "A Small Matter of Keys")
        assertEquals(titles.toList(), shown(*titles))
        val order = { says: String -> page.onNode(hasClickAction() and hasContentDescription(says)) }
        order("Order: Highest rated").performClick()
        page.onNode(isSelectable() and hasText("Highest rated")).assertIsSelected()
        button("Latest finish").performClick()
        page.waitForIdle()
        assertEquals(listOf("Hollow Pines", "Nine Bells for Marrow Lane", "The Paper Garden", "A Small Matter of Keys"), shown(*titles))
        turning.emulateSavedInstanceStateRestore()
        appears("Hollow Pines")
        order("Order: Latest finish").performClick()
        button("Title").performClick()
        page.waitForIdle()
        assertEquals(listOf("Hollow Pines", "Nine Bells for Marrow Lane", "The Paper Garden", "A Small Matter of Keys"), shown(*titles))
        isGone("Everything by Mystery")
        page.everyTargetIsBigEnough()
    }

    @Test fun `each says its stars and its day, and opens`() {
        show(NumbersChart.ALL)
        appears("Salt and Starlight")
        val said = page.activity.heard().all.first { it.clickable && it.all.any { part -> part.text.orEmpty().contains("Salt and Starlight") } }.all.mapNotNull { it.description ?: it.text }.joinToString()
        for (part in listOf("Salt and Starlight", "5 stars", "Finished Nov 19")) assertTrue("$part in $said", part in said)
        page.onNode(hasClickAction() and hasText("Salt and Starlight") and hasText("Finished Nov 19") and hasContentDescription("5 stars")).performClick()
        page.onNode(hasClickAction() and hasText("Thread and Thimble") and hasText("Not rated") and hasText("Finished Aug 30")).performScrollTo().performClick()
        assertEquals(listOf("00000000-0000-4000-8000-000000000105", "00000000-0000-4000-8000-000000009015"), books)
    }

    @Test fun `of all time a day names its year, and a book without one says nothing`() {
        show(NumbersChart.ALL, scope = "all")
        appears("Salt and Starlight")
        page.onNode(hasText("The Drowned Library") and hasText("Finished Nov 3, 2025")).assertExists()
        page.onNode(hasText("Two Hands") and !hasText("Finished", substring = true)).assertExists()
    }

    @Test fun `an author's books lead to everything they wrote`() {
        show(NumbersChart.AUTHOR, "mara ellison")
        appears("Mara Ellison in 2026")
        button("Everything by Mara Ellison").performScrollTo().performClick()
        assertEquals(listOf("Mara Ellison"), authors)
    }

    @Test fun `somebody else's are asked of them, and say so when they're old`() {
        val ana = NumbersReader("ana", "Ana")
        shelf = ShelfModel(service, copiesHere(), ME)
        val model = NumbersModel(service).of(ana)
        turning.setContent {
            BookWormsTheme { CompositionLocalProvider(LocalPageRoom provides PaddingValues(horizontal = 20.dp)) { NumbersBooksPage(NumbersBooksKey("2026", NumbersChart.ALL, reader = ana), model, shelf, books::add, authors::add) {} } }
        }
        appears("Salt and Starlight")
        assertEquals(listOf("numbers 2026 of ana"), service.asked.filter { it.startsWith("numbers") }.distinct())
        service.before = { if (it.startsWith("numbers")) throw BackendError(500, "", "") }
        loads()
        appears("These may be out of date. Couldn't load their books in numbers.")
        service.before = { if (it.startsWith("numbers")) throw BackendError(404, "not_found", "") }
        loads()
        appears("Ana's library isn't shared with you.")
        page.onNode(hasText("Try again")).assertDoesNotExist()
    }

    @Test fun `authors new to you are several, so there's no such way on`() {
        show(NumbersChart.AUTHOR, "new")
        appears("17 books · average 3.8 stars")
        page.onNode(hasText("Everything by", substring = true)).assertDoesNotExist()
    }

    @Test fun `a book rated while its list is open moves to its place, and a number that is gone says so`() {
        show(NumbersChart.RATING, "unrated")
        appears("Thread and Thimble")
        val unrated = THIS_YEAR.numbers.ratings.unrated
        fun left(ids: List<String>) = THIS_YEAR.copy(numbers = THIS_YEAR.numbers.run { copy(ratings = ratings.copy(unrated = unrated.copy(books = ids.size, ids = ids))) })
        service.numbers = mapOf(null to left(unrated.ids.drop(1)))
        loads()
        appears("1 book")
        page.waitUntil(5_000) { page.waitForIdle(); page.onAllNodes(hasText("Thread and Thimble")).fetchSemanticsNodes().isEmpty() }
        service.numbers = mapOf(null to left(emptyList()))
        loads()
        appears("Nothing here now")
        page.onNodeWithText("These books are counted somewhere else now. Go back to see where.").assertExists()
    }

    @Test fun `a year that is gone doesn't show another one's books`() {
        show(NumbersChart.GENRE, "fantasy", scope = "2019")
        appears("Nothing here now")
    }

    @Test fun `what was seen before is there at once, and stays offline`() {
        val model = NumbersModel(service)
        runBlocking { model.load("all") }
        val answer = CompletableDeferred<Unit>()
        service.before = { if (it.startsWith("numbers")) answer.await() }
        show(NumbersChart.GENRE, "fantasy", scope = "all", model = model)
        appears(ALL_TIME.numbers.genres.most.first().heading)
        answer.completeExceptionally(BackendError(null, "offline", ""))
        appears("These may be out of date. You're not connected.")
        button("Salt and Starlight").assertExists()
    }

    @Test fun `offline with nothing seen it can be tried again`() {
        service.before = { throw BackendError(null, "offline", "") }
        show(NumbersChart.ALL)
        appears("Couldn't load these books")
        service.before = {}
        button("Try again").performClick()
        appears("Salt and Starlight")
    }

    @Test fun `with large text everything can still be tapped`() {
        RuntimeEnvironment.setFontScale(2f)
        show(NumbersChart.AUTHOR, "mara ellison")
        appears("Mara Ellison in 2026")
        page.everyTargetIsBigEnough()
    }
}
