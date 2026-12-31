package live.bookworms.app.clubs

import androidx.compose.ui.semantics.SemanticsActions
import androidx.compose.ui.test.ComposeUiTest
import androidx.compose.ui.test.ExperimentalTestApi
import androidx.compose.ui.test.hasScrollToNodeAction
import androidx.compose.ui.test.hasSetTextAction
import androidx.compose.ui.test.hasText
import androidx.compose.ui.test.onFirst
import androidx.compose.ui.test.performScrollToNode
import androidx.compose.ui.test.performSemanticsAction
import androidx.compose.ui.test.performTextInput
import java.time.LocalDateTime
import java.time.ZoneId
import live.bookworms.app.data.FakeBackend
import live.bookworms.app.data.InvitePreview
import live.bookworms.app.data.ME
import live.bookworms.app.data.Me
import live.bookworms.app.data.Session
import live.bookworms.app.data.copiesHere
import live.bookworms.app.design.picture
import live.bookworms.app.friends.NOON
import live.bookworms.app.library.row
import live.bookworms.app.shell.Account
import live.bookworms.app.shell.MainScreen
import live.bookworms.app.shell.Places
import live.bookworms.rules.Bookplate
import live.bookworms.rules.ClubLook
import live.bookworms.rules.ClubRole
import live.bookworms.rules.PlateFrame
import live.bookworms.rules.PlateInk
import live.bookworms.rules.PlateMotif
import live.bookworms.rules.WebLink
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner

@RunWith(RobolectricTestRunner::class)
class ClubPictures {
    private val service = FakeBackend(Session.SignedIn(ME, "sam@example.com", true)).withClubs().apply {
        me = Me("Sam Reed", "sam")
        clubs = clubs.map { if (it.id == "tide") it.copy(look = ClubLook(Bookplate(PlateFrame.entries.first(), PlateInk.entries.first(), PlateMotif.Feather, "TW"))) else it }
        books = listOf(row("The Salt Road", "reading", 41.0, "Ines Duarte", id = "salt").let { it.copy(book = it.book.copy(id = ROAD.id)) })
    }

    private fun app(name: String, to: String? = null) = picture(name, until = hasText("Your clubs"), then = {
        if (to != null) onAllNodes(hasScrollToNodeAction()).onFirst().performScrollToNode(hasText(to, substring = true))
    }) {
        MainScreen(service, copiesHere(), Account(ME, "sam@example.com"), Places().apply { clubs() }, { LocalDateTime.ofInstant(NOON, ZoneId.systemDefault()) }) {}
    }

    @Test fun `your clubs`() = app("clubs")

    @Test fun `and further down`() = app("clubs-end", "Got an invite link?")

    @OptIn(ExperimentalTestApi::class)
    private fun ComposeUiTest.typed(field: String, words: String) = onNode(hasSetTextAction() and hasText(field)).performTextInput(words)

    @OptIn(ExperimentalTestApi::class)
    @Test fun `starting one`() = picture("clubs-start", until = hasText("Your clubs"), then = {
        onAllNodes(hasScrollToNodeAction()).onFirst().performScrollToNode(hasText("Start a club"))
        onNode(hasText("Start a club")).performSemanticsAction(SemanticsActions.OnClick)
        waitUntil(timeoutMillis = 5_000) { waitForIdle(); onAllNodes(hasText("Create club")).fetchSemanticsNodes().isNotEmpty() }
        typed("Club name", "Night Owls")
    }) { MainScreen(service, copiesHere(), Account(ME, "sam@example.com"), Places().apply { clubs() }, { LocalDateTime.ofInstant(NOON, ZoneId.systemDefault()) }) {} }

    @Test fun `joining one`() {
        service.invites = mapOf("ABCDE23456" to InvitePreview("owls", "Night Owls", 6, ClubRole.Admin, ClubLook(Bookplate(PlateFrame.entries.last(), PlateInk.entries.last(), PlateMotif.Coffee), motto = "One more chapter")))
        picture("clubs-join", until = hasText("Join club")) {
            MainScreen(service, copiesHere(), Account(ME, "sam@example.com"), Places().apply { follow(WebLink.Join("ABCDE23456")) }, { LocalDateTime.ofInstant(NOON, ZoneId.systemDefault()) }) {}
        }
    }

    @Test fun `in no club yet`() {
        service.clubs = emptyList()
        service.clubCards = emptyMap()
        service.invitations = emptyList()
        app("clubs-none")
    }
}
