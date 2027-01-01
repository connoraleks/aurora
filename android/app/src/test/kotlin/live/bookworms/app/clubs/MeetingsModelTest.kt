package live.bookworms.app.clubs

import java.time.Instant
import java.time.ZoneOffset
import kotlinx.coroutines.CompletableDeferred
import kotlinx.coroutines.runBlocking
import live.bookworms.app.MainNow
import live.bookworms.app.data.BackendError
import live.bookworms.app.data.ClubCareBackend
import live.bookworms.app.data.FakeBackend
import live.bookworms.app.data.ME
import live.bookworms.app.data.MeetingPlan
import live.bookworms.app.data.MeetingsBackend
import live.bookworms.app.data.copiesIn
import live.bookworms.app.friends.FriendStore
import live.bookworms.app.friends.NOON
import live.bookworms.app.library.BookActions
import live.bookworms.app.library.Notes
import live.bookworms.app.library.Old
import live.bookworms.app.library.Outcome
import live.bookworms.rules.ClubRole
import live.bookworms.rules.Coming
import live.bookworms.rules.ReportReason
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Rule
import org.junit.Test
import org.junit.rules.TemporaryFolder

/** When a club meets: who comes, and that a meeting is made, moved and called off once. */
class MeetingsModelTest {
    @get:Rule val main = MainNow()
    @get:Rule val folder = TemporaryFolder()

    private val service = FakeBackend().withMeetings()
    private val notes = Notes()
    private val copies by lazy { copiesIn(folder.root) }
    private val friends by lazy { main.kept(FriendStore(service, copies, ME, notes) { NOON }) }
    private val clubs by lazy { main.kept(ClubStore(service, copies, ME, notes) { NOON }) }
    private fun club() = main.kept(ClubModel(service, clubs, copies, ME, "tide") { ZoneOffset.UTC })
    private fun model(club: ClubModel = club()) = main.kept(MeetingsModel(service, club, clubs, friends, "tide", ME, notes) { NOON })
    private val lost = BackendError(null, "offline", "")
    private val broken = BackendError(500, "XX000", "no")
    private val slow = BackendError(504, "timeout", "")
    private val no = BackendError(403, ClubCareBackend.NOT_YOURS, "no")

    private fun opened(work: suspend (MeetingsModel) -> Unit) = runBlocking {
        clubs.load()
        val model = model().apply { load() }
        service.asked.clear()
        work(model)
    }

    private val MeetingsModel.coming get() = page.value.coming?.map { it.id }
    private val MeetingsModel.past get() = page.value.past?.map { it.id }
    private fun MeetingsModel.find(id: String) = page.value.find(id)
    private fun MeetingsModel.mine(id: String = "m-1") = find(id)!!.rsvps.filter { it.userId == ME }.map { it.coming }
    private fun asked(part: String) = service.asked.filter { it.startsWith(part) }
    private fun failed(words: String) = Outcome.Failed(words)
    private fun fails(part: String, error: BackendError) { service.before = { if (it.startsWith(part)) throw error } }
    private fun loses(part: String) { service.after = { if (it.startsWith(part)) throw slow } }
    private fun role(role: ClubRole) {
        service.clubs = service.clubs.map { if (it.id == "tide") it.copy(role = role) else it }
        service.clubPages = service.clubPages.mapValues { (_, club) -> club.copy(role = role) }
    }

    private val plan = MeetingPlan("The end", Instant.parse("2027-01-21T19:00:00Z"), Instant.parse("2027-01-21T20:30:00Z"), "America/New_York", "The Anchor", null, null, "cb-salt")

    @Test fun `it knows what's coming and what's over`() = opened { model ->
        assertEquals(listOf("m-1", "m-2") to listOf("m-old", "m-older"), model.coming to model.past)
        assertNull(model.page.value.old)
        assertEquals("Chapters 1 to 9", model.find("m-1")?.title)
        assertEquals("Emma, all of it", model.find("m-old")?.title)
        assertNull(model.find("m-9"))
        assertFalse("nobody has asked for it", model.page.value.isGone("m-9"))
    }

