package live.bookworms.app.clubs

import android.graphics.Color
import androidx.compose.ui.semantics.SemanticsActions
import androidx.compose.ui.test.ComposeUiTest
import androidx.compose.ui.test.ExperimentalTestApi
import androidx.compose.ui.test.hasClickAction
import androidx.compose.ui.test.hasText
import androidx.compose.ui.test.performScrollTo
import androidx.compose.ui.test.performSemanticsAction
import java.time.LocalDateTime
import java.time.ZoneId
import androidx.compose.ui.test.hasContentDescription
import live.bookworms.app.data.ClubBook
import live.bookworms.app.data.FakeBackend
import live.bookworms.app.data.InvitePreview
import live.bookworms.app.data.ME
import live.bookworms.app.data.Me
import live.bookworms.app.data.Session
import live.bookworms.app.data.copiesHere
import live.bookworms.app.design.picture
import live.bookworms.app.friends.NOON
import live.bookworms.app.share.card
import live.bookworms.app.shell.Account
import live.bookworms.app.shell.ClubBooksKey
import live.bookworms.app.shell.ClubSettingsKey
import live.bookworms.app.shell.MainScreen
import live.bookworms.app.shell.Places
import live.bookworms.app.shell.VoteKey
import live.bookworms.rules.ClubRole
import live.bookworms.rules.ClubShowing
import live.bookworms.rules.ClubStage
import live.bookworms.rules.VoteStatus
import live.bookworms.rules.WebLink
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner

/** What a club shares of its vote and its next book, and what the link opens. */
@OptIn(ExperimentalTestApi::class)
@RunWith(RobolectricTestRunner::class)
class ShowingPictures {
    private val service = FakeBackend(Session.SignedIn(ME, "sam@example.com", true)).apply {
        withVote(VoteStatus.Voting)
        me = Me("Sam Reed", "sam")
        itIs = NOON
        drawn = card(1080, 1080, Color.rgb(28, 24, 38), Color.rgb(243, 185, 65))
    }

    private fun on(name: String, until: String, go: Places.() -> Unit, then: ComposeUiTest.() -> Unit = {}) = picture(name, until = hasText(until), then = then) {
        MainScreen(service, copiesHere(), Account(ME, "sam@example.com"), Places().apply(go), { LocalDateTime.ofInstant(NOON, ZoneId.systemDefault()) }) {}
    }

    private fun link(name: String, until: String, stage: ClubStage) {
        service.invites = mapOf("ABCDE23456" to InvitePreview("owls", "Night Owls", 6, ClubRole.Member, showing = ClubShowing(stage, "March pick", if (stage == ClubStage.UpNext) 3 else 14, SHOWN)))
        on(name, until, { follow(WebLink.Join("ABCDE23456")) })
    }

    @Test fun `on the vote`() {
        service.withShowing()
        on("showing-vote", "Share", { clubs(); open(VoteKey("tide")) })
    }

    @Test fun `beside what's up next`() {
        service.withShowing(ClubStage.UpNext)
        service.clubPages += "tide" to service.clubPages.getValue("tide").let { it.copy(books = it.books + listOf(HILD, CIRCE).map { book -> ClubBook("cb-${book.id}", book, current = false) }) }
        on("showing-up-next", "Share", { clubs(); open(ClubBooksKey("tide")) }) {
            onNode(hasContentDescription("Options for Circe")).performScrollTo()
            waitForIdle()
        }
    }

    @Test fun `as a picture, or only the link`() {
        service.withShowing()
        on("showing-sheet", "Share", { clubs(); open(VoteKey("tide")) }) {
            onNode(hasText("Share") and hasClickAction()).performSemanticsAction(SemanticsActions.OnClick)
            waitUntil(timeoutMillis = 5_000) { waitForIdle(); onAllNodes(hasText("Save to your photos")).fetchSemanticsNodes().isNotEmpty() }
            onNode(hasText("Share the link") and hasClickAction()).performScrollTo()
            waitForIdle()
        }
    }

    @Test fun `who may`() = on("showing-switch", "Let every member share", { clubs(); open(ClubSettingsKey("tide", atSwitches = true)) })

    @Test fun `the link of a vote`() = link("showing-link-vote", "Vote on our next book", ClubStage.Voting)

    @Test fun `of nominations`() = link("showing-link-suggest", "Help choose our next book", ClubStage.Nominating)

    @Test fun `of what's up next`() = link("showing-link-next", "Up next for Night Owls", ClubStage.UpNext)
}
