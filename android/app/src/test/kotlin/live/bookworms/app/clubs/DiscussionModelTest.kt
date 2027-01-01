package live.bookworms.app.clubs

import kotlinx.coroutines.CompletableDeferred
import kotlinx.coroutines.runBlocking
import live.bookworms.app.MainNow
import live.bookworms.app.data.BackendError
import live.bookworms.app.data.ClubCareBackend
import live.bookworms.app.data.FakeBackend
import live.bookworms.app.data.ME
import live.bookworms.app.data.copiesIn
import live.bookworms.app.friends.FriendStore
import live.bookworms.app.friends.NOON
import live.bookworms.app.library.BookActions
import live.bookworms.app.library.Notes
import live.bookworms.app.library.Old
import live.bookworms.app.library.Outcome
import live.bookworms.app.library.ShelfModel
import live.bookworms.app.usage.Counted
import live.bookworms.rules.ClubRole
import live.bookworms.rules.FinishTime
import live.bookworms.rules.Passage
import live.bookworms.rules.ReportReason
import live.bookworms.rules.Spot
import live.bookworms.rules.SpotKind
import live.bookworms.rules.Tally
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Rule
import org.junit.Test
import org.junit.rules.TemporaryFolder

/** What a club says about its book: never more than you've read, and what you say goes up once. */
class DiscussionModelTest {
    @get:Rule val main = MainNow()
    @get:Rule val folder = TemporaryFolder()

    private val service = FakeBackend().withTalk()
    private val notes = Notes()
    private val counts = Counted()
    private val copies by lazy { copiesIn(folder.root) }
    private val shelf by lazy { main.kept(ShelfModel(service, copies, ME, clock = { 0 })) }
    private val friends by lazy { main.kept(FriendStore(service, copies, ME, notes) { NOON }) }
    private val clubs by lazy { main.kept(ClubStore(service, copies, ME, notes) { NOON }) }
    private val club by lazy { main.kept(ClubModel(service, clubs, copies, ME, "tide")) }
    private val lost = BackendError(null, "offline", "")
    private val broken = BackendError(500, "XX000", "no")
    private val slow = BackendError(504, "timeout", "")
    private val no = BackendError(403, ClubCareBackend.NOT_YOURS, "no")

    private fun opened(work: suspend (DiscussionModel) -> Unit) = runBlocking {
        shelf.load()
        friends.load()
        clubs.load()
        club.load()
        val model = main.kept(DiscussionModel(service, club, clubs, shelf, friends, "tide", "cb-salt", ME, notes, counts))
        model.load()
        service.asked.clear()
        work(model)
    }

    private val DiscussionModel.ids get() = page.value.talk!!.comments.map { it.id }
    private val DiscussionModel.fire get() = page.value.talk!!.passages.single().reactions.find { it.kind == "fire" }
    private fun DiscussionModel.given(id: String) = page.value.talk!!.comments.first { it.id == id }.reactions.map { "${it.kind} ${it.userId.take(3)}" }.sorted()
    private fun DiscussionModel.comment(id: String) = page.value.talk!!.comments.first { it.id == id }
    private fun asked(part: String) = service.asked.filter { it.startsWith(part) }
    private fun failed(words: String) = Outcome.Failed(words)

    private fun fails(part: String, error: BackendError) {
        service.before = { if (it.startsWith(part)) throw error }
    }

    private fun loses(part: String) {
        service.after = { if (it.startsWith(part)) throw slow }
    }

    private val here = Spot(SpotKind.Pages, 40.63, 41.0, "The Harbor")
    private val start = Spot(SpotKind.Book, 0.0, 0.0, null)

    @Test fun `opens with what you've read far enough for`() = opened { model ->
        assertEquals(listOf("start", "yes", "map", "salt"), model.ids)
        val page = model.page.value
        assertEquals(2 to 68.0, page.talk!!.locked to page.talk.nextLocked)
        assertEquals("2026-12-31T00:00:00+00:00", page.news.since)
        assertNull(page.old)
        assertEquals("its card has nothing new anymore", 0, clubs.lists.value!!.cards.getValue("tide").newComments)
        assertEquals("nor does the club's page", mapOf("cb-Emma" to 2), club.page.value.fresh)
    }