    @Test fun `what's coming is there without a connection, and not after it's over`() = opened {
        service.before = { throw lost }
        val later = main.kept(MeetingsModel(service, club(), clubs, friends, "tide", ME, notes) { Instant.parse("2027-01-08T12:00:00Z") })
        later.load()
        assertEquals(listOf("m-2"), later.coming)
        assertEquals(Old.Offline, later.page.value.old)
        assertNull("what's over isn't kept", later.past)
        val now = model().apply { load() }
        assertEquals(listOf("m-1", "m-2"), now.coming)
    }

    @Test fun `what can't be asked stays as it was`() = opened { model ->
        fails("pastMeetings", broken)
        model.load()
        assertEquals(listOf("m-old", "m-older"), model.past)
        assertNull("what's coming is up to date", model.page.value.old)
        assertEquals(Old.Failed, model.page.value.pastOld)
        fails("comingMeetings", broken)
        model.load()
        assertEquals(listOf("m-1", "m-2"), model.coming)
        assertEquals(Old.Failed to null, model.page.value.old to model.page.value.pastOld)
    }

    @Test fun `one opened by itself is looked for, and can be gone`() = runBlocking {
        clubs.load()
        val model = model()
        model.open("m-1")
        assertEquals("the club knew it", "Chapters 1 to 9" to emptyList<String>(), model.find("m-1")?.title to asked("meeting "))
        model.open("m-older")
        assertEquals("First meeting", model.find("m-older")?.title)
        model.open("m-9")
        assertTrue(model.page.value.isGone("m-9"))
        fails("meeting ", lost)
        model.open("m-8")
        assertFalse("nobody can say", model.page.value.isGone("m-8"))
        assertEquals(Old.Offline, model.page.value.troubleWith("m-8"))
        service.meetings = service.meetings.filter { it.id != "m-1" }
        service.before = {}
        model.open("m-1")
        assertTrue("called off while it was open", model.page.value.isGone("m-1"))
        assertNull(model.find("m-1"))
    }

    @Test fun `one that began long ago, which only this phone still has, can't be told without a connection`() = opened {
        service.before = { throw lost }
        val later = main.kept(MeetingsModel(service, club(), clubs, friends, "tide", ME, notes) { Instant.parse("2027-01-08T12:00:00Z") })
        later.open("m-1")
        assertNull(later.find("m-1"))
        assertEquals(Old.Offline, later.page.value.troubleWith("m-1"))
    }

    @Test fun `once the club has it, it's not out of date for having been missed`() = runBlocking {
        clubs.load()
        val model = model()
        service.before = { if (it.startsWith("meeting ") || it.startsWith("comingMeetings")) throw broken }
        model.open("m-1")
        assertEquals(Old.Failed, model.page.value.troubleWith("m-1"))
        service.before = {}
        model.open("m-1")
        assertEquals("Chapters 1 to 9", model.find("m-1")?.title)
        assertEquals(emptyMap<String, Old>(), model.page.value.missed)
    }

    @Test fun `who you blocked still counts, without a name, before anybody is asked`() = opened { model ->
        friends.load()
        assertEquals(listOf("ana", "leo"), model.find("m-1")!!.rsvps.map { it.person?.id })
        service.before = { if (it.startsWith("club ") || it.startsWith("comingMeetings")) throw lost }
        assertEquals(Outcome.Saved, friends.block(service.somebody("leo")))
        for (id in listOf("m-1", "m-old")) assertEquals(id, listOf("ana" to "ana", "leo" to null), model.find(id)!!.rsvps.map { it.userId to it.person?.id })
    }

    @Test fun `out of the club all of it goes`() = opened { model ->
        model.open("m-old")
        service.clubs = service.clubs.filter { it.id != "tide" }
        clubs.load(force = true)
        assertNull(model.coming)
        assertNull(model.past)
        assertNull(model.find("m-old"))
        assertNull(model.find("m-1"))
    }

