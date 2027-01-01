package live.bookworms.app.clubs

import kotlinx.coroutines.CompletableDeferred
import kotlinx.coroutines.runBlocking
import live.bookworms.app.MainNow
import live.bookworms.app.data.BackendError
import live.bookworms.app.data.ClubCareBackend
import live.bookworms.app.data.FakeBackend
import live.bookworms.app.data.MyClub
import live.bookworms.app.friends.NOON
import live.bookworms.app.library.BookActions
import live.bookworms.app.library.Notes
import live.bookworms.app.library.Old
import live.bookworms.app.library.Outcome
import live.bookworms.app.search.Looking
import live.bookworms.rules.ClubRole
import live.bookworms.rules.InviteState
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Rule
import org.junit.Test

/** Asking people into a club you run, and its links. */
class ClubInvitesTest {
    @get:Rule val main = MainNow()

    private val service = FakeBackend().withClubs()
    private val notes = Notes()
    private var looks = 0
    private var runs: Boolean? = true
    private val lost = BackendError(null, "offline", "")
    private val broken = BackendError(500, "XX000", "no")
    private val slow = BackendError(504, "timeout", "")
    private val notYours = BackendError(403, ClubCareBackend.NOT_YOURS, "only club admins can invite people")

    private fun invites() = main.kept(ClubInvites(service, "tide", notes, { looks++; runs }) { NOON })
    private fun opened(work: suspend (ClubInvites) -> Unit) = runBlocking {
        val invites = invites().apply { load() }
        service.asked.clear()
        work(invites)
    }

    private fun ClubInvites.type(words: String) {
        look(words)
        main.after(300)
    }

    private val ClubInvites.now get() = people.value
    private val ClubInvites.states get() = now.options?.associate { it.person.id to it.state }
    private val ClubInvites.waiting get() = now.pending.map { it.person.id }
    private val ClubInvites.codes get() = links.value?.map { it.id }
    private fun who(id: String) = service.somebody(id)
    private fun fails(part: String, error: BackendError) {
        service.before = { if (it.startsWith(part)) throw error }
    }
    /** It's done, and the answer doesn't come. With [then], nothing after it does either. */
    private fun loses(part: String, then: Boolean = false) {
        var gone = false
        service.after = { if (it.startsWith(part)) { gone = true; throw slow } }
        service.before = { if (then && gone) throw lost }
    }
    private fun changes() = service.asked.filter { it.startsWith("inviteToClub") || it.startsWith("make") || it.startsWith("revoke") || it.startsWith("cancel") }

    // Who there is

    @Test fun `your friends are there at once, with who waits and the links`() = opened { invites ->
        assertEquals(mapOf("ana" to InviteState.Member, "ines" to InviteState.Declined, "priya" to InviteState.CanInvite), invites.states)
        assertEquals(listOf("tom"), invites.waiting)
        assertEquals(listOf("l-1", "l-2"), invites.codes)
        assertNull(invites.trouble.value)
    }

    @Test fun `nothing is known before the first answer`() {
        val invites = invites()
        assertNull(invites.now.options)
        assertNull(invites.links.value)
    }

    @Test fun `somebody is looked for a moment after you stop typing, from two letters on`() = opened { invites ->
        invites.type("t")
        assertEquals("your friends stay with one letter", 3, invites.now.options?.size)
        invites.look("to")
        assertEquals(Looking.Loading, invites.now.are)
        invites.look("tom ")
        assertTrue(service.asked.isEmpty())
        main.after(300)
        assertEquals(listOf("inviteOptions tide tom"), service.asked)
        assertEquals(mapOf("tom" to InviteState.Invited), invites.states)
        assertEquals(Looking.Done, invites.now.are)
        invites.look("")
        assertEquals(3, invites.now.options?.size)
        assertEquals(Looking.Idle, invites.now.are)
    }

