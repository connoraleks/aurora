package live.bookworms.app.friends

import androidx.compose.ui.test.ExperimentalTestApi
import androidx.compose.ui.test.hasContentDescription
import androidx.compose.ui.test.hasStateDescription
import androidx.compose.ui.test.hasText
import androidx.compose.ui.test.SemanticsMatcher
import androidx.compose.ui.test.performSemanticsAction
import androidx.compose.ui.semantics.SemanticsActions
import androidx.compose.ui.test.ComposeUiTest
import java.time.LocalDateTime
import java.time.ZoneId
import live.bookworms.app.data.FakeBackend
import live.bookworms.app.data.ME
import live.bookworms.app.data.Session
import live.bookworms.app.data.copiesHere
import live.bookworms.app.design.picture
import live.bookworms.app.shell.Account
import live.bookworms.app.shell.BorrowKey
import live.bookworms.app.shell.LendingKey
import live.bookworms.app.shell.MainScreen
import live.bookworms.app.shell.OpenedPage
import live.bookworms.app.shell.Places
import live.bookworms.app.shell.Tab
import live.bookworms.rules.ShelfEdge
import live.bookworms.rules.ShelfLook
import live.bookworms.rules.ShelfStyle
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner

/** Lending paper books: what you lend and borrow, and what friends would. */
@OptIn(ExperimentalTestApi::class)
@RunWith(RobolectricTestRunner::class)
class LendingPictures {
    private val service = FakeBackend(Session.SignedIn(ME, "sam@example.com", true)).withLending()

    private fun draw(name: String, until: String, places: Places.() -> Unit, then: ComposeUiTest.() -> Unit = {}) =
        picture(name, until = hasText(until) or hasStateDescription("$until, 4 books"), then = then) {
            MainScreen(service, copiesHere(), Account(ME, "sam@example.com"), Places().apply(places), { LocalDateTime.ofInstant(NOON, ZoneId.systemDefault()) }) {}
        }

    private fun page(name: String, until: String, key: OpenedPage) = draw(name, until, { select(Tab.Social); open(key) })

    @Test fun `what friends would lend`() = page("friends-lending", "Ask to borrow", LendingKey)
    @Test fun `one to ask for`() = page("borrow-ask", "Ask to borrow", BorrowKey("ana-orchard"))
    @Test fun `one you wait for`() = page("borrow-wait", "Waitlist", BorrowKey("ana-salt"))

    private fun ComposeUiTest.there(what: SemanticsMatcher) = waitUntil(timeoutMillis = 5_000) { waitForIdle(); onAllNodes(what).fetchSemanticsNodes().isNotEmpty() }

    private fun lending(name: String, edge: ShelfEdge?) {
        if (edge != null) service.built = ShelfLook(ShelfStyle.Oak, edge = edge)
        draw(name, "All books", { select(Tab.Library) }) {
            onNode(hasContentDescription("Shelf")).performSemanticsAction(SemanticsActions.OnClick)
            there(hasText("Lending (2)"))
            onNode(hasText("Lending (2)")).performSemanticsAction(SemanticsActions.OnClick)
            there(hasText("At home"))
        }
    }

    @Test fun `lending on a plain shelf`() = lending("lending", null)
    @Test fun `lending on a shelf with labels`() = lending("lending-labels", ShelfEdge.Labels)
    @Test fun `lending on a thin shelf`() = lending("lending-names", ShelfEdge.Names)
}
