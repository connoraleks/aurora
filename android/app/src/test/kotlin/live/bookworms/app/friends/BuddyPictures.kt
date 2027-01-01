package live.bookworms.app.friends

import androidx.compose.ui.semantics.SemanticsActions
import androidx.compose.ui.test.ComposeUiTest
import androidx.compose.ui.test.ExperimentalTestApi
import androidx.compose.ui.test.hasClickAction
import androidx.compose.ui.test.hasText
import androidx.compose.ui.test.isSelectable
import androidx.compose.ui.test.isToggleable
import androidx.compose.ui.test.performScrollTo
import androidx.compose.ui.test.performSemanticsAction
import java.time.LocalDateTime
import java.time.ZoneId
import live.bookworms.app.data.BookDetails
import live.bookworms.app.data.BookRow
import live.bookworms.app.data.ChapterLists
import live.bookworms.app.data.FakeBackend
import live.bookworms.app.data.ME
import live.bookworms.app.data.Me
import live.bookworms.app.data.Session
import live.bookworms.app.data.Someone
import live.bookworms.app.data.copiesHere
import live.bookworms.app.design.picture
import live.bookworms.app.library.row
import live.bookworms.app.shell.Account
import live.bookworms.app.shell.BookKey
import live.bookworms.app.shell.BuddyReadKey
import live.bookworms.app.shell.MainScreen
import live.bookworms.app.shell.Places
import live.bookworms.rules.Person
import live.bookworms.rules.TextChapter
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner

/** Reading a book together: starting it, where it waits, its page and its weeks. */
@OptIn(ExperimentalTestApi::class)
@RunWith(RobolectricTestRunner::class)
class BuddyPictures {
    private val service = FakeBackend(Session.SignedIn(ME, "sam@example.com", true)).withNotes().withBuddies().apply {
        me = Me("Sam Reed", "sam")
        val priya = Person("priya", "priya_reads", "Priyadarshini Venkataraghavan-Montgomery")
        people = people.filter { it.person.id != priya.id } + Someone(priya)
        friendIds = friendIds + priya.id
        book = BookRow("salt", "The Salt Road", authors = listOf("Ines Duarte"))
        details = BookDetails(pageCount = 272)
        chapters = ChapterLists(text = List(20) { TextChapter("Chapter ${it + 1}", it * 5.0) })
        books = listOf(row("The Salt Road", "reading", 41.6, "Ines Duarte", id = "c1").let { it.copy(book = it.book.copy(id = "salt")) })
    }

    private fun app(name: String, until: String, places: Places, then: ComposeUiTest.() -> Unit) = picture(name, until = hasText(until), then = then) {
        MainScreen(service, copiesHere(), Account(ME, "sam@example.com"), places, { LocalDateTime.ofInstant(NOON, ZoneId.systemDefault()) }) {}
    }

    private fun ComposeUiTest.comes(words: String) = waitUntil(timeoutMillis = 5_000) { waitForIdle(); onAllNodes(hasText(words)).fetchSemanticsNodes().isNotEmpty() }
    private fun ComposeUiTest.press(words: String) = onNode(hasText(words) and hasClickAction()).performSemanticsAction(SemanticsActions.OnClick)
    private fun ComposeUiTest.tick(words: String) = onNode(isToggleable() and hasText(words)).performSemanticsAction(SemanticsActions.OnClick)

    @Test fun `starting one`() = app("buddies-start", "Friends", Places().apply { open(BookKey("salt")) }) {
        press("Friends")
        comes("Share with friends")
        press("Share with friends")
        comes("To")
        onNode(isSelectable() and hasText("Buddy read")).performSemanticsAction(SemanticsActions.OnClick)
        tick("Ana Reyes")
        tick("Add dates")
        onNode(hasText("Start the buddy read") and hasClickAction()).performScrollTo()
    }

    @Test fun `where they wait on Social`() = app("buddies-social", "For you", Places().apply { friends() }) {
        waitUntil(timeoutMillis = 5_000) { waitForIdle(); onAllNodes(hasText("With Ana and Leo", substring = true)).fetchSemanticsNodes().isNotEmpty() }
    }

    @Test fun `its page`() = app("buddies-page", "Where everyone is", Places().apply { open(BuddyReadKey("b-salt")) }) {
        comes("Notes along the way")
    }

    @Test fun `the rest of its page`() = app("buddies-page-end", "Where everyone is", Places().apply { open(BuddyReadKey("b-salt")) }) {
        comes("Invite friends")
        onNode(hasText("Leave this buddy read") and hasClickAction()).performScrollTo()
    }

    @Test fun `its weeks`() = app("buddies-weeks", "Where everyone is", Places().apply { open(BuddyReadKey("b-salt")) }) {
        press("Change the schedule")
        comes("Clear the schedule")
    }

    @Test fun `asked into one`() = app("buddies-invited", "You're invited", Places().apply { open(BuddyReadKey("b-emma")) }) {}

    @Test fun `asking more in`() = app("buddies-invite", "Where everyone is", Places().apply { open(BuddyReadKey("b-salt")) }) {
        comes("Invite friends")
        press("Invite friends")
        comes("Send invitations")
        onAllNodes(isToggleable())[0].performSemanticsAction(SemanticsActions.OnClick)
    }

    @Test fun `where they are on a book`() = app("buddies-book", "1 note waiting", Places().apply { open(BookKey("salt")) }) {
        press("Friends")
        comes("Share with friends")
        onNode(hasText("Share with friends") and hasClickAction()).performScrollTo()
    }
}
