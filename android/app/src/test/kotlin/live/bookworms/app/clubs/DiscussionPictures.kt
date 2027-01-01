package live.bookworms.app.clubs

import androidx.compose.ui.test.ComposeUiTest
import androidx.compose.ui.test.ExperimentalTestApi
import androidx.compose.ui.semantics.SemanticsActions
import androidx.compose.ui.test.hasClickAction
import androidx.compose.ui.test.hasContentDescription
import androidx.compose.ui.test.hasScrollToNodeAction
import androidx.compose.ui.test.hasSetTextAction
import androidx.compose.ui.test.performSemanticsAction
import androidx.compose.ui.test.performTextInput
import androidx.compose.ui.test.hasText
import androidx.compose.ui.test.onFirst
import androidx.compose.ui.test.performScrollToNode
import java.time.LocalDateTime
import java.time.ZoneId
import live.bookworms.app.data.FakeBackend
import live.bookworms.app.data.ME
import live.bookworms.app.data.Me
import live.bookworms.app.data.Session
import live.bookworms.app.data.copiesHere
import live.bookworms.app.design.picture
import live.bookworms.app.friends.NOON
import live.bookworms.app.shell.Account
import live.bookworms.app.shell.DiscussionKey
import live.bookworms.app.shell.MainScreen
import live.bookworms.app.shell.Places
import live.bookworms.rules.FinishTime
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner

/** What a club says about its book. */
@OptIn(ExperimentalTestApi::class)
@RunWith(RobolectricTestRunner::class)
class DiscussionPictures {
    private val service = FakeBackend(Session.SignedIn(ME, "sam@example.com", true)).withTalk().apply {
        me = Me("Sam Reed", "sam")
        talks = talks.mapValues { (_, talk) -> talk.copy(passages = talk.passages.map { it.copy(quote = "The tide kept its own books, and every debt in them was written in salt.") }) }
    }

    private fun discussion(name: String, until: String, then: ComposeUiTest.() -> Unit = {}) = picture(name, until = hasText(until, substring = true), then = then) {
        MainScreen(service, copiesHere(), Account(ME, "sam@example.com"), Places().apply { clubs(); open(DiscussionKey("tide", "cb-salt")) }, { LocalDateTime.ofInstant(NOON, ZoneId.systemDefault()) }) {}
    }

    @Test fun `while you read it`() = discussion("discussion", "Showing discussion up to")

    @Test fun `a passage, and what's new`() = discussion("discussion-passage", "Showing discussion up to") {
        onAllNodes(hasScrollToNodeAction()).onFirst().performScrollToNode(hasText("So that's what the salt is for.", substring = true))
        onAllNodes(hasScrollToNodeAction()).onFirst().performScrollToNode(hasText("The map is wrong", substring = true))
    }

    private fun ComposeUiTest.comes(words: String) = waitUntil(timeoutMillis = 5_000) { mainClock.advanceTimeBy(100); waitForIdle(); onAllNodes(hasText(words, substring = true)).fetchSemanticsNodes().isNotEmpty() }

    @Test fun `saying something about some pages`() = discussion("discussion-write", "Showing discussion up to") {
        onAllNodes(hasScrollToNodeAction()).onFirst().performScrollToNode(hasContentDescription("About Page 131", substring = true))
        onNode(hasContentDescription("About Page 131", substring = true)).performSemanticsAction(SemanticsActions.OnClick)
        comes("A page or pages")
        onNode(hasText("A page or pages") and hasClickAction()).performSemanticsAction(SemanticsActions.OnClick)
        comes("New comment")
    }

    @Test fun `and answering`() = discussion("discussion-reply", "Showing discussion up to") {
        onAllNodes(hasScrollToNodeAction()).onFirst().performScrollToNode(hasContentDescription("Reply to Ana Reyes"))
        onNode(hasContentDescription("Reply to Ana Reyes")).performSemanticsAction(SemanticsActions.OnClick)
        comes("Replying to")
        onNode(hasSetTextAction()).performTextInput("It reads differently once you know who wrote it.")
    }

    @Test fun `once the club is through with it`() {
        service.talks = service.talks.mapValues { (_, talk) -> talk.copy(finished = true) }
        service.books = service.books.map { if (it.bookId == ROAD.id) it.copy(status = "finished") else it }
        service.clubTimes = mapOf("cb-salt" to listOf(FinishTime("ana", "ana", "Ana Reyes", format = "ebook", place = 1, days = 7), FinishTime(ME, "sam", "Sam Reed", format = "audiobook", place = 2, days = 9), FinishTime("leo", "leo", "Leo Park", day = 4, percent = 71.9)))
        discussion("discussion-finished", "Fastest finish")
    }
}