    @Test fun `going back hides what's past you again, before anybody is asked and without a connection`() = opened { model ->
        service.before = { throw lost }
        val row = shelf.byBook(ROAD.id)!!
        shelf.changed(row.id) { it.copy(percent = 20.0) }
        assertEquals("yours stays", listOf("start", "yes", "map"), model.ids)
        assertEquals("the passage went with its comment", emptyList<Passage>(), model.page.value.talk!!.passages)
        assertEquals("they wait again", 3 to 31.25, model.page.value.talk!!.locked to model.page.value.talk!!.nextLocked)
        shelf.gone(row.id)
        assertEquals("without a copy only the start is open", listOf("start", "yes", "map"), model.ids)
        assertEquals(Old.Offline, model.page.value.old)
    }

    @Test fun `the spoiler shield opens all of it, and hides it again at once`() = opened { model ->
        val row = shelf.byBook(ROAD.id)!!
        service.books = service.books.map { if (it.id == row.id) it.copy(spoilerShield = false) else it }
        shelf.changed(row.id) { it.copy(spoilerShield = false) }
        assertEquals(listOf("start", "yes", "map", "salt", "ahead", "end"), model.ids)
        service.before = { throw lost }
        shelf.changed(row.id) { it.copy(spoilerShield = true) }
        assertEquals(listOf("start", "yes", "map", "salt"), model.ids)
    }

    @Test fun `reading on opens more, once the database has it`() = opened { model ->
        val row = shelf.byBook(ROAD.id)!!
        service.books = service.books.map { if (it.id == row.id) it.copy(percent = 70.0) else it }
        shelf.changed(row.id) { it.copy(percent = 70.0) }
        assertEquals(listOf("start", "yes", "map", "salt", "ahead"), model.ids)
        assertEquals(1, asked("discussion").size)
    }

    @Test fun `who you block is off the page at once`() = opened { model ->
        service.before = { if (it.startsWith("discussion")) throw lost }
        friends.block(service.somebody("leo"))
        assertEquals(listOf("start", "map"), model.ids)
        assertEquals("their reactions too", listOf("love 111"), model.given("start"))
    }

    @Test fun `a library that's behind is asked again`() = opened { model ->
        service.books = service.books.map { if (it.bookId == ROAD.id) it.copy(percent = 70.0) else it }
        model.load()
        assertEquals(1, asked("library").size)
        assertEquals(listOf("start", "yes", "map", "salt", "ahead"), model.ids)
    }

    @Test fun `what it can't ask leaves what was there, and says so`() = opened { model ->
        fails("discussion", lost)
        model.load()
        assertEquals(Old.Offline, model.page.value.old)
        assertEquals(4, model.ids.size)
        fails("discussion", broken)
        model.load()
        assertEquals(Old.Failed, model.page.value.old)
        service.before = {}
        model.load()
        assertNull(model.page.value.old)
    }

    @Test fun `you weren't there until you saw it`() = opened { model ->
        service.fresh = mapOf("cb-salt" to 3)
        fails("discussion", lost)
        model.load()
        assertEquals("what's new is still to be read", emptyList<String>(), asked("visit"))
        service.before = {}
        model.load()
        assertEquals(1, asked("visit").size)
        service.asked.clear()
        service.talks = emptyMap()
        model.load()
        assertEquals(emptyList<String>(), asked("visit"))
    }

    @Test fun `who finished when, what's new and the chapters may be missing`() = runBlocking {
        service.clubTimes = mapOf("cb-salt" to listOf(FinishTime("ana", "ana", "Ana", days = 7, place = 1)))
        service.before = { if (it.startsWith("clubFinishTimes") || it.startsWith("visit") || it.startsWith("chapters")) throw broken }
        opened { model ->
            assertEquals(4, model.ids.size)
            assertNull("the discussion itself is up to date", model.page.value.old)
            service.before = {}
            model.load()
            assertEquals(1, model.page.value.times.size)
        }
    }

