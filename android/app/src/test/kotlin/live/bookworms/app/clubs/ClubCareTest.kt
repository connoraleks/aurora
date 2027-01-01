package live.bookworms.app.clubs

import kotlinx.coroutines.CompletableDeferred
import kotlinx.coroutines.launch
import kotlinx.coroutines.runBlocking
import live.bookworms.app.MainNow
import live.bookworms.app.data.BackendError
import live.bookworms.app.data.ClubCareBackend
import live.bookworms.app.data.ClubSwitch
import live.bookworms.app.data.FakeBackend
import live.bookworms.app.data.ME
import live.bookworms.app.data.copiesIn
import live.bookworms.app.friends.NOON
import live.bookworms.app.library.BookActions
import live.bookworms.app.library.Notes
import live.bookworms.app.library.Old
import live.bookworms.app.library.Outcome
import live.bookworms.rules.ClubLook
import live.bookworms.rules.ClubRole
import live.bookworms.rules.Keepsake
import live.bookworms.rules.ReportReason
import live.bookworms.rules.RoomLook
import live.bookworms.rules.ShelfStyle
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Rule
import org.junit.Test
import org.junit.rules.TemporaryFolder

/** Looking after a club, and getting out of one. */
class ClubCareTest {
    @get:Rule val main = MainNow()
    @get:Rule val folder = TemporaryFolder()

    private val service = FakeBackend().withClubs()
    private val notes = Notes()
    private val copies by lazy { copiesIn(folder.root) }
    private val store by lazy { main.kept(ClubStore(service, copies, ME, notes) { NOON }) }
    private val told = mutableListOf<String>()
    private val lost = BackendError(null, "offline", "")
    private val broken = BackendError(500, "XX000", "no")
    private val slow = BackendError(504, "timeout", "")
    private val notYours = BackendError(403, ClubCareBackend.NOT_YOURS, "only the owner changes roles")

    private fun pageOf(club: String) = main.kept(ClubModel(service, store, copies, ME, club))

    private fun opened(club: String = "tide", work: suspend (ClubCare) -> Unit) = runBlocking {
        store.load()
        main.launch { store.gone.collect { told += it.words } }
        val care = main.kept(ClubCare(service, store, pageOf(club), club, ME, notes)).apply { load() }
        service.asked.clear()
        work(care)
    }

    private val ClubCare.club get() = page.page.value.club
    private fun ClubCare.who(id: String) = club!!.members.first { it.userId == id }
    private val ClubCare.roles get() = club?.members?.associate { it.userId to it.role }
    private val mine get() = store.lists.value!!.clubs.map { it.id }
    private fun failed(words: String) = Outcome.Failed(words)

    /** Neither this nor anything after it comes through. */
    private fun fails(part: String, error: BackendError) {
        service.before = { if (it.startsWith(part)) throw error }
    }

    /** It's done, and the answer doesn't come. With [then], nothing after it does either. */
    private fun loses(part: String, then: Boolean = false) {
        var gone = false
        service.after = { if (it.startsWith(part)) { gone = true; throw slow } }
        service.before = { if (then && gone) throw lost }
    }
    private fun changes(part: String) = service.asked.count { it.startsWith(part) }

    /** Somebody made you this meanwhile. */
    private fun youAre(role: ClubRole) {
        service.clubs = service.clubs.map { if (it.id == "tide") it.copy(role = role) else it }
        service.clubPages = service.clubPages.mapValues { (_, club) -> club.copy(role = role, members = club.members.map { if (it.userId == ME) it.copy(role = role) else it }) }
    }

    // What it's called

    @Test fun `its name and what it's about are saved without the spaces around them, and stand everywhere`() = opened { care ->
        assertEquals(Outcome.Saved, care.describe("  High Tide ", " \n"))
        assertTrue("describeClub tide High Tide, null" in service.asked)
        assertEquals("High Tide", care.club?.name)
        assertNull(care.club?.description)
        assertEquals("High Tide", store.lists.value!!.clubs.first().name)
    }

    @Test fun `a name of only spaces, or too long, isn't sent`() = opened { care ->
        assertEquals(failed("Give your club a name."), care.describe("  ", ""))
        assertEquals(failed("That's 81 characters. A club's name can have 80."), care.describe("x".repeat(81), ""))
        assertEquals(failed("That's 1,001 characters. The description can have 1,000."), care.describe("Tidewater", "x".repeat(1_001)))
        assertEquals(0, changes("describeClub"))
        assertEquals(Outcome.Saved, care.describe("x".repeat(80) + " ", "x".repeat(1_000)))
    }