    @Test fun `an answer from before you were out doesn't bring it back`() = opened { model ->
        val hold = CompletableDeferred<Unit>()
        val past = service.meetings
        service.before = { if (it.startsWith("pastMeetings") || it.startsWith("meeting ")) hold.await() }
        main.launch { model.load() }
        main.launch { model.open("m-old") }
        service.clubs = service.clubs.filter { it.id != "tide" }
        clubs.load(force = true)
        service.clubs = service.clubs + FakeBackend().withClubs().clubs.first { it.id == "tide" }
        hold.complete(Unit)
        assertEquals(4, past.size)
        assertNull(model.past)
        assertNull(model.find("m-old"))
    }

    // Whether you come

    @Test fun `your answer is there at once, and counts you once`() = opened { model ->
        val hold = CompletableDeferred<Unit>()
        service.before = { if (it.startsWith("answerMeeting")) hold.await() }
        model.answer("m-1", Coming.Going)
        assertEquals(listOf(Coming.Going), model.mine())
        assertEquals("you have your name among them", "Sam Rivers", model.find("m-1")!!.rsvps.first { it.userId == ME }.person?.displayName)
        assertEquals(3, model.find("m-1")!!.rsvps.size)
        hold.complete(Unit)
        model.load()
        assertEquals("it's the database's by now", listOf(Coming.Going), model.mine())
        model.answer("m-1", Coming.Maybe)
        assertEquals(listOf(Coming.Maybe) to 3, model.mine() to model.find("m-1")!!.rsvps.size)
        model.answer("m-1", null)
        assertEquals(emptyList<Coming>(), model.mine())
        assertEquals(listOf("answerMeeting m-1 Going", "answerMeeting m-1 Maybe", "answerMeeting m-1 null"), asked("answerMeeting"))
    }

    @Test fun `of several taps the last is what's saved`() = opened { model ->
        val hold = CompletableDeferred<Unit>()
        service.before = { if (it.startsWith("answerMeeting")) hold.await() }
        for (coming in listOf(Coming.Going, Coming.No, null, Coming.Maybe)) model.answer("m-1", coming)
        assertEquals(listOf(Coming.Maybe), model.mine())
        hold.complete(Unit)
        assertEquals(listOf("answerMeeting m-1 Going", "answerMeeting m-1 Maybe"), asked("answerMeeting"))
        assertEquals(Coming.Maybe, service.meetings.first { it.id == "m-1" }.rsvps.single { it.userId == ME }.coming)
    }

    @Test fun `after a no it's as it was, with a word`() = opened { model ->
        model.answer("m-1", Coming.Going)
        fails("answerMeeting", broken)
        model.answer("m-1", Coming.No)
        assertEquals(listOf(Coming.Going), model.mine())
        assertEquals("Couldn't save your answer. Try again.", notes.now.value?.text)
        fails("answerMeeting", lost)
        model.answer("m-1", null)
        assertEquals(listOf(Coming.Going), model.mine())
        assertEquals(BookActions.OFFLINE, notes.now.value?.text)
    }

    @Test fun `an answer to one that was called off says so`() = opened { model ->
        service.meetings = service.meetings.filter { it.id != "m-1" }
        model.answer("m-1", Coming.Going)
        assertTrue(model.page.value.isGone("m-1"))
        assertEquals("That meeting was called off.", notes.now.value?.text)
    }

    @Test fun `it counts on one that's over too`() = opened { model ->
        model.answer("m-old", Coming.Going)
        assertEquals(listOf(Coming.Going), model.mine("m-old"))
    }

    // Planning

    @Test fun `a new one is there, also on the clubs' cards`() = opened { model ->
        service.meetings = emptyList()
        assertEquals(Outcome.Saved, model.save(null, plan))
        assertEquals("The end", model.page.value.coming!!.single().title)
        assertEquals("2027-01-21T19:00:00+00:00", clubs.lists.value!!.cards.getValue("tide").meeting?.at)
    }

