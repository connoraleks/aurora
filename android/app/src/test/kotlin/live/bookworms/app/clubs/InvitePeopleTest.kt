package live.bookworms.app.clubs

import android.content.ClipboardManager
import android.content.Intent
import android.os.Looper
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import androidx.compose.ui.semantics.SemanticsActions
import androidx.compose.ui.test.assertIsSelected
import androidx.compose.ui.test.hasClickAction
import androidx.compose.ui.test.hasContentDescription
import androidx.compose.ui.test.hasSetTextAction
import androidx.compose.ui.test.hasText
import androidx.compose.ui.test.isSelectable
import androidx.compose.ui.test.onLast
import androidx.compose.ui.test.performClick
import androidx.compose.ui.test.performScrollTo
import androidx.compose.ui.test.performSemanticsAction
import androidx.compose.ui.test.performTextInput
import androidx.compose.ui.test.performTextReplacement
import java.time.Duration
import kotlinx.coroutines.CompletableDeferred
import live.bookworms.app.data.BackendError
import live.bookworms.app.data.ClubCareBackend
import live.bookworms.app.data.InviteLink
import live.bookworms.app.design.everyTargetIsBigEnough
import live.bookworms.app.friends.NOON
import live.bookworms.rules.ClubRole
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test
import org.robolectric.Shadows.shadowOf
import org.robolectric.annotation.Config

class InvitePeopleTest : OnClubs() {
    private var open by mutableStateOf(true)
    private val model by lazy { ClubInvites(service, "tide", notes, { yourClubs.runs("tide") }) { NOON } }
    private fun show() {
        later { yourClubs.load() }
        onClubs { if (open) InvitePeopleSheet(model, yourClubs) { open = false } }
        appears("Priya Nair")
    }
    private fun role(role: ClubRole) {
        service.clubs = service.clubs.map { if (it.id == "tide") it.copy(role = role) else it }
    }
    private val box get() = page.onNode(hasSetTextAction() and hasText("Search by name or @username"))
    private fun press(name: String) = called(name).performSemanticsAction(SemanticsActions.OnClick)
    private fun search(words: String) {
        box.performTextInput(words)
        shadowOf(Looper.getMainLooper()).idleFor(Duration.ofMillis(300))
    }
    /** In the question over the sheet, which has buttons of that name too. */
    private fun answer(name: String) = page.onAllNodes(hasText(name) and hasClickAction()).onLast().performClick()
    private fun choice(name: String) = page.onNode(isSelectable() and hasText(name))
    private fun changes() = service.asked.filter { it.startsWith("inviteToClub") || it.startsWith("make") || it.startsWith("revoke") || it.startsWith("cancel") }

    @Test fun `your friends, how each stands, and who waits`() {
        show()
        for (words in listOf("Pick a friend or find someone by name. They'll get an invite to accept or decline.", "@priya_reads", "In the club", "Declined recently", "WAITING FOR AN ANSWER", "Tom Okafor")) assertTrue(words, has(says(words)))
        assertFalse("a friend needs no saying so here", has(says("· friend")))
        called("Invite Priya Nair").assertExists()
        called("Invite Ana Reyes").assertDoesNotExist()
        called("Cancel Tom Okafor").assertExists()
        page.everyTargetIsBigEnough()
    }

    @Test fun `opened before anybody asked for your clubs`() {
        service.before = { throw lost }
        onClubs { InvitePeopleSheet(model, yourClubs) {} }
        appears("You're not connected. Connect to see this club.")
        service.before = {}
        button("Try again").performSemanticsAction(SemanticsActions.OnClick)
        appears("Create invite link")
    }

    @Test fun `asking somebody, and taking it back`() {
        show()
        press("Invite Priya Nair")
        appears("Invited")
        called("Cancel Priya Nair").assertExists()
        press("Cancel Priya Nair")
        until { has(hasContentDescription("Invite Priya Nair")) }
        assertEquals(listOf("inviteToClub tide priya", "cancelInvite asked-priya"), changes())
    }