    @Test fun `a name that couldn't be saved says why, and one that was after all doesn't`() = opened { care ->
        fails("describeClub", broken)
        assertEquals(failed("Couldn't save. Try again."), care.describe("High Tide", ""))
        fails("describeClub", lost)
        assertEquals(failed(BookActions.OFFLINE), care.describe("High Tide", ""))
        assertEquals("Tidewater", care.club?.name)
        loses("describeClub")
        assertEquals(Outcome.Saved, care.describe("High Tide", ""))
        assertEquals("High Tide", care.club?.name)
    }

    @Test fun `what was saved stands also when the club can't be asked again`() = opened { care ->
        var saved = false
        service.after = { if (it.startsWith("describeClub")) saved = true }
        service.before = { if (saved) throw lost }
        assertEquals(Outcome.Saved, care.describe("High Tide", "Sea stories"))
        assertEquals("High Tide", care.club?.name)
        assertEquals("Sea stories", care.club?.description)
        assertEquals(Old.Offline, care.page.page.value.old)
    }

    @Test fun `what you may not do anymore is said, and goes`() = opened { care ->
        youAre(ClubRole.Member)
        fails("describeClub", notYours)
        assertEquals(failed("Only the owner and admins can change the club."), care.describe("High Tide", ""))
        assertEquals(ClubRole.Member, care.club?.role)
    }

    // How it looks

    private val oak = RoomLook(ShelfStyle.Oak, listOf(Keepsake.Candle, Keepsake.Plant))

    @Test fun `its room and its look are saved, and stand at once`() = opened { care ->
        assertEquals(Outcome.Saved, care.decorate(oak, care.club!!.room))
        assertEquals(oak, care.club?.room)
        val look = ClubLook(motto = "Slowly", color = "#1f5136")
        assertEquals(Outcome.Saved, care.dress(look, care.club!!.look))
        assertEquals(look, care.club?.look)
        assertEquals(look, store.lists.value!!.clubs.first().look)
    }

    @Test fun `what was saved of them stands also when the club can't be asked again`() = opened { care ->
        var saved = false
        service.after = { if (it.startsWith("saveClub")) saved = true }
        service.before = { if (saved && !it.startsWith("saveClub")) throw lost }
        val before = care.club!!
        assertEquals(Outcome.Saved, care.decorate(oak, before.room))
        assertEquals(Outcome.Saved, care.dress(ClubLook(motto = "Slowly"), before.look))
        assertEquals(oak to "Slowly", care.club?.run { room to look.motto })
    }

    @Test fun `a lost answer about them is looked up`() = opened { care ->
        loses("saveClubRoom")
        assertEquals(Outcome.Saved, care.decorate(oak, care.club!!.room))
        fails("saveClubRoom", slow)
        assertEquals(failed("Couldn't save. Try again."), care.decorate(RoomLook(ShelfStyle.White), care.club!!.room))
        assertEquals(oak, care.club?.room)
        loses("saveClubLook")
        assertEquals(Outcome.Saved, care.dress(ClubLook(motto = "Slowly"), care.club!!.look))
    }

    @Test fun `who may not says so, and a keepsake nobody earned isn't about that`() = opened { care ->
        assertEquals(failed("You can only set out keepsakes you've earned."), care.decorate(RoomLook(keepsakes = listOf(Keepsake.Cat)), care.club!!.room))
        youAre(ClubRole.Member)
        fails("saveClub", notYours)
        assertEquals(failed("Only the owner and admins can decorate the club's room."), care.decorate(oak, care.club!!.room))
        assertEquals(failed("Only the owner and admins can change how the club looks."), care.dress(ClubLook(motto = "Slowly"), care.club!!.look))
        assertEquals(ClubRole.Member, care.club?.role)
    }

    // Its chat

    @Test fun `the chat's switch moves at once, and back when it wasn't saved`() = opened { care ->
        assertEquals(true, care.switched.value[ClubSwitch.Chat])
        val gate = CompletableDeferred<Unit>()
        service.before = { if (it.startsWith("setClubSwitch")) gate.await() }
        main.launch { care.switch(ClubSwitch.Chat, false) }
        assertEquals(false, care.switched.value[ClubSwitch.Chat])
        gate.complete(Unit)
        assertEquals(setOf("tide"), service.quietClubs)
        fails("setClubSwitch", broken)
        assertEquals(failed("Couldn't save. Try again."), care.switch(ClubSwitch.Chat, true))
        assertEquals(false, care.switched.value[ClubSwitch.Chat])
    }