    @Test fun `an older answer never comes over a newer one`() = opened { invites ->
        val gate = CompletableDeferred<Unit>()
        service.before = { if (it == "inviteOptions tide pri") gate.await() }
        invites.type("pri")
        invites.type("qui")
        gate.complete(Unit)
        main.after(300)
        assertEquals(setOf("quiet"), invites.states?.keys)
    }

    @Test fun `while it looks, those from before who fit stay`() = opened { invites ->
        invites.type("in") // Ines, and Quinn.
        assertEquals(setOf("ines", "quiet"), invites.states?.keys)
        invites.look("ine")
        assertEquals(setOf("ines"), invites.states?.keys)
        assertEquals(Looking.Loading, invites.now.are)
    }

    @Test fun `a search that couldn't be asked isn't nobody, and can be tried again`() = opened { invites ->
        fails("inviteOptions", lost)
        invites.type("tom")
        assertEquals(Looking.Failed, invites.now.are)
        service.before = {}
        invites.again()
        main.after(300)
        assertEquals(setOf("tom"), invites.states?.keys)
    }

    @Test fun `what couldn't be asked stays unknown, and says why`() = runBlocking {
        fails("inviteOptions", lost)
        val invites = invites().apply { load() }
        assertNull(invites.now.options)
        assertEquals(listOf("tom"), invites.waiting)
        assertEquals(Old.Offline, invites.trouble.value)
        fails("inviteLinks", broken)
        invites.load()
        assertEquals(3, invites.now.options?.size)
        assertEquals("the links are from before", listOf("l-1", "l-2"), invites.codes)
        assertEquals(Old.Failed, invites.trouble.value)
        service.before = {}
        invites.load()
        assertNull(invites.trouble.value)
    }

    // Asking them

    @Test fun `who you ask waits for an answer, in the search too`() = opened { invites ->
        invites.type("pri")
        val gate = CompletableDeferred<Unit>()
        service.before = { if (it.startsWith("inviteToClub")) gate.await() }
        main.launch { assertEquals(Outcome.Saved, invites.invite(who("priya"))) }
        assertEquals(setOf("priya"), invites.now.sending)
        assertEquals(Outcome.Busy, invites.invite(who("priya")))
        gate.complete(Unit)
        assertTrue(invites.now.sending.isEmpty())
        assertEquals(listOf("priya", "tom"), invites.waiting)
        assertEquals(InviteState.Invited, invites.states!!["priya"])
        invites.look("")
        assertEquals(InviteState.Invited, invites.states!!["priya"])
        assertEquals(listOf("inviteToClub tide priya"), changes())
    }

    @Test fun `who you take it back from can be asked again`() = opened { invites ->
        invites.type("tom")
        assertEquals(Outcome.Saved, invites.cancel(invites.now.pending.single()))
        assertTrue(invites.waiting.isEmpty())
        assertEquals(InviteState.CanInvite, invites.states!!["tom"])
        invites.invite(who("tom"))
        assertEquals(Outcome.Saved, invites.cancel(invites.now.pending.single()))
        assertEquals(listOf("cancelInvite p-tom", "inviteToClub tide tom", "cancelInvite asked-tom"), changes())
    }

    @Test fun `a refusal says why, and shows how it stands now`() = opened { invites ->
        fails("inviteToClub", BackendError(400, "P0001", "they declined recently"))
        service.askable = service.askable.mapValues { (_, all) -> all.map { if (it.person.id == "priya") it.copy(state = InviteState.Declined) else it } }
        assertEquals(Outcome.Failed("They declined recently. You can invite them again in a few days."), invites.invite(who("priya")))
        assertEquals(InviteState.Declined, invites.states!!["priya"])
        fails("inviteToClub", BackendError(400, "P0001", "too many invites today, try again tomorrow"))
        assertEquals(Outcome.Failed("That's a lot of invites for one day. Try again tomorrow."), invites.invite(who("priya")))
        fails("inviteToClub", lost)
        assertEquals(Outcome.Failed(BookActions.OFFLINE), invites.invite(who("priya")))
        fails("inviteToClub", slow)
        assertEquals(Outcome.Failed("Couldn't send that invite. Try again."), invites.invite(who("priya")))
        assertEquals("only a refusal can come from what you are in the club", 0, looks)
    }