    @Test fun `out of the club it's gone, at once and for good`() = opened { model ->
        service.clubs = service.clubs.filter { it.id != "tide" }
        model.load()
        assertTrue(model.page.value.gone)
        assertNull(model.page.value.talk)
        assertEquals("your clubs know it, and close its pages", listOf("quiet"), clubs.lists.value!!.clubs.map { it.id })
    }

    @Test fun `an answer from before you were out doesn't bring it back`() = opened { model ->
        val answer = CompletableDeferred<Unit>()
        service.after = { if (it.startsWith("discussion")) answer.await() }
        main.launch { model.load() }
        service.clubs = service.clubs.filter { it.id != "tide" }
        clubs.load(force = true)
        assertNull(model.page.value.talk)
        answer.complete(Unit)
        assertNull(model.page.value.talk)
        assertTrue(model.page.value.gone)
    }

    @Test fun `a book the club took off is gone, and the club isn't`() = opened { model ->
        service.talks = emptyMap()
        model.load()
        assertTrue(model.page.value.gone)
        assertEquals(2, clubs.lists.value!!.clubs.size)
    }

    // What you say

    @Test fun `a comment goes up about where you are, and is there`() = opened { model ->
        assertEquals(Outcome.Saved, model.post(Writing.About(here), "  The harbor! "))
        assertEquals(listOf("markPassage cb-salt pages 40.63 41.0 The Harbor: The harbor!"), asked("markPassage"))
        assertTrue(model.page.value.talk!!.comments.any { it.body == "The harbor!" })
        assertEquals(Outcome.Saved, model.post(Writing.About(start), "From the top."))
        assertEquals("about the whole book it's no passage", listOf("comment cb-salt 0.0 null to null under null: From the top."), asked("comment"))
        assertEquals(listOf("Discussion.posted · comment", "Discussion.posted · comment"), counts.signals)
    }

    @Test fun `a reply opens where you say, and one on a passage where that does`() = opened { model ->
        assertEquals(Outcome.Saved, model.post(Writing.To(model.comment("start"), 25.0, "The Harbor"), "Same."))
        val passage = model.page.value.talk!!.passages.single()
        assertEquals(Outcome.Saved, model.post(Writing.Under(passage, model.comment("salt")), "Clever."))
        assertEquals(Outcome.Saved, model.post(Writing.Under(passage, null), "Salt again."))
        assertEquals(
            listOf("comment cb-salt 25.0 The Harbor to start under null: Same.", "comment cb-salt 31.25 The Harbor to salt under p-salt: Clever.", "comment cb-salt 31.25 The Harbor to null under p-salt: Salt again."),
            asked("comment"),
        )
        assertEquals(listOf("reply", "reply", "comment"), counts.signals.map { it.substringAfter("· ") })
    }

    @Test fun `a lost answer doesn't put it up twice`() = opened { model ->
        loses("markPassage")
        assertEquals("it's there", Outcome.Saved, model.post(Writing.About(here), "The harbor!"))
        service.before = { if (it.startsWith("yourComments")) throw lost }
        loses("comment")
        assertEquals("nobody can say", failed("Couldn't post that. Try again."), model.post(Writing.About(start), "From the top."))
        service.before = {}
        service.after = {}
        assertEquals("tried again, and about another place by now, it's found", Outcome.Saved, model.post(Writing.About(here), "From the top."))
        assertEquals(1, service.talks.getValue("cb-salt").comments.count { it.body == "From the top." })
        assertEquals("it's open from where it went up then, and that's said", "That had gone up already, where you first put it.", notes.now.value?.text)
    }