    @Test fun `a lost answer doesn't make two`() = opened { model ->
        loses("scheduleMeeting")
        assertEquals("it's there", Outcome.Saved, model.save(null, plan))
        service.before = { if (it.startsWith("comingMeetings")) throw lost }
        assertEquals("nobody can say", failed("Couldn't save the meeting. Try again."), model.save(null, plan.copy(title = "Supper")))
        service.before = {}
        service.after = {}
        assertEquals("tried again it's found", Outcome.Saved, model.save(null, plan.copy(title = "Supper")))
        assertEquals(2, asked("scheduleMeeting").size)
        assertEquals(1, service.meetings.count { it.title == "Supper" })
        assertEquals("the same may be planned again", Outcome.Saved, model.save(null, plan.copy(title = "Supper")))
        assertEquals(2, service.meetings.count { it.title == "Supper" })
    }

    @Test fun `tried again with something changed, the one that got there is changed`() = opened { model ->
        service.after = { if (it.startsWith("scheduleMeeting")) { service.before = { throw lost }; throw slow } }
        assertEquals(failed("Couldn't save the meeting. Try again."), model.save(null, plan, "a form"))
        assertEquals("still nobody can say", failed(BookActions.OFFLINE), model.save(null, plan.copy(title = "Supper"), "a form"))
        service.before = {}
        service.after = {}
        assertEquals(Outcome.Saved, model.save(null, plan.copy(title = "Supper"), "a form"))
        assertEquals(listOf("Supper"), service.meetings.map { it.title }.filter { it == "The end" || it == "Supper" })
        assertEquals(1, asked("scheduleMeeting").size)
        assertEquals("a second one is a second one", Outcome.Saved, model.save(null, plan.copy(title = "Supper"), "another form"))
        assertEquals(2, service.meetings.count { it.title == "Supper" })
    }

    @Test fun `another form has nothing to do with what this one was unsure of`() = opened { model ->
        service.after = { if (it.startsWith("scheduleMeeting")) { service.before = { throw lost }; throw slow } }
        model.save(null, plan, "a form")
        service.before = {}
        service.after = {}
        assertEquals(Outcome.Saved, model.save(null, plan.copy(title = "Supper"), "another form"))
        assertEquals(setOf("The end", "Supper"), service.meetings.map { it.title }.filter { it == "The end" || it == "Supper" }.toSet())
    }

    @Test fun `written anew just the same it's still the one that got there`() = opened { model ->
        service.after = { if (it.startsWith("scheduleMeeting")) { service.before = { throw lost }; throw slow } }
        model.save(null, plan, "a form")
        service.before = {}
        service.after = {}
        assertEquals(Outcome.Saved, model.save(null, plan, "another form"))
        assertEquals(1, service.meetings.count { it.title == "The end" })
    }

    @Test fun `one just like it from before isn't taken for it`() = opened { model ->
        assertEquals(Outcome.Saved, model.save(null, plan))
        fails("scheduleMeeting", slow)
        assertEquals(failed("Couldn't save the meeting. Try again."), model.save(null, plan))
    }

    @Test fun `one that has begun long ago is looked for among those that are over`() = opened { model ->
        loses("scheduleMeeting")
        assertEquals(Outcome.Saved, model.save(null, plan.copy(at = Instant.parse("2026-12-20T19:00:00Z"), ends = Instant.parse("2026-12-20T20:00:00Z"))))
        assertEquals(1, asked("scheduleMeeting").size)
        assertEquals(listOf("The end", "Emma, all of it", "First meeting"), model.page.value.past!!.map { it.title })
    }

    @Test fun `a zone the database doesn't know is no reason to fail`() = opened { model ->
        service.before = { if ("Mars" in it) throw BackendError(400, MeetingsBackend.NO_SUCH_ZONE, "unknown time zone") }
        assertEquals(Outcome.Saved, model.save(null, plan.copy(zone = "Mars/Olympus")))
        assertEquals("UTC", service.meetings.last().zone)
        assertEquals(Outcome.Saved, model.save("m-1", plan.copy(zone = "Mars/Olympus")))
        assertEquals("The end" to "UTC", model.find("m-1")!!.run { title to zone })
    }

    @Test fun `who doesn't run the club anymore is told`() = opened { model ->
        role(ClubRole.Member)
        assertEquals(failed("Only club admins can schedule meetings."), model.save(null, plan))
        assertEquals(failed("Only club admins can change meetings."), model.save("m-1", plan))
        assertEquals(failed("Only club admins can delete meetings."), model.callOff("m-1"))
    }

