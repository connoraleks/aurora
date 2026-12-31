package live.bookworms.app.clubs

import android.content.ClipData
import android.content.ClipboardManager
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import androidx.compose.ui.test.assertIsNotEnabled
import androidx.compose.ui.test.hasContentDescription
import androidx.compose.ui.test.hasSetTextAction
import androidx.compose.ui.test.performClick
import androidx.compose.ui.test.performTextInput
import androidx.compose.ui.test.performTextReplacement
import kotlinx.coroutines.CompletableDeferred
import live.bookworms.app.data.BackendError
import live.bookworms.app.data.InvitePreview
import live.bookworms.app.design.everyTargetIsBigEnough
import live.bookworms.app.usage.Counted
import live.bookworms.app.usage.LocalCounts
import live.bookworms.rules.Bookplate
import live.bookworms.rules.ClubLook
import live.bookworms.rules.ClubRole
import live.bookworms.rules.PlateFrame
import live.bookworms.rules.PlateInk
import live.bookworms.rules.PlateMotif
import live.bookworms.rules.Screen
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

class JoinClubTest : OnClubs() {
    private var start by mutableStateOf<String?>("")
    private val counted = Counted()

    init {
        service.invites = mapOf(
            OWLS to InvitePreview("owls", "Night Owls", 6, ClubRole.Admin, ClubLook(Bookplate(PlateFrame.entries.first(), PlateInk.entries.first(), PlateMotif.Feather), motto = "One more chapter")),
            TIDE to InvitePreview("tide", "Tidewater", 4, ClubRole.Member),
        )
    }

    private fun show() = onClubs {
        CompositionLocalProvider(LocalCounts provides counted) { start?.let { JoinClubSheet(service, yourClubs, notes, it, { id -> opened += "club $id" }) { start = null } } }
    }
    private fun field() = page.onNode(hasSetTextAction())
    private fun looked() = service.asked.filter { it.startsWith("previewInvite") }.map { it.substringAfter(' ') }

    @Test fun `a code that's typed shows the club before you join`() {
        show()
        appears("Paste the invite link, or type the code.")
        field().performTextInput("abcde")
        page.waitForIdle()
        assertTrue("half a code isn't looked up", looked().isEmpty())
        field().performTextInput("-23456")
        appears("Night Owls")
        for (words in listOf("You're invited to join", "One more chapter", "6 members · you'll join as an admin", "Night Owls' emblem: quill")) assertTrue(words, has(says(words)))
        page.everyTargetIsBigEnough()
        button("Join club").performClick()
        until { opened == listOf("club owls") }
        assertEquals(null, start)
        assertTrue(service.clubs.any { it.id == "owls" })
        assertEquals(listOf(OWLS), looked())
    }

    @Test fun `it counts as a screen of its own`() {
        show()
        appears("Join a club")
        until { Screen.JoinAClub in counted.screens }
    }

    @Test fun `a link that opened the app is looked up at once`() {
        start = OWLS
        show()
        appears("Night Owls")
        assertTrue(has(says("ABCDE-23456")))
    }

    @Test fun `and one that comes while it's open takes its place`() {
        start = OWLS
        show()
        appears("Night Owls")
        start = TIDE
        appears("Tidewater")
        assertFalse(has(says("Night Owls")))
    }

    @Test fun `what you typed since stays when the phone turns`() {
        start = OWLS
        show()
        appears("Night Owls")
        field().performTextReplacement("FGHJK")
        turn.emulateSavedInstanceStateRestore()
        assertTrue(has(says("FGHJK")))
        assertFalse(has(says("ABCDE-23456")))
    }

    @Test fun `a link is pasted with one tap`() {
        page.activity.getSystemService(ClipboardManager::class.java).setPrimaryClip(ClipData.newPlainText(null, "Join us: https://bookworms.live/join/ABCDE23456?from=chat"))
        show()
        called("Paste invite").performClick()
        appears("Night Owls")
    }

    @Test fun `with nothing to paste it says so`() {
        page.activity.getSystemService(ClipboardManager::class.java).clearPrimaryClip()
        show()
        called("Paste invite").performClick()
        appears("There's no text to paste.")
        field().performTextInput("A")
        goes("There's no text to paste.")
    }

    @Test fun `your own club is opened, not joined`() {
        start = TIDE
        show()
        appears("You're already in")
        assertFalse(has(says("4 members")))
        button("Open club").performClick()
        until { opened == listOf("club tide") }
        assertTrue(service.asked.none { it.startsWith("redeemInvite") })
    }

    @Test fun `one that doesn't work says what to do`() {
        show()
        field().performTextInput("ZZZZZ-ZZZZZ")
        appears(BAD)
        field().performTextReplacement("ZZZZZ-ZZZZ")
        goes(BAD)
        field().performTextReplacement("https://bookworms.live/join/nonsense-that-is-long")
        appears(BAD)
        assertEquals("what can't be a code isn't asked about", listOf("ZZZZZZZZZZ"), looked())
    }

    @Test fun `without a connection it doesn't blame the invite`() {
        service.before = { throw lost }
        start = OWLS
        show()
        appears("You're offline. Check your connection and try again.")
        assertFalse(has(says(BAD)))
        service.before = {}
        button("Try again").performClick()
        appears("Night Owls")
        assertFalse(has(says("You're offline")))
    }

    @Test fun `an older answer never stands for a newer code`() {
        val gate = CompletableDeferred<Unit>()
        service.before = { if (it == "previewInvite $OWLS") gate.await() }
        start = OWLS
        show()
        page.waitForIdle()
        field().performTextReplacement(TIDE)
        appears("Tidewater")
        gate.complete(Unit)
        page.waitForIdle()
        assertTrue(has(says("Tidewater")) && !has(says("Night Owls")))
    }

    @Test fun `one that ran out meanwhile says so, and stays`() {
        start = OWLS
        show()
        appears("Night Owls")
        val tide = service.invites - OWLS
        service.invites = emptyMap()
        button("Join club").performClick()
        appears("Couldn't join with that invite. It may have just expired.")
        assertTrue(opened.isEmpty() && start != null)
        service.invites = tide
        field().performTextReplacement(TIDE)
        appears("Tidewater")
        assertFalse("that was about the other one", has(says("Couldn't join")))
    }

    @Test fun `while it joins, a second tap does nothing`() {
        val gate = CompletableDeferred<Unit>()
        service.before = { if (it.startsWith("redeemInvite")) gate.await() }
        start = OWLS
        show()
        appears("Night Owls")
        button("Join club").performClick()
        page.waitForIdle()
        page.onNode(hasContentDescription("Join club")).assertIsNotEnabled()
        gate.complete(Unit)
        until { opened == listOf("club owls") }
    }

    @Test fun `a lost answer lands in the club all the same`() {
        service.after = { if (it == "redeemInvite") throw BackendError(504, "timeout", "") }
        start = OWLS
        show()
        appears("Night Owls")
        button("Join club").performClick()
        until { opened == listOf("club owls") }
    }

    private companion object {
        const val OWLS = "ABCDE23456"
        const val TIDE = "TTTTT22222"
        const val BAD = "This invite doesn't work. It may have expired, been revoked or used up. Ask whoever sent it for a new link."
    }
}