    @Test fun `the last of quick taps on it is what's saved`() = opened { care ->
        val gate = CompletableDeferred<Unit>()
        service.before = { if (it.startsWith("setClubSwitch")) gate.await() }
        main.launch { care.switch(ClubSwitch.Chat, false) }
        assertEquals(Outcome.Busy, care.switch(ClubSwitch.Chat, true))
        assertEquals(true, care.switched.value[ClubSwitch.Chat])
        gate.complete(Unit)
        assertEquals(listOf("setClubSwitch tide Chat false", "setClubSwitch tide Chat true"), service.asked.filter { it.startsWith("setClubSwitch") })
        assertTrue(service.quietClubs.isEmpty())
        assertEquals(true, care.switched.value[ClubSwitch.Chat])
    }

    @Test fun `a switch whose answer got lost is as the club has it`() = opened { care ->
        loses("setClubSwitch")
        assertEquals(Outcome.Saved, care.switch(ClubSwitch.Chat, false))
        assertEquals(false, care.switched.value[ClubSwitch.Chat])
        youAre(ClubRole.Member)
        service.after = {}
        fails("setClubSwitch", notYours)
        assertEquals(failed("Only the owner and admins can switch the chat on or off."), care.switch(ClubSwitch.Chat, true))
        assertEquals(ClubRole.Member, care.club?.role)
    }

    @Test fun `a switch moved again while it's looked up is never left without an answer`() = opened { care ->
        val looked = CompletableDeferred<Unit>()
        val sent = { service.asked.count { it.startsWith("setClubSwitch") } }
        service.asked.clear()
        // The first isn't saved and nobody hears so, and the second fails as nothing can be asked anymore.
        service.before = { if (it.startsWith("setClubSwitch")) throw if (sent() == 1) slow else lost else if (sent() > 1) throw lost else if (it.startsWith("clubSwitches")) looked.await() }
        main.launch { care.switch(ClubSwitch.Superlatives, true) }
        main.launch { care.switch(ClubSwitch.Superlatives, false) }
        main.launch { care.switch(ClubSwitch.Superlatives, true) }
        looked.complete(Unit)
        assertEquals(2, sent())
        assertEquals("as the club last said it", false, care.switched.value[ClubSwitch.Superlatives])
        service.before = {}
        assertEquals(Outcome.Saved, care.switch(ClubSwitch.Superlatives, true))
        assertEquals(true, care.switched.value[ClubSwitch.Superlatives])
    }

    @Test fun `each switch goes by itself`() = opened { care ->
        val gate = CompletableDeferred<Unit>()
        service.before = { if (it.startsWith("setClubSwitch tide Chat")) gate.await() }
        main.launch { care.switch(ClubSwitch.Chat, false) }
        assertEquals(Outcome.Saved, care.switch(ClubSwitch.Superlatives, true))
        assertEquals(mapOf(ClubSwitch.Chat to false, ClubSwitch.Sharing to false, ClubSwitch.Superlatives to true), care.switched.value)
        // What's asked now is from before the chat was saved, and comes after it.
        val late = CompletableDeferred<Unit>()
        service.after = { if (it == "clubSwitches") late.await() }
        main.launch { care.load() }
        gate.complete(Unit)
        late.complete(Unit)
        assertEquals(mapOf(ClubSwitch.Chat to false, ClubSwitch.Sharing to false, ClubSwitch.Superlatives to true), care.switched.value)
        assertEquals(setOf("tide"), service.quietClubs)
        fails("setClubSwitch", notYours)
        assertEquals(failed("Only the owner and admins can switch superlatives on or off."), care.switch(ClubSwitch.Superlatives, false))
        assertEquals(true, care.switched.value[ClubSwitch.Superlatives])
        assertEquals(failed("Couldn't save. Only the owner and admins can change this."), care.switch(ClubSwitch.Sharing, true))
        assertEquals(false, care.switched.value[ClubSwitch.Sharing])
    }

    @Test fun `who holds the titles is asked again once they're switched on, and off`() = opened { care ->
        service.withTitles()
        service.superlatives = service.superlatives.mapValues { it.value.copy(on = false) }
        care.load()
        assertEquals(false, care.page.page.value.titles?.on)
        assertEquals(Outcome.Saved, care.switch(ClubSwitch.Superlatives, true))
        assertEquals(true, care.page.page.value.titles?.on)
        service.asked.clear()
        care.switch(ClubSwitch.Chat, false)
        assertEquals("the chat changes nothing else", listOf("setClubSwitch tide Chat false"), service.asked.toList())
    }