    @Test fun `a change is there, also when nothing can be asked after it`() = opened { model ->
        model.open("m-old")
        service.after = { if (it.startsWith("changeMeeting")) service.before = { throw lost } }
        assertEquals(Outcome.Saved, model.save("m-1", plan))
        assertEquals("The end" to "2027-01-21T19:00:00Z", model.find("m-1")!!.run { title to at })
        assertEquals("Ana still comes", 2, model.find("m-1")!!.rsvps.size)
        service.before = {}
        assertEquals(Outcome.Saved, model.save("m-old", plan.copy(title = "Emma", at = Instant.parse("2026-12-10T18:00:00Z"), ends = Instant.parse("2026-12-10T19:00:00Z"))))
        assertEquals("Emma", model.find("m-old")?.title)
        assertEquals("Emma", model.page.value.past?.first()?.title)
    }

    @Test fun `your answer stays when you change the meeting after it`() = opened { model ->
        model.answer("m-1", Coming.Going)
        service.after = { if (it.startsWith("changeMeeting")) service.before = { throw lost } }
        assertEquals(Outcome.Saved, model.save("m-1", plan))
        assertEquals(listOf(Coming.Going), model.mine())
    }

    @Test fun `a change whose answer is lost is looked at first`() = opened { model ->
        loses("changeMeeting")
        assertEquals(Outcome.Saved, model.save("m-1", plan))
        service.after = {}
        fails("changeMeeting", slow)
        assertEquals(failed("Couldn't save the meeting. Try again."), model.save("m-1", plan.copy(title = "Supper")))
        fails("changeMeeting", lost)
        assertEquals(failed(BookActions.OFFLINE), model.save("m-1", plan.copy(title = "Supper")))
    }

    @Test fun `one another admin called off can't be changed, and is off already`() = opened { model ->
        service.meetings = service.meetings.filter { it.id != "m-1" }
        assertEquals(failed("That meeting was called off."), model.save("m-1", plan))
        assertEquals(Outcome.Saved, model.callOff("m-1"))
        assertEquals(listOf("m-2"), model.coming)
    }

    @Test fun `called off it's gone, also when nothing can be asked after it`() = opened { model ->
        service.after = { if (it.startsWith("callOffMeeting")) service.before = { throw lost } }
        assertEquals(Outcome.Saved, model.callOff("m-1"))
        assertEquals(listOf("m-2"), model.coming)
        assertTrue(model.page.value.isGone("m-1"))
        service.before = {}
        service.after = {}
        assertEquals(Outcome.Saved, model.callOff("m-old"))
        assertEquals(listOf("m-older"), model.past)
        assertEquals("2027-02-04T19:00:00+00:00", clubs.lists.value!!.cards.getValue("tide").meeting?.at)
        fails("callOffMeeting", broken)
        assertEquals(failed("Couldn't delete the meeting. Try again."), model.callOff("m-2"))
        assertEquals(listOf("m-2"), model.coming)
    }

    @Test fun `a second tap does nothing`() = opened { model ->
        val hold = CompletableDeferred<Unit>()
        service.before = { if (it.startsWith("scheduleMeeting")) hold.await() }
        main.launch { model.save(null, plan) }
        assertEquals(Outcome.Busy, model.save(null, plan))
        assertEquals(Outcome.Busy, model.callOff("m-1"))
        hold.complete(Unit)
        assertEquals(1, asked("scheduleMeeting").size)
    }

    @Test fun `one can be reported`() = opened { model ->
        assertEquals(Outcome.Saved, model.report("m-1", ReportReason.Spam, " "))
        assertEquals(listOf("reportMeeting m-1 spam null"), asked("reportMeeting"))
        fails("reportMeeting", broken)
        assertEquals(failed("Couldn't send the report. Try again."), model.report("m-1", ReportReason.Spam, ""))
    }

    @Test fun `what somebody else changed is there after the next look`() = opened { model ->
        model.answer("m-1", Coming.Going)
        service.answerMeeting("m-1", Coming.No)
        model.load()
        assertEquals("from your other phone", listOf(Coming.No), model.mine())
    }
}
