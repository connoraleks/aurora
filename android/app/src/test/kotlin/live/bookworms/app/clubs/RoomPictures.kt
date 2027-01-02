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
import live.bookworms.app.data.FakeBackend
import live.bookworms.app.data.ME
import live.bookworms.app.data.Me
import live.bookworms.app.data.Session
import live.bookworms.app.data.copiesHere
import live.bookworms.app.design.picture
import live.bookworms.app.friends.NOON
import live.bookworms.app.share.card
import live.bookworms.app.shell.Account
import live.bookworms.app.shell.ClubKey
import live.bookworms.app.shell.ClubPeopleKey
import live.bookworms.app.shell.ClubSettingsKey
import live.bookworms.app.shell.MainScreen
import live.bookworms.app.shell.OpenedPage
import live.bookworms.app.shell.Places
import live.bookworms.rules.Bookplate
import live.bookworms.rules.ClubLook
import live.bookworms.rules.Keepsake
import live.bookworms.rules.PlateFrame
import live.bookworms.rules.PlateInk
import live.bookworms.rules.PlateMotif
import live.bookworms.rules.RoomLook
import live.bookworms.rules.ShelfStyle
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner

/** How a club's room and look are made, and who holds its titles. */
@OptIn(ExperimentalTestApi::class)
@RunWith(RobolectricTestRunner::class)
class RoomPictures {
    private val service = FakeBackend(Session.SignedIn(ME, "sam@example.com", true)).apply {
        withTitles()
        me = Me("Sam Reed", "sam")
        earned = listOf(Keepsake.Mug, Keepsake.Cat, Keepsake.Globe)
        itIs = NOON
    }

    private fun club(name: String, until: String, page: OpenedPage = ClubSettingsKey("tide"), then: ComposeUiTest.() -> Unit = {}) = picture(name, until = hasText(until), then = then) {
        MainScreen(service, copiesHere(), Account(ME, "sam@example.com"), Places().apply { clubs(); open(page) }, { LocalDateTime.ofInstant(NOON, ZoneId.systemDefault()) }) {}
    }

    private fun ComposeUiTest.opens(row: String, until: String) {
        onNode(hasClickAction() and hasText(row)).performSemanticsAction(SemanticsActions.OnClick)
        waitUntil(timeoutMillis = 5_000) { waitForIdle(); onAllNodes(hasText(until)).fetchSemanticsNodes().isNotEmpty() }
    }

    private fun looks(look: ClubLook = ClubLook(), room: RoomLook = RoomLook()) { service.clubPages += "tide" to service.clubPages.getValue("tide").copy(look = look, room = room) }
    private val dressed = ClubLook(Bookplate(PlateFrame.Round, PlateInk.Teal, PlateMotif.Lighthouse, "TW"), "One more chapter", "#1f5136")

    @Test fun `its switches`() = club("club-settings-switches", "Club look", ClubSettingsKey("tide", atSwitches = true))

    @Test fun `decorating its room`() {
        looks(room = RoomLook(ShelfStyle.Oak, listOf(Keepsake.Candle, Keepsake.Cat)))
        club("club-room-sheet", "Club look") { opens("Club room", "2 of 2 set out") }
    }

    @Test fun `a look to start with`() = club("club-look-sheet", "Club look") { opens("Club look", "Make an emblem") }

    @Test fun `and a whole one`() {
        looks(dressed)
        club("club-look-full", "Club look") { opens("Club look", "Remove emblem") }
    }

    @Test fun `the end of it`() {
        looks(dressed)
        club("club-look-end", "Club look") {
            opens("Club look", "Remove emblem")
            onNode(hasText("Optional. One short line, up to 60 characters. It prints in the emblem's ink.")).performScrollTo()
            waitForIdle()
        }
    }

    @Test fun `its card`() {
        service.drawn = card(1080, 1080, Color.rgb(28, 24, 38), Color.rgb(243, 185, 65))
        club("club-card", "Tidewater", ClubKey("tide")) {
            opens("Shelf", "Club card")
            opens("Club card", "Share")
        }
    }

    @Test fun `who holds its titles`() = club("club-titles", "Superlatives", ClubPeopleKey("tide")) {
        onNode(hasText("Superlatives")).performScrollTo()
        waitForIdle()
    }

    @Test fun `before there are any`() {
        service.withTitles(TITLES.copy(titles = emptyList()))
        club("club-titles-none", "Superlatives", ClubPeopleKey("tide")) {
            onNode(hasText("Superlatives")).performScrollTo()
            waitForIdle()
        }
    }
}
