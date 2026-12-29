package live.bookworms.app.awards

import androidx.activity.ComponentActivity
import androidx.activity.compose.setContent
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.lazy.grid.items
import androidx.compose.runtime.Composable
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.getValue
import androidx.compose.ui.test.assertIsDisplayed
import androidx.compose.ui.test.assertIsSelected
import androidx.compose.ui.test.hasClickAction
import androidx.compose.ui.test.hasContentDescription
import androidx.compose.ui.test.hasText
import androidx.compose.ui.test.isHeading
import androidx.compose.ui.test.junit4.v2.createAndroidComposeRule
import androidx.compose.ui.test.onNodeWithText
import androidx.compose.ui.test.performClick
import androidx.compose.ui.unit.dp
import java.io.File
import kotlinx.serialization.json.add
import live.bookworms.app.data.AwardAnswer
import live.bookworms.app.data.AwardSummary
import live.bookworms.app.data.BackendError
import live.bookworms.app.data.FakeBackend
import live.bookworms.app.data.ME
import live.bookworms.app.data.SavedCopies
import live.bookworms.app.design.BookWormsTheme
import live.bookworms.app.design.everyTargetIsBigEnough
import live.bookworms.app.discover.Dismissals
import live.bookworms.app.discover.SeenSuggestions
import live.bookworms.app.discover.SuggestionDoors
import live.bookworms.app.discover.SuggestionParts
import live.bookworms.app.library.Adding
import live.bookworms.app.library.BookActions
import live.bookworms.app.library.Notes
import live.bookworms.app.library.ShelfModel
import live.bookworms.app.shell.LocalPageRoom
import live.bookworms.rules.FoundBook
import live.bookworms.rules.Suggestion
import live.bookworms.rules.SuggestionRow
import org.junit.Assert.assertEquals
import org.junit.Rule
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.RuntimeEnvironment
import org.robolectric.Shadows.shadowOf
import org.robolectric.annotation.Config

@RunWith(RobolectricTestRunner::class)
@Config(qualifiers = "w411dp-h891dp-xhdpi")
class AwardsPageTest {
    @get:Rule val page = createAndroidComposeRule<ComponentActivity>()

    private fun won(name: String, reason: String = "Won", up: Boolean = false) = Suggestion(name, null, FoundBook(name, authors = listOf("Ana Writer"), openLibraryId = name), reason, whole = true, runnerUp = up)
    private val service = FakeBackend().apply {
        awards = listOf(
            AwardSummary("pulitzer", "Pulitzer Prize", "American fiction and nonfiction since 1917", "Fiction and nonfiction", AwardSummary.Latest(2026, won("Lantern")), 3, 98),
            AwardSummary("hugo", "Hugo Award", "Voted by fans", "Science fiction and fantasy", null, 0, 70),
        )
        award = AwardAnswer(
            "Pulitzer Prize", "American fiction and nonfiction since 1917", "https://www.pulitzer.org", "fiction", 2020,
            listOf(AwardAnswer.Category("fiction", "Fiction"), AwardAnswer.Category("history", "History")), listOf(2020, 2010), 3, 98,
            listOf(SuggestionRow("2026", "2026", items = listOf(won("Lantern", "Won for Fiction"), won("Harbor", "Finalist", up = true))), SuggestionRow("2025", "2025", items = listOf(won("Salt")))),
        )
    }
    private val opened = mutableListOf<Pair<String, String>>()
    private val books = mutableListOf<String>()

    private fun put(content: @Composable () -> Unit) {
        page.setContent { BookWormsTheme { CompositionLocalProvider(LocalPageRoom provides PaddingValues(horizontal = 20.dp)) { content() } } }
        page.waitForIdle()
    }
    private fun list() = AwardsModel(service).let { model -> put { AwardsPage(model, { slug, name -> opened += slug to name }) {} } }
    private fun one(category: String? = null, decade: Int? = null) {
        val copies = SavedCopies(File(RuntimeEnvironment.getApplication().cacheDir, "copies"))
        val shelf = ShelfModel(service, copies, ME)
        val notes = Notes()
        val parts = SuggestionParts(shelf, Adding(service, shelf, BookActions(service, shelf, notes)), Dismissals(service, notes), SeenSuggestions(copies, ME), notes)
        val model = AwardModel(service, parts, "pulitzer", category, decade)
        put { AwardPage(model, "Pulitzer Prize", SuggestionDoors(books::add, {}, {}, {})) {} }
    }

