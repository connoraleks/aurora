package live.bookworms.app.clubs

import android.content.Intent
import android.graphics.Color
import androidx.compose.ui.test.hasClickAction
import androidx.compose.ui.test.hasContentDescription
import androidx.compose.ui.test.hasText
import androidx.compose.ui.test.isEnabled
import androidx.compose.ui.test.isSelectable
import androidx.compose.ui.test.isSelected
import androidx.core.content.IntentCompat
import live.bookworms.app.data.BackendError
import live.bookworms.app.data.ME
import live.bookworms.app.design.everyTargetIsBigEnough
import live.bookworms.app.share.ForgetsFolders
import live.bookworms.app.share.PictureFiles
import live.bookworms.app.share.PictureStudio
import live.bookworms.app.share.png
import live.bookworms.rules.ClubRole
import live.bookworms.rules.ClubTab
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Before
import org.junit.Rule
import org.junit.Test
import org.robolectric.RuntimeEnvironment
import org.robolectric.Shadows.shadowOf
import org.robolectric.annotation.Config
import org.robolectric.annotation.GraphicsMode

/** What there is to do with a club's room, and its card as a picture. */
@GraphicsMode(GraphicsMode.Mode.NATIVE)
class ClubCardTest : OnTide() {
    @get:Rule val provider = ForgetsFolders()
    private val studio by lazy { PictureStudio(service, PictureFiles(RuntimeEnvironment.getApplication()), copies, ME) }
    private val drawn get() = asked("picture")

    @Before fun aPicture() { service.drawn = png(Color.RED) }

    private fun card() = onClubs { ClubCardSheet(club, studio, { opened += "invite to $it" }) { opened += "close" } }
    private fun ready() = until { has(hasClickAction() and hasText("Share") and isEnabled()) }
    private fun room() = inRoom { ClubPage(club, ClubReads(service, yourClubs, club, "tide", notes) { "2026-12-31" }, MeetingsModel(service, club, yourClubs, store, "tide", ME, notes) { time }, yourBooks, ME, clubDoors, { time }) {} }

    @Test fun `who runs the club can decorate its room and fill its shelf, and everybody has its card`() {
        room()
        appears("Tidewater")
        turnTo(ClubTab.Shelf)
        called("Decorate the club room").press()
        button("Add past books").press()
        button("Club card").press()
        assertEquals(listOf("decorate tide", "past books of tide", "card of tide"), opened)
        page.everyTargetIsBigEnough()
        role(ClubRole.Member)
        later { club.load() }
        until { !has(hasContentDescription("Decorate the club room")) }
        assertFalse(has(hasText("Add past books")))
        button("Club card").press()
        assertEquals("card of tide", opened.last())
    }

    @Test fun `the card names nobody, and goes without a link`() {
        card()
        ready()
        assertEquals(listOf("picture ClubCard(clubId=tide, club=Tidewater) square night"), drawn)
        assertTrue(has(hasText("The picture has the club's name, what it has read, and books you have in common. It names nobody.")))
        assertTrue(has(hasContentDescription("Tidewater's club card, on a picture to share")))
        button("Share").press()
        val sent = shadowOf(page.activity).nextStartedActivity?.let { IntentCompat.getParcelableExtra(it, Intent.EXTRA_INTENT, Intent::class.java) }!!
        assertEquals("tidewater-club-card.png", IntentCompat.getParcelableExtra(sent, Intent.EXTRA_STREAM, android.net.Uri::class.java)!!.lastPathSegment)
        assertNull(sent.getStringExtra(Intent.EXTRA_TEXT))
        called("Close").press()
        until { opened == listOf("close") }
    }

    @Test fun `it opens in the look the app is in`() {
        card()
        ready()
        assertTrue(has(isSelectable() and isSelected() and hasText("Night")))
    }

    @Test fun `who runs the club can go on to invite somebody`() {
        card()
        ready()
        assertTrue(has(hasText("Want someone to join?")))
        button("Invite people").press()
        until { opened == listOf("close", "invite to tide") }
    }

    @Test fun `and a member can't`() {
        role(ClubRole.Member)
        card()
        ready()
        assertFalse(has(hasText("Invite people")))
    }

    @Test fun `offline it says so, and can be tried again`() {
        fails("picture", BackendError(null, "offline", ""))
        card()
        appears("Try again")
        assertFalse(has(hasText("Share")))
        service.before = {}
        button("Try again").press()
        ready()
    }

    @Test fun `out of the club it closes`() {
        card()
        ready()
        service.clubs = emptyList()
        later { club.load() }
        until { "close" in opened }
    }

    @Test @Config(qualifiers = "w320dp-h891dp-xhdpi", fontScale = 2f) fun `in the largest text on the narrowest phone`() {
        card()
        ready()
        page.everyTargetIsBigEnough()
    }
}