    @Test fun `only who runs the club is asked about its chat`() = runBlocking {
        store.load()
        val care = main.kept(ClubCare(service, store, pageOf("quiet"), "quiet", ME, notes)).apply { load() }
        assertNull(care.switched.value[ClubSwitch.Chat])
        assertEquals(0, changes("clubSwitches"))
    }

    @Test fun `a chat that couldn't be asked about is unknown, and says why`() = runBlocking {
        store.load()
        fails("clubSwitches", lost)
        val care = main.kept(ClubCare(service, store, pageOf("tide"), "tide", ME, notes)).apply { load() }
        assertNull(care.switched.value[ClubSwitch.Chat])
        assertEquals(Old.Offline, care.trouble.value)
        service.before = {}
        care.load()
        assertEquals(true, care.switched.value[ClubSwitch.Chat])
        assertNull(care.trouble.value)
    }

    // Who is in it

    @Test fun `making an admin, and a member again`() = opened { care ->
        assertEquals(Outcome.Saved, care.setRole(care.who("leo"), ClubRole.Admin))
        assertEquals(ClubRole.Admin, care.roles?.get("leo"))
        assertEquals(Outcome.Saved, care.setRole(care.who("leo"), ClubRole.Member))
        assertEquals(ClubRole.Member, care.roles?.get("leo"))
        fails("setClubRole", broken)
        assertEquals(failed("Couldn't change that. Try again."), care.setRole(care.who("leo"), ClubRole.Admin))
        assertEquals(ClubRole.Member, care.roles?.get("leo"))
    }

    @Test fun `while somebody is changed a second tap does nothing`() = opened { care ->
        val gate = CompletableDeferred<Unit>()
        service.before = { if (it.startsWith("setClubRole")) gate.await() }
        main.launch { care.setRole(care.who("leo"), ClubRole.Admin) }
        assertEquals(setOf("leo"), care.changing.value)
        assertEquals(Outcome.Busy, care.takeOut(care.who("leo")))
        gate.complete(Unit)
        assertTrue(care.changing.value.isEmpty())
        assertEquals(1, changes("setClubRole"))
        assertEquals(0, changes("takeOutOfClub"))
    }

    @Test fun `taking somebody out, who may have left by then`() = opened { care ->
        assertEquals(Outcome.Saved, care.takeOut(care.who("leo")))
        assertFalse("leo" in care.roles!!)
        assertEquals(3, store.lists.value!!.clubs.first().members)
        val ana = care.who("ana")
        service.clubPages = service.clubPages.mapValues { (_, club) -> club.copy(members = club.members.filter { it.userId != "ana" }) }
        fails("takeOutOfClub", notYours)
        assertEquals("they're out, so there's nothing to say", Outcome.Saved, care.takeOut(ana))
        assertFalse("ana" in care.roles!!)
    }

    @Test fun `somebody who couldn't be taken out is still there`() = opened { care ->
        fails("takeOutOfClub", broken)
        assertEquals(failed("Couldn't remove them. Try again."), care.takeOut(care.who("leo")))
        youAre(ClubRole.Member)
        fails("takeOutOfClub", notYours)
        assertEquals(failed("You can't remove them."), care.takeOut(care.who("leo")))
        assertTrue("leo" in care.roles!!)
        assertEquals(ClubRole.Member, care.club?.role)
    }

    @Test fun `handing it over makes you an admin`() = opened { care ->
        assertEquals(Outcome.Saved, care.handOver(care.who("ana")))
        assertEquals(mapOf(ME to ClubRole.Admin, "ana" to ClubRole.Owner, "leo" to ClubRole.Member, "left" to ClubRole.Member), care.roles)
        assertEquals(ClubRole.Admin, care.club?.role)
        assertEquals(ClubRole.Admin, store.lists.value!!.clubs.first().role)
    }

    @Test fun `it's handed over once when the answer gets lost`() = opened { care ->
        loses("handOverClub")
        assertEquals(Outcome.Saved, care.handOver(care.who("ana")))
        assertEquals(ClubRole.Admin, care.club?.role)
        assertEquals(1, changes("handOverClub"))
        service.after = {}
        fails("handOverClub", notYours)
        assertEquals(failed("Only the owner can hand over the club."), care.handOver(care.who("leo")))
    }