    private fun button(name: String) = page.onNode(hasClickAction() and hasText(name))
    private fun named(name: String) = page.onNode(hasClickAction() and hasContentDescription(name))
    private fun heading(name: String) = page.onNode(isHeading() and hasText(name))
    private fun there(words: String) = page.onAllNodes(hasText(words) or hasContentDescription(words)).fetchSemanticsNodes().isNotEmpty()
    private fun appears(words: String) = page.waitUntil(5_000) { page.waitForIdle(); there(words) }
    private fun asked(what: String) = page.waitUntil(5_000) { page.waitForIdle(); what in service.asked }

    @Test fun `every award under its heading, with its newest winner and how many you've read`() {
        list()
        appears("Fiction and nonfiction")
        heading("Book awards").assertIsDisplayed()
        heading("Science fiction and fantasy").assertExists()
        page.onNodeWithText("You've read 3 of 98 winners").assertExists()
        page.onNodeWithText("You've read 0 of 70 winners").assertDoesNotExist()
        page.onNodeWithText("2026 Lantern").assertExists()
        page.onNode(hasClickAction() and hasText("Hugo Award")).performClick()
        assertEquals(listOf("hugo" to "Hugo Award"), opened)
        page.everyTargetIsBigEnough()
    }

    @Test fun `awards that didn't come are asked for again`() {
        service.before = { if (it == "awards") throw BackendError(500, "", "") }
        list()
        appears("Couldn't load the awards")
        service.before = {}
        button("Try again").performClick()
        appears("Pulitzer Prize")
    }

    @Test fun `an award year by year, or only its winners`() {
        one()
        asked("award pulitzer null years null")
        appears("2026")
        heading("Pulitzer Prize").assertIsDisplayed()
        page.onNodeWithText("You've read 3 of 98 winners").assertExists()
        named("Harbor by Ana Writer. Finalist").assertExists()
        button("Year by year").assertIsSelected()
        button("All winners").performClick()
        asked("award pulitzer null winners null")
        button("All winners").assertIsSelected()
        appears("2026")
        named("Decade: 2020s").assertDoesNotExist()
        page.everyTargetIsBigEnough()
    }

    @Test fun `another decade, and another prize begins at its newest`() {
        one("fiction", 2020)
        asked("award pulitzer fiction years 2020")
        appears("2026")
        named("Decade: 2020s").performClick()
        button("2010s").performClick()
        asked("award pulitzer fiction years 2010")
        named("Decade: 2010s").assertExists()
        named("Prize: Fiction").performClick()
        button("History").performClick()
        asked("award pulitzer history years null")
        named("Prize: History").assertExists()
    }

    @Test fun `the books work as in Discover, but none is turned down or called new`() {
        one()
        appears("2026")
        named("More options for Lantern").performClick()
        button("I've read it").assertExists()
        button("Not interested").assertDoesNotExist()
        button("I've read it").performClick()
        button("Skip").performClick()
        page.waitUntil(5_000) { page.waitForIdle(); service.asked.count { it.startsWith("award ") } == 2 }
        appears("Lantern by Ana Writer. Read. Won for Fiction")
        named("Want to read Salt").assertExists()
    }

    @Test fun `the site opens`() {
        one()
        appears("Official site")
        button("Official site").performClick()
        assertEquals("https://www.pulitzer.org", shadowOf(page.activity).nextStartedActivity.dataString)
    }

    @Test fun `books that didn't come leave the choices standing`() {
        one()
        appears("2026")
        service.before = { if (it.startsWith("award ")) throw BackendError(500, "", "") }
        button("All winners").performClick()
        appears("Couldn't load these books")
        service.before = {}
        button("Try again").performClick()
        appears("2026")
    }
}
