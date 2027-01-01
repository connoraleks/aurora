package live.bookworms.app.clubs

import androidx.compose.ui.test.ComposeUiTest
import androidx.compose.ui.test.ExperimentalTestApi
import androidx.compose.ui.test.hasContentDescription
import androidx.compose.ui.test.hasText
import androidx.compose.ui.test.performClick
import java.time.LocalDateTime
import java.time.ZoneId
import live.bookworms.app.data.FakeBackend
import live.bookworms.app.data.ME
import live.bookworms.app.data.Me
import live.bookworms.app.data.Rsvp
import live.bookworms.app.data.Session
import live.bookworms.app.data.copiesHere
import live.bookworms.app.design.picture
import live.bookworms.app.friends.NOON
import live.bookworms.app.shell.Account
import live.bookworms.app.shell.ClubMeetingsKey
import live.bookworms.app.shell.MainScreen
import live.bookworms.app.shell.MeetingKey
import live.bookworms.app.shell.OpenedPage
import live.bookworms.app.shell.Places
import live.bookworms.rules.Coming
import live.bookworms.rules.Person
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner

/** When a club meets. */
@OptIn(ExperimentalTestApi::class)
@RunWith(RobolectricTestRunner::class)
class MeetingPictures {
    private val service = FakeBackend(Session.SignedIn(ME, "sam@example.com", true)).withMeetings().apply {
        me = Me("Sam Reed", "sam")
        meetings = meetings.map { if (it.id == "m-1") it.copy(rsvps = it.rsvps + Rsvp(ME, Coming.Going, Person(ME, "sam", "Sam Reed"))) else it }
    }

    private fun meets(name: String, page: OpenedPage, until: String, then: ComposeUiTest.() -> Unit = {}) = picture(name, until = hasText(until, substring = true), then = then) {
        MainScreen(service, copiesHere(), Account(ME, "sam@example.com"), Places().apply { clubs(); open(page) }, { LocalDateTime.ofInstant(NOON, ZoneId.systemDefault()) }) {}
    }

    @Test fun `all of them`() = meets("club-meetings", ClubMeetingsKey("tide"), "First meeting")

    @Test fun `one of them`() = meets("club-meeting", MeetingKey("tide", "m-1"), "Who's coming")

    @Test fun `written anew`() = meets("club-meeting-form", MeetingKey("tide", "m-1"), "Who's coming") { edit() }

    @Test fun `its time`() = meets("club-meeting-time", MeetingKey("tide", "m-1"), "Who's coming") {
        edit()
        onNode(hasContentDescription("Time: ", substring = true)).performClick()
        waitUntil(timeoutMillis = 5_000) { onAllNodes(hasText("Set")).fetchSemanticsNodes().isNotEmpty() }
    }

    private fun ComposeUiTest.edit() {
        onNode(hasContentDescription("Meeting options")).performClick()
        waitUntil(timeoutMillis = 5_000) { onAllNodes(hasText("Edit")).fetchSemanticsNodes().isNotEmpty() }
        onNode(hasText("Edit")).performClick()
        waitUntil(timeoutMillis = 5_000) { onAllNodes(hasText("Starts")).fetchSemanticsNodes().isNotEmpty() }
    }
}
