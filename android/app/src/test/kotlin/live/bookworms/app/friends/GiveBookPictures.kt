package live.bookworms.app.friends

import androidx.compose.ui.semantics.SemanticsActions
import androidx.compose.ui.semantics.SemanticsProperties
import androidx.compose.ui.test.ComposeUiTest
import androidx.compose.ui.test.ExperimentalTestApi
import androidx.compose.ui.test.SemanticsMatcher
import androidx.compose.ui.test.hasContentDescription
import androidx.compose.ui.test.hasScrollToNodeAction
import androidx.compose.ui.test.hasText
import androidx.compose.ui.test.performScrollToNode
import androidx.compose.ui.test.performSemanticsAction
import java.time.LocalDateTime
import java.time.ZoneId
import live.bookworms.app.data.BackendError
import live.bookworms.app.data.FakeBackend
import live.bookworms.app.data.ME
import live.bookworms.app.data.Session
import live.bookworms.app.data.copiesHere
import live.bookworms.app.design.picture
import live.bookworms.app.library.row
import live.bookworms.app.shell.Account
import live.bookworms.app.shell.MainScreen
import live.bookworms.app.shell.PersonKey
import live.bookworms.app.shell.Places
import live.bookworms.app.shell.Tab
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner

/** Giving a friend a book they want to read, from their page. */
@OptIn(ExperimentalTestApi::class)
@RunWith(RobolectricTestRunner::class)
class GiveBookPictures {
    private val service = FakeBackend(Session.SignedIn(ME, "sam@example.com", true)).withPeople().apply {
        anaShows { it.copy(books = it.books + row("Piranesi", "want_to_read", author = "Susanna Clarke")) }
        gift = giftOf()
    }
    private val choice = hasText("Give to Ana")

    private fun ComposeUiTest.there(what: SemanticsMatcher) = waitUntil(timeoutMillis = 5_000) { waitForIdle(); onAllNodes(what).fetchSemanticsNodes().isNotEmpty() }

    private fun held(name: String, then: ComposeUiTest.() -> Unit) = picture(name, until = hasText("Ana Reyes"), then = {
        val book = hasContentDescription("Piranesi by", substring = true) and SemanticsMatcher.keyIsDefined(SemanticsActions.OnLongClick)
        val list = onNode(hasScrollToNodeAction() and SemanticsMatcher.keyIsDefined(SemanticsProperties.VerticalScrollAxisRange))
        waitUntil(timeoutMillis = 5_000) { waitForIdle(); runCatching { list.performScrollToNode(book) }.isSuccess }
        onNode(book).performSemanticsAction(SemanticsActions.OnLongClick)
        there(choice)
        then()
    }) {
        MainScreen(service, copiesHere(), Account(ME, "sam@example.com"), Places().apply { select(Tab.Social); open(PersonKey("ana_reads")) }, { LocalDateTime.ofInstant(NOON, ZoneId.systemDefault()) }) {}
    }

    private fun ComposeUiTest.opens(shows: SemanticsMatcher) {
        onNode(choice).performSemanticsAction(SemanticsActions.OnClick)
        there(shows)
    }

    @Test fun `the menu of a book they want`() = held("give-menu") { there(hasText("Print book · Bookshop.org")) }
    @Test fun `how to send it`() = held("give-sheet") {
        there(hasText("Print book · Bookshop.org"))
        opens(hasText("Pick how to give it"))
    }
    @Test fun `when the stores couldn't be asked`() {
        service.before = { if (it.startsWith("gift")) throw BackendError(503, "website", "no") }
        held("give-failed") {
            there(hasText("Couldn't load the stores"))
            opens(hasText("Try again"))
        }
    }
}