    @Test fun `who isn't an admin anymore is told, and what they are is looked up`() = opened { invites ->
        fails("inviteToClub", notYours)
        assertEquals(Outcome.Failed("Only club admins can invite people."), invites.invite(who("priya")))
        assertEquals(1, looks)
        fails("makeInviteLink", notYours)
        assertEquals(Outcome.Failed("You can't create that invite."), invites.make(ClubRole.Admin, 7))
        assertEquals(2, looks)
    }

    @Test fun `an invite whose answer got lost was sent when it waits`() = opened { invites ->
        loses("inviteToClub")
        assertEquals(Outcome.Saved, invites.invite(who("priya")))
        assertEquals(listOf("priya", "tom"), invites.waiting)
    }

    @Test fun `an answer that got lost for good fails, and the next look shows it`() = opened { invites ->
        loses("inviteToClub", then = true)
        assertEquals(Outcome.Failed("Couldn't send that invite. Try again."), invites.invite(who("priya")))
        assertEquals(listOf("tom"), invites.waiting)
        service.before = {}
        invites.load()
        assertEquals(InviteState.Invited, invites.states!!["priya"])
    }

    @Test fun `one that was answered meanwhile can't be taken back`() = opened { invites ->
        val tom = invites.now.pending.single()
        service.pending = emptyMap()
        service.askable = service.askable.mapValues { (_, all) -> all.map { if (it.person.id == "tom") it.copy(state = InviteState.Member) else it } }
        assertEquals(Outcome.Failed("That invite isn't open any more."), invites.cancel(tom))
        assertTrue(invites.waiting.isEmpty())
        assertEquals("it may be that you aren't an admin", 1, looks)
    }

    @Test fun `taking back whose answer got lost is done when it doesn't wait anymore`() = opened { invites ->
        loses("cancelInvite")
        assertEquals(Outcome.Saved, invites.cancel(invites.now.pending.single()))
        assertTrue(invites.waiting.isEmpty())
        service.after = {}
        invites.invite(who("tom"))
        fails("cancelInvite", slow)
        assertEquals(Outcome.Failed("Couldn't cancel that invite. Try again."), invites.cancel(invites.now.pending.single()))
        assertEquals(listOf("tom"), invites.waiting)
    }

    // Links

    @Test fun `a link lasts as long as you say, for who you say`() = opened { invites ->
        assertEquals(Outcome.Saved, invites.make(ClubRole.Admin, 30))
        assertEquals(listOf("makeInviteLink tide Admin 2027-01-30T12:00:00Z"), changes())
        assertEquals(listOf("link-3", "l-1", "l-2"), invites.codes)
        assertEquals(Outcome.Saved, invites.revoke(invites.links.value!!.first()))
        assertEquals(listOf("l-1", "l-2"), invites.codes)
    }

    @Test fun `two taps make one link`() = opened { invites ->
        val gate = CompletableDeferred<Unit>()
        service.before = { if (it.startsWith("make")) gate.await() }
        main.launch { invites.make(ClubRole.Member, 7) }
        assertEquals(Outcome.Busy, invites.make(ClubRole.Member, 7))
        gate.complete(Unit)
        assertEquals(1, changes().size)
    }

    @Test fun `a link whose answer got lost isn't made twice`() = opened { invites ->
        loses("makeInviteLink")
        assertEquals(Outcome.Saved, invites.make(ClubRole.Member, 7))
        assertEquals(listOf("link-3", "l-1", "l-2"), invites.codes)
        service.after = {}
        loses("makeInviteLink", then = true)
        assertEquals(Outcome.Failed("Couldn't create that link. Try again."), invites.make(ClubRole.Member, 7))
        assertEquals(Outcome.Failed(BookActions.OFFLINE), invites.make(ClubRole.Member, 7))
        service.before = {}
        assertEquals("the one from before is there", Outcome.Saved, invites.make(ClubRole.Member, 7))
        assertEquals(4, invites.codes?.size)
        assertEquals(2, changes().size)
    }