    @Test fun `while it's on its way it says so, and only once`() {
        val gate = CompletableDeferred<Unit>()
        service.before = { if (it.startsWith("inviteToClub")) gate.await() }
        show()
        val tap = called("Invite Priya Nair").fetchSemanticsNode().config[SemanticsActions.OnClick].action!!
        page.runOnUiThread { tap(); tap() }
        appears("Inviting…")
        gate.complete(Unit)
        appears("Invited")
        assertEquals(1, changes().size)
    }

    @Test fun `looking for somebody`() {
        show()
        search("quinn")
        appears("Not taking invites")
        assertFalse(has(hasText("Priya Nair")))
        box.performTextReplacement("")
        appears("Priya Nair")
        search("priya")
        appears("@priya_reads · friend")
    }

    @Test fun `nobody by that name isn't the same as no answer`() {
        show()
        search("zzz")
        appears("Nobody found by that name. If they're not on Book Worms yet, send them a link.")
        service.before = { if (it.startsWith("inviteOptions")) throw lost }
        box.performTextReplacement("tom")
        shadowOf(Looper.getMainLooper()).idleFor(Duration.ofMillis(300))
        appears("Couldn't search for people")
        service.before = {}
        button("Try again").performSemanticsAction(SemanticsActions.OnClick)
        shadowOf(Looper.getMainLooper()).idleFor(Duration.ofMillis(300))
        appears("Invited")
    }

    @Test fun `without friends it says how they get there`() {
        service.askable = emptyMap()
        service.pending = emptyMap()
        later { yourClubs.load() }
        onClubs { InvitePeopleSheet(model, yourClubs) {} }
        appears("Add friends and they'll show up here. You can also search for anyone by name.")
        assertFalse(has(says("WAITING FOR an answer")))
    }

    @Test fun `a no is said`() {
        show()
        service.before = { if (it.startsWith("inviteToClub")) throw BackendError(400, "P0001", "too many invites today, try again tomorrow") }
        press("Invite Priya Nair")
        appears("That's a lot of invites for one day.")
    }

    @Test fun `without a connection`() {
        later { yourClubs.load() }
        service.before = { if (it.startsWith("invite") || it.startsWith("pending")) throw lost }
        onClubs { InvitePeopleSheet(model, yourClubs) {} }
        appears("You're not connected. Connect to see who you can invite.")
        appears("You're not connected. Connect to see the club's links.")
        service.before = {}
        page.onAllNodes(hasText("Try again"))[0].performSemanticsAction(SemanticsActions.OnClick)
        appears("Priya Nair")
        appears("ABCDE-23456")
    }

    // Links

    @Test fun `a link says what it is and how often it was used`() {
        service.links = mapOf("tide" to service.links.getValue("tide") + InviteLink("l-3", "SHARE23456", ClubRole.Member, "2027-01-07T12:00:00+00:00", null, 0, true))
        show()
        for (words in listOf("ABCDE-23456", "Expires Jan 7 · 2 used", "FGHJK-23456", "Expires Jan 30 · 1 of 5 used", "Made with Share · Expires Jan 7 · 0 used")) assertTrue(words, has(hasText(words)))
        assertEquals("only the admin's is marked", 1, page.onAllNodes(hasText("admin")).fetchSemanticsNodes().size)
        page.everyTargetIsBigEnough()
    }

    @Test fun `sharing and copying it`() {
        show()
        press("Share ABCDE-23456")
        val sent = shadowOf(page.activity).nextStartedActivity.getParcelableExtra(Intent.EXTRA_INTENT, Intent::class.java)!!
        assertEquals("Join my book club on Book Worms\nhttps://bookworms.live/join/ABCDE23456", sent.getStringExtra(Intent.EXTRA_TEXT))
        press("Copy link ABCDE-23456")
        appears("Copied")
        assertEquals("https://bookworms.live/join/ABCDE23456", page.activity.getSystemService(ClipboardManager::class.java).primaryClip!!.getItemAt(0).text)
        press("Copy link FGHJK-23456")
        until { page.onAllNodes(hasText("Copied")).fetchSemanticsNodes().size == 1 }
    }

