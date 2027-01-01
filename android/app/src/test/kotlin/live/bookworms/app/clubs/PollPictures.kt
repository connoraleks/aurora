package live.bookworms.app.clubs

import androidx.compose.ui.test.ComposeUiTest
import androidx.compose.ui.test.ExperimentalTestApi
import androidx.compose.ui.test.hasSetTextAction
import androidx.compose.ui.test.hasText
import androidx.compose.ui.test.performClick
import androidx.compose.ui.test.performTextReplacement
import java.time.LocalDateTime
import java.time.ZoneId
import live.bookworms.app.data.FakeBackend
import live.bookworms.app.data.ME
import live.bookworms.app.data.Me
import live.bookworms.app.data.PollVote
import live.bookworms.app.data.Session
import live.bookworms.app.data.copiesHere
import live.bookworms.app.design.picture
import live.bookworms.app.friends.NOON
import live.bookworms.app.shell.Account
import live.bookworms.app.shell.MainScreen
import live.bookworms.app.shell.Places
import live.bookworms.app.shell.PollsKey
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner

/** What a club asks itself. */
@OptIn(ExperimentalTestApi::class)
@RunWith(RobolectricTestRunner::class)
class PollPictures {
    private val service = FakeBackend(Session.SignedIn(ME, "sam@example.com", true)).withPolls().apply {
        me = Me("Sam Reed", "sam")
        polls = polls.mapValues { (_, all) -> all.map { if (it.id == "p-when") it.copy(votes = it.votes + PollVote("p-when-0", ME)) else it } }
    }

    private fun asks(name: String, then: ComposeUiTest.() -> Unit = {}) = picture(name, until = hasText("When should we meet in February?"), then = then) {
        MainScreen(service, copiesHere(), Account(ME, "sam@example.com"), Places().apply { clubs(); open(PollsKey("tide")) }, { LocalDateTime.ofInstant(NOON, ZoneId.systemDefault()) }) {}
    }

    @Test fun `all of them`() = asks("club-polls")

    @Test fun `a new one`() = asks("new-poll") {
        onNode(hasText("Start a poll")).performClick()
        waitUntil(timeoutMillis = 5_000) { onAllNodes(hasText("New poll")).fetchSemanticsNodes().isNotEmpty() }
        for ((name, words) in listOf("Question" to "Where should we meet in March?", "Option 1" to "The library", "Option 2" to "Leo's place")) onNode(hasSetTextAction() and hasText(name)).performTextReplacement(words)
    }
}