    @Test fun `another kind of link is made even when one got lost`() = opened { invites ->
        loses("makeInviteLink", then = true)
        invites.make(ClubRole.Member, 7)
        service.before = {}
        service.after = {}
        assertEquals(Outcome.Saved, invites.make(ClubRole.Admin, 7))
        assertEquals(listOf(ClubRole.Admin, ClubRole.Member), invites.links.value!!.take(2).map { it.role })
        assertEquals(Outcome.Saved, invites.make(ClubRole.Member, 7))
        assertEquals("that one was settled", 5, invites.codes?.size)
    }

    @Test fun `one that wasn't made can be tried again`() = opened { invites ->
        fails("makeInviteLink", broken)
        assertEquals(Outcome.Failed("Couldn't create that link. Try again."), invites.make(ClubRole.Member, 7))
        fails("makeInviteLink", lost)
        assertEquals(Outcome.Failed(BookActions.OFFLINE), invites.make(ClubRole.Member, 7))
        service.before = {}
        assertEquals(Outcome.Saved, invites.make(ClubRole.Member, 7))
        assertEquals(3, invites.codes?.size)
    }

    @Test fun `a link somebody else revoked is gone, and one whose answer got lost too`() = opened { invites ->
        val (first, second) = invites.links.value!!
        service.links = mapOf("tide" to listOf(second))
        assertEquals(Outcome.Saved, invites.revoke(first))
        assertEquals(listOf("l-2"), invites.codes)
        fails("revokeInviteLink", broken)
        assertEquals(Outcome.Failed("Couldn't revoke that link. Try again."), invites.revoke(second))
        assertEquals(listOf("l-2"), invites.codes)
        service.before = {}
        loses("revokeInviteLink")
        assertEquals(Outcome.Saved, invites.revoke(second))
        assertTrue(invites.codes!!.isEmpty())
    }

    @Test fun `who isn't an admin anymore hasn't revoked a link, though they aren't shown one`() = opened { invites ->
        val first = invites.links.value!!.first()
        service.before = { if (it.startsWith("revokeInviteLink")) { service.links = emptyMap(); throw notYours } }
        runs = false
        assertEquals(Outcome.Failed("Only club admins can revoke a link."), invites.revoke(first))
        runs = null
        assertEquals("when nobody can say what you are", Outcome.Failed("Couldn't revoke that link. Try again."), invites.revoke(first))
    }

    @Test fun `a lost answer about a link says nothing to who isn't an admin anymore`() = opened { invites ->
        val first = invites.links.value!!.first()
        service.before = { if (it.startsWith("revokeInviteLink")) { service.links = emptyMap(); throw slow } }
        runs = false
        assertEquals(Outcome.Failed("Couldn't revoke that link. Try again."), invites.revoke(first))
    }

    @Test fun `the longest link stays within what the database allows when this phone's clock is ahead`() = opened { invites ->
        assertEquals(Outcome.Saved, invites.make(ClubRole.Member, 90))
        assertEquals(listOf("makeInviteLink tide Member 2027-03-31T11:00:00Z"), changes())
    }

    @Test fun `the smallest club you run`() {
        fun club(id: String, role: ClubRole, members: Int) = MyClub(id, id, role, members)
        assertNull(smallestYouRun(listOf(club("a", ClubRole.Member, 1))))
        assertEquals("c", smallestYouRun(listOf(club("a", ClubRole.Member, 1), club("b", ClubRole.Owner, 5), club("c", ClubRole.Admin, 3), club("d", ClubRole.Owner, 3)))?.id)
    }
}