    @Test fun `making one`() {
        show()
        choice("7 days").assertIsSelected()
        choice("Member").assertIsSelected()
        choice("Admin").performScrollTo().performClick()
        choice("30 days").performScrollTo().performClick()
        button("Create invite link").performScrollTo().performClick()
        appears("MADEA-AAAA3")
        assertEquals(listOf("makeInviteLink tide Admin 2027-01-30T12:00:00Z"), changes())
    }

    @Test fun `only the owner makes admins`() {
        role(ClubRole.Admin)
        show()
        assertFalse(has(hasText("JOINS AS")))
        assertTrue("it is asked how long", has(hasText("EXPIRES")))
        button("Create invite link").performScrollTo().performClick()
        until { changes().size == 1 }
        assertEquals("makeInviteLink tide Member 2027-01-07T12:00:00Z", changes().single())
    }

    @Test fun `one that wasn't made says so`() {
        show()
        service.before = { if (it.startsWith("make")) throw BackendError(500, "XX000", "no") }
        button("Create invite link").performScrollTo().performClick()
        appears("Couldn't create that link. Try again.")
    }

    @Test fun `revoking asks first`() {
        show()
        press("Revoke ABCDE-23456")
        appears("Revoke this link?")
        appears("Nobody can join with it anymore.")
        answer("Cancel")
        goes("Revoke this link?")
        assertTrue(changes().isEmpty())
        press("Revoke ABCDE-23456")
        answer("Revoke")
        goes("ABCDE-23456")
        assertEquals(listOf("revokeInviteLink l-1"), changes())
        press("Revoke FGHJK-23456")
        answer("Revoke")
        appears("No active links")
        appears("Create one and share it. Anyone with it can join until it expires.")
    }

    @Test fun `when you aren't an admin anymore, there's nothing left to do here`() {
        show()
        role(ClubRole.Member)
        service.before = { if (it.startsWith("inviteToClub")) throw BackendError(403, ClubCareBackend.NOT_YOURS, "only club admins can invite people") }
        press("Invite Priya Nair")
        appears("Only club admins can invite people.")
        goes("Priya Nair")
        assertFalse(has(hasText("Create invite link")))
    }

    @Test fun `a link stays what it was when you can't revoke it anymore`() {
        show()
        role(ClubRole.Member)
        service.before = { if (it.startsWith("revokeInviteLink")) { service.links = emptyMap(); throw BackendError(403, ClubCareBackend.NOT_YOURS, "") } }
        press("Revoke ABCDE-23456")
        answer("Revoke")
        appears("Only club admins can revoke a link.")
    }

    @Test fun `one that fails after the sheet was closed is told, and isn't there the next time`() {
        show()
        val held = CompletableDeferred<Unit>()
        service.before = { if (it.startsWith("make")) { held.await(); throw BackendError(500, "XX000", "no") } }
        button("Create invite link").performScrollTo().performClick()
        until { changes().size == 1 }
        called("Close").performClick()
        until { !open }
        held.complete(Unit)
        until { notes.now.value?.text == "Couldn't create that link. Try again." }
        open = true
        appears("Priya Nair")
        assertFalse(has(hasText("Couldn't create that link. Try again.")))
    }

    @Test fun `what you typed and picked is there when the phone turned`() {
        show()
        search("priya")
        choice("30 days").performScrollTo().performClick()
        turn.emulateSavedInstanceStateRestore()
        appears("@priya_reads · friend")
        choice("30 days").assertIsSelected()
    }

    @Config(fontScale = 2f)
    @Test fun `with large text it all fits`() {
        show()
        page.everyTargetIsBigEnough()
        press("Invite Priya Nair")
        appears("Invited")
    }

    @Test fun `closing it is no question`() {
        show()
        called("Close").performClick()
        until { !open }
    }
}