    @Test fun `found where it was to go, nothing more is said`() = opened { model ->
        service.before = { if (it.startsWith("yourComments")) throw lost }
        loses("comment")
        model.post(Writing.About(start), "From the top.")
        service.before = {}
        service.after = {}
        assertEquals(Outcome.Saved, model.post(Writing.About(start), "From the top."))
        assertNull(notes.now.value)
    }

    @Test fun `the same words may be said again`() = opened { model ->
        assertEquals(Outcome.Saved, model.post(Writing.About(start), "Wow."))
        loses("comment")
        assertEquals(Outcome.Saved, model.post(Writing.About(start), "Wow."))
        fails("comment", lost)
        assertEquals("the ones from before aren't this one", failed(BookActions.OFFLINE), model.post(Writing.About(start), "Wow."))
        assertEquals(2, service.talks.getValue("cb-salt").comments.count { it.body == "Wow." })
    }

    @Test fun `a second tap posts nothing, and nothing isn't posted`() = opened { model ->
        val answer = CompletableDeferred<Unit>()
        service.before = { if (it.startsWith("comment")) answer.await() }
        var first: Outcome? = null
        main.launch { first = model.post(Writing.About(start), "Wow.") }
        assertEquals(Outcome.Busy, model.post(Writing.About(start), "Wow."))
        answer.complete(Unit)
        assertEquals(Outcome.Saved, first)
        assertEquals(Outcome.Busy, model.post(Writing.About(start), "  "))
        assertEquals(1, asked("comment").size)
    }

    @Test fun `a no says why, and closes what isn't yours anymore`() = opened { model ->
        fails("comment", broken)
        assertEquals(failed("Couldn't post that. Try again."), model.post(Writing.About(start), "Wow."))
        fails("comment", lost)
        assertEquals(failed(BookActions.OFFLINE), model.post(Writing.About(start), "Wow."))
        service.before = {}
        service.clubs = service.clubs.filter { it.id != "tide" }
        assertEquals(failed("Couldn't post that. Are you still in this club?"), model.post(Writing.About(start), "Wow."))
        assertFalse("what you wrote is still on the screen", model.page.value.gone)
        model.load()
        assertTrue(model.page.value.gone)
        assertTrue(counts.signals.isEmpty())
    }

    @Test fun `yours can be changed and taken back`() = opened { model ->
        assertEquals(Outcome.Saved, model.edit("map", " The map is right. "))
        assertEquals("The map is right.", model.comment("map").body)
        loses("editComment")
        assertEquals("a lost answer is looked for", Outcome.Saved, model.edit("map", "The map is wrong."))
        fails("editComment", broken)
        assertEquals(failed("Couldn't save that edit. Try again."), model.edit("map", "x"))
        fails("editComment", lost)
        assertEquals(failed(BookActions.OFFLINE), model.edit("map", "x"))
        loses("deleteComment")
        service.before = {}
        assertEquals(Outcome.Saved, model.delete("map"))
        assertTrue(model.comment("map").deleted)
        assertEquals("deleted on another phone", failed("That comment was deleted."), model.edit("map", "x"))
        assertEquals("and deleting it again is fine", Outcome.Saved, model.delete("map"))
    }

    @Test fun `an admin hides a comment and shows it again`() = opened { model ->
        assertEquals(Outcome.Saved, model.hide("start", on = true))
        assertTrue(model.comment("start").hiddenAt != null)
        assertEquals(Outcome.Saved, model.hide("start", on = false))
        assertNull(model.comment("start").hiddenAt)
        fails("hideComment", broken)
        assertEquals(failed("Couldn't hide that comment. Try again."), model.hide("start", on = true))
        fails("showComment", broken)
        service.talks = service.talks.mapValues { (_, talk) -> talk.copy(comments = talk.comments.map { if (it.id == "start") it.copy(hiddenAt = "2026-12-31T12:00:00+00:00") else it }) }
        assertEquals(failed("Couldn't show that comment. Try again."), model.hide("start", on = false))
    }

