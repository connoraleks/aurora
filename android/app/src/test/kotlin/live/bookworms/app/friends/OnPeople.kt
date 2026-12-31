package live.bookworms.app.friends

import androidx.activity.ComponentActivity
import androidx.compose.runtime.Composable
import androidx.compose.ui.test.SemanticsMatcher
import androidx.compose.ui.test.SemanticsNodeInteraction
import androidx.compose.ui.test.hasAnyAncestor
import androidx.compose.ui.test.hasClickAction
import androidx.compose.ui.test.hasContentDescription
import androidx.compose.ui.test.hasScrollToNodeAction
import androidx.compose.ui.test.hasText
import androidx.compose.ui.test.isDialog
import androidx.compose.ui.test.isPopup
import androidx.compose.ui.test.junit4.StateRestorationTester
import androidx.compose.ui.test.junit4.v2.createAndroidComposeRule
import androidx.compose.ui.test.onFirst
import androidx.compose.ui.test.performClick
import androidx.compose.ui.test.performScrollToNode
import java.time.Instant
import live.bookworms.app.data.BackendError
import live.bookworms.app.data.FakeBackend
import live.bookworms.app.data.ME
import live.bookworms.app.data.copiesHere
import live.bookworms.app.design.BookWormsTheme
import live.bookworms.app.library.Notes
import live.bookworms.app.library.ShelfLooks
import live.bookworms.app.library.ShelfModel
import org.junit.Assert.assertTrue
import org.junit.Rule
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.annotation.Config

/** A page about people, with the made-up ones. */
@RunWith(RobolectricTestRunner::class)
@Config(qualifiers = "w411dp-h891dp-xhdpi")
abstract class OnPeople {
    @get:Rule val page = createAndroidComposeRule<ComponentActivity>()

    protected val service = FakeBackend().withPeople()
    protected var time: Instant = NOON
    protected val lost = BackendError(null, "offline", "")
    protected val copies = copiesHere()
    protected val notes = Notes()
    protected val store by lazy { FriendStore(service, copies, ME, notes) { time } }
    protected val activity by lazy { ActivityStore(service, store, copies, ME, notes) { time } }
    protected val quotes by lazy { QuotesOnPage(service, ShelfModel(service, copies, ME), notes) }
    protected val looks by lazy { ShelfLooks(service, copies, ME, notes) }
    protected val trophies by lazy { Trophies(service, notes) }
    protected val moves by lazy { TrophyMoves(trophies, looks, notes::show) }
    protected val opened = mutableListOf<String>()
    protected val doors = PeopleDoors(person = { opened += "person $it" }, book = { opened += "book $it" }, people = { opened += if (it) "find people" else "people" }, review = { id, shown -> opened += "review $id${if (shown) " shown" else ""}" }, guestbook = { opened += "guestbook $it" }, trophy = { who, key -> opened += "trophy ${who?.id ?: "yours"} $key" })
    protected val turn = StateRestorationTester(page)

    protected fun shows(content: @Composable () -> Unit) = turn.setContent { BookWormsTheme(content = content) }
    protected fun until(what: () -> Boolean) = page.waitUntil(5_000) { page.waitForIdle(); what() }
    protected fun has(what: SemanticsMatcher) = page.onAllNodes(what).fetchSemanticsNodes().isNotEmpty()
    protected fun says(words: String) = hasText(words, substring = true) or hasContentDescription(words, substring = true)
    protected fun appears(words: String) = until { has(says(words)) }
    protected fun goes(words: String) = until { !has(says(words)) }
    protected fun button(name: String) = page.onNode(hasClickAction() and hasText(name))

    /** Of a page that lays out only what's on the screen: goes there first. */
    protected fun to(words: String): SemanticsNodeInteraction {
        until { runCatching { page.onAllNodes(hasScrollToNodeAction()).onFirst().performScrollToNode(says(words)) }.isSuccess }
        return page.onAllNodes(says(words) and hasClickAction()).run { if (fetchSemanticsNodes().isEmpty()) page.onAllNodes(says(words)).onFirst() else onFirst() }
    }

    /** Nowhere on a page that lays out only what's on the screen, from its top to its end. */
    protected fun nowhere(what: SemanticsMatcher) {
        val list = page.onAllNodes(hasScrollToNodeAction()).onFirst().assertExists()
        assertTrue("it's there", runCatching { list.performScrollToNode(what) }.exceptionOrNull() is AssertionError)
    }

    protected fun called(name: String) = page.onNode(hasClickAction() and hasContentDescription(name))

    /** From the menu that is open. */
    protected fun pick(name: String) = page.onNode(hasText(name) and hasClickAction() and hasAnyAncestor(isPopup())).performClick()

    /** In the question that is open. */
    protected fun dialog(name: String) = page.onNode(hasText(name) and hasClickAction() and hasAnyAncestor(isDialog()))
}
