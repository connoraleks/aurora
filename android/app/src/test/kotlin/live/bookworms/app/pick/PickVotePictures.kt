package live.bookworms.app.pick

import androidx.compose.runtime.remember
import androidx.compose.ui.test.ComposeUiTest
import androidx.compose.ui.test.ExperimentalTestApi
import androidx.compose.ui.test.hasClickAction
import androidx.compose.ui.test.hasContentDescription
import androidx.compose.ui.test.hasText
import androidx.compose.ui.test.performClick
import java.io.File
import java.time.Duration
import java.time.Instant
import java.time.LocalDateTime
import live.bookworms.app.data.FakeBackend
import live.bookworms.app.data.ME
import live.bookworms.app.data.Me
import live.bookworms.app.data.PickVote
import live.bookworms.app.data.SavedCopies
import live.bookworms.app.data.Session
import live.bookworms.app.design.picture
import live.bookworms.app.library.row
import live.bookworms.app.shell.Account
import live.bookworms.app.shell.MainScreen
import live.bookworms.app.shell.PickVoteKey
import live.bookworms.app.shell.Places
import live.bookworms.rules.PickVoteBook
import live.bookworms.rules.PickVotes
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.RuntimeEnvironment

@OptIn(ExperimentalTestApi::class)
@RunWith(RobolectricTestRunner::class)
class PickVotePictures {
    private val service = FakeBackend(Session.SignedIn(ME, "sam@example.com", true)).apply { me = Me("Sam Reed", "sam") }
    private val copies = SavedCopies(File(RuntimeEnvironment.getApplication().cacheDir, "copies"))

    private fun draw(name: String, until: String, then: ComposeUiTest.() -> Unit = {}) {
        service.books = listOf(row("The Glass Orchard", "want_to_read", author = "Priya Nair"), row("Winter Ferry", "want_to_read", author = "Jonas Holm"), row("Small Rain", "want_to_read", author = "Mara Ellison"), row("Salt", "reading", author = "Ines Okafor"))
        picture(name, until = hasText(until), then = then) {
            MainScreen(service, copies, remember { Account(ME, "sam@example.com") }, remember { Places().apply { open(PickVoteKey) } }, { LocalDateTime.of(2026, 12, 29, 19, 0) }) {}
        }
    }

    /** The list, once your books are in it. */
    private fun ComposeUiTest.list() {
        onNode(hasContentDescription("Add a book")).performClick()
        waitUntil(timeoutMillis = 5_000) { onAllNodes(hasContentDescription("The Glass Orchard", substring = true) and hasClickAction()).fetchSemanticsNodes().isNotEmpty() }
    }

    private fun ComposeUiTest.add(title: String) {
        list()
        onNode(hasContentDescription(title, substring = true) and hasClickAction()).performClick()
        waitUntil(timeoutMillis = 5_000) { onAllNodes(hasContentDescription("Remove $title")).fetchSemanticsNodes().isNotEmpty() }
    }

    @Test fun `asking friends`() = draw("vote-ask", PickVotes.INVITE) {
        add("The Glass Orchard")
        add("Winter Ferry")
    }

    @Test fun `picking a book for it`() = draw("vote-books", PickVotes.INVITE) { list() }

    @Test fun `how it's going`() {
        service.vote = PickVote(
            "k3m9x2ab", "Sam", Instant.now().plus(Duration.ofHours(71)).toString(), closed = false, 5,
            listOf(PickVoteBook("book-1", "The Glass Orchard", listOf("Priya Nair"), votes = 3), PickVoteBook("book-2", "Winter Ferry", listOf("Jonas Holm"), votes = 2), PickVoteBook("book-3", "Small Rain", listOf("Mara Ellison"), votes = 0)),
        )
        draw("vote-open", "Your vote is open")
    }
}