    @Test fun `nobody knows whether it was done when nothing can be asked`() = opened { care ->
        loses("takeOutOfClub", then = true)
        assertEquals(failed("Couldn't remove them. Try again."), care.takeOut(care.who("leo")))
        assertTrue("leo" in care.roles!!)
    }

    // Out of it

    @Test fun `leaving takes its page and what the phone kept, and says so once`() = opened("quiet") { care ->
        assertEquals(Outcome.Saved, care.leave())
        assertEquals(1, changes("takeOutOfClub quiet $ME"))
        assertEquals(listOf("tide"), mine)
        assertEquals(listOf("You left Quiet Pages."), told)
        assertNull(copies.read(ME, ClubStore.pageOf("quiet"), ClubCopy.serializer()))
        store.load(force = true)
        assertEquals(1, told.size)
    }

    @Test fun `leaving counts when only its answer, or your clubs, can't be asked`() = opened("quiet") { care ->
        loses("takeOutOfClub")
        assertEquals(Outcome.Saved, care.leave())
        assertEquals(listOf("You left Quiet Pages."), told)
    }

    @Test fun `once out you are out also when nothing can be asked after it`() = opened("quiet") { care ->
        var out = false
        service.after = { if (it.startsWith("takeOutOfClub")) out = true }
        service.before = { if (out) throw lost }
        assertEquals(Outcome.Saved, care.leave())
        assertEquals(listOf("tide"), mine)
        assertEquals(listOf("You left Quiet Pages."), told)
    }

    @Test fun `your clubs asked while you leave don't say it differently, or twice`() = opened("quiet") { care ->
        service.after = { if (it.startsWith("takeOutOfClub")) store.load(force = true) }
        assertEquals(Outcome.Saved, care.leave())
        assertEquals(listOf("You left Quiet Pages."), told)
    }

    @Test fun `who was taken out meanwhile hears only that`() = opened { care ->
        service.clubs = service.clubs.filter { it.id != "tide" }
        fails("takeOutOfClub", notYours)
        assertEquals(Outcome.Busy, care.takeOut(care.who("leo")))
        assertEquals(listOf("You're not in Tidewater anymore."), told)
        assertTrue(care.page.page.value.gone)
    }

    @Test fun `who couldn't leave is still in, and isn't said to have left later`() = opened("quiet") { care ->
        fails("takeOutOfClub", broken)
        assertEquals(failed("Couldn't leave the club. Try again."), care.leave())
        fails("takeOutOfClub", lost)
        assertEquals(failed(BookActions.OFFLINE), care.leave())
        assertEquals(listOf("tide", "quiet"), mine)
        service.before = {}
        service.clubs = service.clubs.take(1)
        store.load(force = true)
        assertEquals(listOf("You're not in Quiet Pages anymore."), told)
    }

    @Test fun `who was handed the club meanwhile can't leave it, and sees why`() = opened("quiet") { care ->
        fails("takeOutOfClub", notYours)
        assertEquals(failed("You can't leave the club. If you own it, hand it to someone else first."), care.leave())
        assertTrue("the page is asked what you are now", "club quiet" in service.asked)
    }

    @Test fun `deleting it is for everyone, once`() = opened { care ->
        val gate = CompletableDeferred<Unit>()
        service.before = { if (it.startsWith("deleteClub")) gate.await() }
        main.launch { care.delete() }
        assertEquals(setOf(ME), care.changing.value)
        assertEquals(Outcome.Busy, care.delete())
        gate.complete(Unit)
        assertEquals(1, changes("deleteClub"))
        assertEquals(listOf("You deleted Tidewater."), told)
        assertEquals(listOf("quiet"), mine)
    }

    @Test fun `only its owner deletes it`() = opened { care ->
        youAre(ClubRole.Admin)
        fails("deleteClub", notYours)
        assertEquals(failed("Only the owner can delete the club."), care.delete())
        assertEquals(ClubRole.Admin, care.club?.role)
        fails("deleteClub", broken)
        assertEquals(failed("Couldn't delete the club. Try again."), care.delete())
        assertTrue(told.isEmpty())
    }

    // Reporting

    @Test fun `reporting it`() = opened("quiet") { care ->
        assertEquals(Outcome.Saved, care.report(ReportReason.Spam, "Only ads."))
        assertTrue("reportClub quiet spam Only ads." in service.asked)
        fails("reportClub", broken)
        assertEquals(failed("Couldn't send the report. Try again."), care.report(ReportReason.Spam, ""))
    }
}
