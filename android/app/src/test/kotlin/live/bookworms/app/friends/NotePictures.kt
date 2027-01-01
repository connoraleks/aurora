package live.bookworms.app.friends

import androidx.compose.ui.semantics.SemanticsActions
import androidx.compose.ui.test.ComposeUiTest
import androidx.compose.ui.test.ExperimentalTestApi
import androidx.compose.ui.test.hasClickAction
import androidx.compose.ui.test.hasSetTextAction
import androidx.compose.ui.test.hasText
import androidx.compose.ui.test.isSelectable
import androidx.compose.ui.test.isToggleable
import androidx.compose.ui.test.performScrollTo
import androidx.compose.ui.test.performSemanticsAction
import androidx.compose.ui.test.performTextReplacement
import java.time.LocalDateTime
import java.time.ZoneId
import live.bookworms.app.data.BookDetails
import live.bookworms.app.data.BookRow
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
import live.bookworms.app.shell.MainScreen
import live.bookworms.app.shell.Places
import live.bookworms.rules.NoteKind
import live.bookworms.rules.Person
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner

/** Books friends recommend and the notes they leave in them: sending one, on a book's page, and on Social. */
@OptIn(ExperimentalTestApi::class)
@RunWith(RobolectricTestRunner::class)
class NotePictures {
    private val service = FakeBackend(Session.SignedIn(ME, "sam@example.com", true)).withNotes().apply {
        me = Me("Sam Reed", "sam")
        val priya = Person("priya", "priya_reads", "Priyadarshini Venkataraghavan-Montgomery")
        people = people.filter { it.person.id != priya.id } + Someone(priya)
        friendIds = friendIds + priya.id
        askedYou = askedYou.take(1)
        notesToYou = notesToYou + noteOf("n-long", "priya", NoteKind.Spot, "I had to put it down and walk around the block here. Tell me you saw it coming, because I did not, and I've been waiting since Tuesday for somebody to talk to about the letter in the lamp.", 31.0, reached = true, hoursAgo = 2)
        book = BookRow("salt", "The Salt Road", authors = listOf("Ines Duarte"))
        details = BookDetails(pageCount = 272)
        books = listOf(row("The Salt Road", "reading", 41.6, "Ines Duarte", id = "c1").let { it.copy(book = it.book.copy(id = "salt")) })
    }

    private fun app(name: String, until: String, places: Places, then: ComposeUiTest.() -> Unit) = picture(name, until = hasText(until), then = then) {
        MainScreen(service, copiesHere(), Account(ME, "sam@example.com"), places, { LocalDateTime.ofInstant(NOON, ZoneId.systemDefault()) }) {}
    }

    private fun ComposeUiTest.comes(words: String) = waitUntil(timeoutMillis = 5_000) { waitForIdle(); onAllNodes(hasText(words)).fetchSemanticsNodes().isNotEmpty() }
    private fun ComposeUiTest.press(words: String) = onNode(hasText(words) and hasClickAction()).performSemanticsAction(SemanticsActions.OnClick)

    /** The book's page with what you sent each other on it. */
    private fun page(name: String, then: ComposeUiTest.() -> Unit) = app(name, "1 note waiting", Places().apply { open(BookKey("salt")) }) {
        press("Friends")
        comes("Share with friends")
        then()
    }

    private fun sheet(name: String, then: ComposeUiTest.() -> Unit) = page(name) {
        press("Share with friends")
        comes("To")
        for (who in listOf("Ana Reyes", "Priyadarshini Venkataraghavan-Montgomery")) onNode(isToggleable() and hasText(who)).performSemanticsAction(SemanticsActions.OnClick)
        then()
    }

    @Test fun `recommending a book`() = sheet("notes-recommend") { onNode(hasSetTextAction()).performTextReplacement("This is so you. Trust me.") }

    @Test fun `leaving a note at a spot`() = sheet("notes-spot") {
        onNode(isSelectable() and hasText("Note at a spot")).performSemanticsAction(SemanticsActions.OnClick)
        press("Leave the note")
        comes("Write the note first.")
    }

    @Test fun `what you sent each other about a book`() = page("notes-book") { onNode(hasText("Share with friends") and hasClickAction()).performScrollTo() }

    @Test fun `what waits for you on Social`() = app("notes-social", "For you", Places().apply { friends() }) { comes("“This is so you. Trust me.”") }
}
