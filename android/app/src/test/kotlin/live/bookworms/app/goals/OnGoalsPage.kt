package live.bookworms.app.goals

import androidx.activity.ComponentActivity
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.ui.test.SemanticsNodeInteraction
import androidx.compose.ui.test.getUnclippedBoundsInRoot
import androidx.compose.ui.test.hasClickAction
import androidx.compose.ui.test.hasContentDescription
import androidx.compose.ui.test.hasSetTextAction
import androidx.compose.ui.test.hasText
import androidx.compose.ui.test.isHeading
import androidx.compose.ui.test.junit4.StateRestorationTester
import androidx.compose.ui.test.junit4.v2.createAndroidComposeRule
import androidx.compose.ui.test.onNodeWithText
import androidx.compose.ui.test.performClick
import androidx.compose.ui.test.performTextReplacement
import androidx.compose.ui.unit.dp
import live.bookworms.app.data.FakeBackend
import live.bookworms.app.data.ME
import live.bookworms.app.data.copiesHere
import live.bookworms.app.design.BookWormsTheme
import live.bookworms.app.library.MyShelves
import live.bookworms.app.library.Notes
import live.bookworms.app.library.ShelfModel
import live.bookworms.app.push.Alerts
import live.bookworms.app.push.LocalAlerts
import live.bookworms.app.shell.LocalPageRoom
import org.junit.Rule
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.annotation.Config

@RunWith(RobolectricTestRunner::class)
@Config(qualifiers = "w411dp-h891dp-xhdpi")
abstract class OnGoalsPage {
    @get:Rule val page = createAndroidComposeRule<ComponentActivity>()

    protected val service = FakeBackend()
    protected val copies = copiesHere()
    protected val turn = StateRestorationTester(page)
    protected val opened = mutableListOf<String>()
    protected var backs = 0
    protected lateinit var shelves: MyShelves
    protected var alerts: Alerts? = null

    protected fun show() {
        val shelf = ShelfModel(service, copies, ME)
        val notes = Notes()
        shelves = MyShelves(service, shelf.books, { shelf.refresh() }, copies, ME, notes)
        val goals = Goals(service, shelf, shelves, notes)
        turn.setContent {
            BookWormsTheme { CompositionLocalProvider(LocalPageRoom provides PaddingValues(horizontal = 20.dp), LocalAlerts provides alerts) { GoalsPage(shelf, goals, opened::add) { backs++ } } }
        }
    }

    protected fun until(what: () -> Boolean) = page.waitUntil(5_000) { page.waitForIdle(); what() }
    protected fun appears(words: String) = until { page.onAllNodes(hasText(words, substring = true)).fetchSemanticsNodes().isNotEmpty() }
    protected fun goes(words: String) = until { page.onAllNodes(hasText(words)).fetchSemanticsNodes().isEmpty() }
    protected fun heading(name: String) = page.onNode(isHeading() and hasText(name))
    protected fun button(name: String) = page.onNode(hasClickAction() and hasText(name))
    protected fun called(name: String) = page.onNode(hasClickAction() and hasContentDescription(name))
    protected fun more(name: String) = called("More, $name")
    protected fun isGone(words: String) = page.onNodeWithText(words).assertDoesNotExist()
    protected fun type(number: String) = page.onNode(hasSetTextAction()).performTextReplacement(number)
    protected fun SemanticsNodeInteraction.place() = getUnclippedBoundsInRoot()

    /** Picks a day in the phone's calendar, such as "January 9, 2027". */
    protected fun pickDay(day: String) {
        page.onNode(hasClickAction() and hasText(day, substring = true)).performClick()
        button("Set").performClick()
        goes("Set")
    }
}