    @Test fun `who doesn't run the club anymore is told`() = opened { model ->
        service.clubs = service.clubs.map { if (it.id == "tide") it.copy(role = ClubRole.Member) else it }
        service.clubPages = service.clubPages.mapValues { (_, club) -> club.copy(role = ClubRole.Member) }
        assertEquals(failed("Only club admins can hide comments."), model.hide("start", on = true))
        assertEquals("the page knows it", ClubRole.Member, club.page.value.club!!.role)
        assertEquals(failed("Only club admins can choose the club's cover."), model.setCover(null))
    }

    @Test fun `the club's cover is another one everywhere`() = opened { model ->
        loses("setClubCover")
        assertEquals("the same again does no harm", failed("Couldn't change the cover. Try again."), model.setCover("https://covers.openlibrary.org/b/id/1-L.jpg"))
        assertEquals(2, asked("setClubCover").size)
        service.after = {}
        assertEquals(Outcome.Saved, model.setCover("https://covers.openlibrary.org/b/id/1-L.jpg"))
        val covers = listOf(model.page.value.talk!!.book.coverUrl, club.page.value.club!!.current!!.book.coverUrl, clubs.lists.value!!.cards.getValue("tide").book!!.coverUrl)
        assertEquals(listOf("https://covers.openlibrary.org/b/id/1-L.jpg"), covers.distinct())
    }

    @Test fun `a comment can be reported`() = opened { model ->
        assertEquals(Outcome.Saved, model.report("start", ReportReason.Spoilers, " The end. "))
        assertEquals(listOf("reportComment start spoilers The end."), asked("reportComment"))
        fails("reportComment", broken)
        assertEquals(failed("Couldn't send the report. Try again."), model.report("start", ReportReason.Spoilers, ""))
    }

    // Reactions

    @Test fun `a reaction is there at once, and only yours changes`() = opened { model ->
        val answer = CompletableDeferred<Unit>()
        service.before = { if (it.startsWith("react")) answer.await() }
        model.react(model.comment("start"), "love", on = false)
        model.react(model.comment("start"), "same", on = true)
        model.react(model.page.value.talk!!.passages.single(), "fire", on = true)
        assertEquals(listOf("love leo", "same 111", "wow leo"), model.given("start"))
        assertEquals(Tally("fire", 3, mine = true), model.fire)
        answer.complete(Unit)
        model.load()
        assertEquals("once saved it isn't counted twice", Tally("fire", 3, mine = true), model.fire)
        assertEquals(listOf("love leo", "same 111", "wow leo"), model.given("start"))
        assertEquals("an emoji on a passage counts as said", listOf("Discussion.posted · reaction"), counts.signals)
    }

    @Test fun `of several taps the last is saved`() = opened { model ->
        val answer = CompletableDeferred<Unit>()
        service.before = { if (it.startsWith("react")) answer.await() }
        for (on in listOf(true, false, true, false)) model.react(model.page.value.talk!!.passages.single(), "fire", on)
        assertEquals(Tally("fire", 2, mine = false), model.fire)
        answer.complete(Unit)
        assertEquals(listOf("reactToPassage p-salt fire true", "reactToPassage p-salt fire false"), asked("react"))
        assertEquals(Tally("fire", 2, mine = false), model.fire)
    }

    @Test fun `after a no it's as it was, with a word`() = opened { model ->
        fails("react", no)
        model.react(model.comment("yes"), "love", on = true)
        assertEquals(emptyList<String>(), model.given("yes"))
        assertEquals("Couldn't save that reaction. Try again.", notes.now.value?.text)
        assertEquals("the page is asked again: it may be gone", 1, asked("discussion").size)
        fails("react", lost)
        model.react(model.page.value.talk!!.passages.single(), "fire", on = true)
        assertEquals(Tally("fire", 2, mine = false), model.fire)
        assertEquals(BookActions.OFFLINE, notes.now.value?.text)
        assertFalse(model.page.value.gone)
    }
}
