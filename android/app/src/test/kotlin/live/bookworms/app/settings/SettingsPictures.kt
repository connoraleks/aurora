package live.bookworms.app.settings

import androidx.compose.runtime.remember
import androidx.compose.ui.semantics.SemanticsActions
import androidx.compose.ui.test.ComposeUiTest
import androidx.compose.ui.test.ExperimentalTestApi
import androidx.compose.ui.test.SemanticsMatcher
import androidx.compose.ui.test.hasContentDescription
import androidx.compose.ui.test.hasScrollAction
import androidx.compose.ui.test.hasSetTextAction
import androidx.compose.ui.test.hasText
import androidx.compose.ui.test.isHeading
import androidx.compose.ui.test.onNodeWithContentDescription
import androidx.compose.ui.test.onNodeWithText
import androidx.compose.ui.test.performClick
import androidx.compose.ui.test.performSemanticsAction
import androidx.compose.ui.unit.dp
import java.time.LocalDateTime
import live.bookworms.app.data.AccountSettings
import live.bookworms.app.data.FakeBackend
import live.bookworms.app.data.ME
import live.bookworms.app.data.Me
import live.bookworms.app.data.MyClub
import live.bookworms.app.data.MyShelf
import live.bookworms.app.data.Session
import live.bookworms.app.data.copiesHere
import live.bookworms.app.design.picture
import live.bookworms.app.friends.reader
import live.bookworms.app.library.row
import live.bookworms.app.shell.Account
import live.bookworms.app.shell.AudibleKey
import live.bookworms.app.shell.GenresKey
import live.bookworms.app.shell.MainScreen
import live.bookworms.app.shell.NoticeKey
import live.bookworms.app.shell.OpenedPage
import live.bookworms.app.shell.Places
import live.bookworms.app.shell.SettingsKey
import live.bookworms.app.shell.Tab
import live.bookworms.rules.Bookplate
import live.bookworms.rules.ClubRole
import live.bookworms.rules.PlateFrame
import live.bookworms.rules.PlateInk
import live.bookworms.rules.PlateMotif
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner

@OptIn(ExperimentalTestApi::class)
@RunWith(RobolectricTestRunner::class)
class SettingsPictures {
    private val service = FakeBackend(Session.SignedIn(ME, "sam@example.com", true)).apply {
        me = Me("Sam Reed", "sam_reads")
        people = listOf(reader("ana", "Ana Reyes"))
        friendIds = listOf("ana")
        clubs = listOf(MyClub("thursday", "Thursday Night Readers", ClubRole.Member, 4))
        profile = profile.copy(username = "sam_reads", displayName = "Sam Reed", bio = "Sea stories, slow mysteries and anything with a map in the front.", genres = listOf("Fantasy", "Mystery", "Nautical"))
        settings = AccountSettings(defaultFormat = "physical")
        books = listOf(row("The Lantern Keeper", percent = 42.0, author = "Mara Ellison", id = "a").copy(totalPages = 320), row("A Quiet Orchard", "want_to_read", author = "Ines Calder", id = "c"))
        mine = listOf(MyShelf("s1", "Winter reading", "For the long evenings", listOf("a", "c")))
        reports = 2
    }
    private val copies = copiesHere()

    private fun draw(name: String, page: OpenedPage? = SettingsKey, tab: Tab = Tab.Home, shown: SemanticsMatcher = hasText("Who can see my reading"), then: ComposeUiTest.() -> Unit = {}) = picture(name, until = shown, then = then) {
        MainScreen(service, copies, remember { Account(ME, "sam@example.com") }, remember { Places().apply { select(tab); page?.let(::open) } }, { LocalDateTime.of(2026, 12, 30, 19, 0) }) {}
    }

    /** With this at the top, or as near to it as the page goes. */
    private fun ComposeUiTest.at(heading: String) {
        val down = onNode(isHeading() and hasText(heading)).fetchSemanticsNode().positionInRoot.y - with(density) { 80.dp.toPx() }
        onNode(hasScrollAction() and !hasSetTextAction()).performSemanticsAction(SemanticsActions.ScrollBy) { it(0f, down) }
    }
    private fun ComposeUiTest.tap(name: String) = onNodeWithText(name).performSemanticsAction(SemanticsActions.OnClick)

    @Test fun `settings from the top`() = draw("settings")

    @Test fun `your picture`() {
        service.bookplate = Bookplate(PlateFrame.Round, PlateInk.Oxblood, PlateMotif.Lighthouse, "SR")
        draw("settings-picture") {
            tap("Add a picture")
            waitUntil(timeoutMillis = 5_000) { onAllNodes(hasText("Use my bookplate")).fetchSemanticsNodes().isNotEmpty() }
            onNodeWithContentDescription("Fox").performSemanticsAction(SemanticsActions.OnClick)
        }
    }

    @Test fun `how you read`() = draw("settings-reading") { at("Appearance") }

    @Test fun `who sees what`() = draw("settings-privacy") { at("Privacy") }

    @Test fun `your account`() = draw("settings-account") { at("Account") }

    @Test fun `about Book Worms`() = draw("settings-about") { at("About") }

    @Test fun `your genres`() = draw("settings-genres", GenresKey, shown = hasText("3 of", substring = true))

    @Test fun `a note to us`() = draw("settings-feedback") { tap("Send feedback") }

    @Test fun `deleting your account`() = draw("settings-delete") { tap("Delete account…") }

    @Test fun `logging from Audible`() = draw("audible-steps", AudibleKey, shown = hasText("Not working?"))

    @Test fun `a license`() = draw("settings-license", NoticeKey("supabase-kt"), shown = hasText("Jan Tennert", substring = true))

    @Test fun `who sees a shelf`() = draw("shelf-audience", null, Tab.Library, hasContentDescription("Shelf")) {
        onNodeWithContentDescription("Shelf").performClick()
        waitUntil(timeoutMillis = 5_000) { onAllNodes(hasText("Winter reading (2)")).fetchSemanticsNodes().isNotEmpty() }
        onNodeWithText("Winter reading (2)").performClick()
        waitForIdle()
        onNodeWithContentDescription("Shelf").performClick()
        onNodeWithText("Who can see it…").performClick()
    }

    @Test fun `large icons`() {
        service.settings = AccountSettings(iconSize = "large")
        draw("home-large-icons", null, shown = hasText("CONTINUE READING"))
    }
}
