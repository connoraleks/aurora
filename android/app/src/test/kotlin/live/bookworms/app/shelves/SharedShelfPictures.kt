package live.bookworms.app.shelves

import androidx.compose.ui.semantics.SemanticsActions
import androidx.compose.ui.semantics.SemanticsProperties
import androidx.compose.ui.test.ComposeUiTest
import androidx.compose.ui.test.ExperimentalTestApi
import androidx.compose.ui.test.SemanticsMatcher
import androidx.compose.ui.test.hasClickAction
import androidx.compose.ui.test.hasContentDescription
import androidx.compose.ui.test.hasScrollToNodeAction
import androidx.compose.ui.test.hasText
import androidx.compose.ui.test.performScrollTo
import androidx.compose.ui.test.performScrollToNode
import androidx.compose.ui.test.performSemanticsAction
import androidx.compose.ui.unit.dp
import java.time.LocalDateTime
import java.time.ZoneId
import live.bookworms.app.data.FakeBackend
import live.bookworms.app.data.ME
import live.bookworms.app.data.Session
import live.bookworms.app.data.copiesHere
import live.bookworms.app.design.picture
import live.bookworms.app.friends.NOON
import live.bookworms.app.friends.before
import live.bookworms.app.shell.Account
import live.bookworms.app.shell.MainScreen
import live.bookworms.app.shell.Places
import live.bookworms.app.shell.ShelfKey
import live.bookworms.app.shell.Tab
import live.bookworms.rules.GivenCheer
import live.bookworms.rules.SharedShelf
import live.bookworms.rules.ShelfViewer
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner

/** A shelf on its own page, a friend's and yours, and where friends hear of one. */
@OptIn(ExperimentalTestApi::class)
@RunWith(RobolectricTestRunner::class)
class SharedShelfPictures {
    private val service = FakeBackend(Session.SignedIn(ME, "sam@example.com", true)).withShares()

    private fun draw(name: String, until: String, shelf: String?, then: ComposeUiTest.() -> Unit = {}) = picture(name, until = hasText(until), then = then) {
        MainScreen(service, copiesHere(), Account(ME, "sam@example.com"), Places().apply { select(Tab.Social); if (shelf != null) open(ShelfKey(shelf)) }, { LocalDateTime.ofInstant(NOON, ZoneId.systemDefault()) }) {}
    }

    private fun ComposeUiTest.there(what: SemanticsMatcher) = waitUntil(timeoutMillis = 5_000) { waitForIdle(); onAllNodes(what).fetchSemanticsNodes().isNotEmpty() }
    private fun ComposeUiTest.press(what: SemanticsMatcher) = onNode(what and hasClickAction()).performSemanticsAction(SemanticsActions.OnClick)
    private fun change(id: String, to: (SharedShelf) -> SharedShelf) { service.shelfPages = service.shelfPages.map { if (it.id == id) to(it) else it } }

    @Test fun `a friend's`() = draw("shelf-friend", "Cozy for beginners", "cozy")
    @Test fun `somebody's whose link you have`() {
        change("cozy") { it.copy(viewer = ShelfViewer.Link, canAnswer = false, cheers = emptyList(), replies = emptyList(), sharedAt = null) }
        draw("shelf-link", "Cozy for beginners", "cozy")
    }

    /** Yours, which friends have heard of. */
    private fun shared() {
        service.mine = service.mine.map { if (it.id == "rainy") it.copy(numbered = true) else it }
        change("rainy") {
            it.copy(
                sharedAt = before(60 * 26), cheers = listOf(GivenCheer("clap", "leo"), GivenCheer("fire", "ana")), replies = listOf(service.said("a1", service.somebody("leo"), "I'd start with the second")),
                books = listOf(SharedShelf.Entry("kettle", KETTLE, "For the kind of rain that lasts all weekend.")),
            )
        }
    }

    @Test fun yours() {
        shared()
        draw("shelf-own", "Rainy days", "rainy")
    }
    @Test fun `sending it to one friend`() {
        shared()
        draw("shelf-send", "Rainy days", "rainy") {
            there(hasText("Send to one friend"))
            press(hasText("Send to one friend"))
            there(hasText("Send to a friend"))
        }
    }

    @Test fun `and its books, with a note half written`() {
        shared()
        draw("shelf-own-books", "Rainy days", "rainy") {
            val note = hasContentDescription("Edit the note on Kettle and Crow")
            there(note)
            press(note)
            there(hasText("Save"))
            onNode(hasText("Add books")).performScrollTo()
        }
    }

    @Test fun `who sees it`() = draw("shelf-audience", "Rainy days", "rainy") {
        press(hasContentDescription("Who can see it", substring = true))
        there(hasText("Anyone with the link"))
    }

    @Test fun `a book for a friend's shelf`() = draw("shelf-suggest", "Cozy for beginners", "cozy") {
        press(hasText("Suggest a book"))
        there(hasText("Search for a book to suggest"))
    }

    @Test fun `in Activity`() = draw("shelf-activity", "For you", null) {
        waitForIdle()
        val page = onNode(hasScrollToNodeAction() and SemanticsMatcher.keyIsDefined(SemanticsProperties.VerticalScrollAxisRange))
        page.performScrollToNode(hasText("No Salt Road?", substring = true))
        // Out from under the tabs.
        page.performSemanticsAction(SemanticsActions.ScrollBy) { it(0f, with(density) { 220.dp.toPx() }) }
    }
}
