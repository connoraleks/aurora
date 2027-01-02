package live.bookworms.app.shelves

import java.io.File
import kotlinx.coroutines.CompletableDeferred
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.async
import kotlinx.coroutines.delay
import kotlinx.coroutines.flow.merge
import kotlinx.coroutines.launch
import kotlinx.coroutines.runBlocking
import kotlinx.coroutines.withTimeout
import kotlinx.coroutines.yield
import live.bookworms.app.MainNow
import live.bookworms.app.data.BackendError
import live.bookworms.app.data.FakeBackend
import live.bookworms.app.data.ME
import live.bookworms.app.data.copiesIn
import live.bookworms.app.friends.ActivityStore
import live.bookworms.app.friends.FeedEntry
import live.bookworms.app.friends.FriendStore
import live.bookworms.app.friends.NOON
import live.bookworms.app.friends.ROADS
import live.bookworms.app.library.BookActions
import live.bookworms.app.library.MyShelves
import live.bookworms.app.library.Notes
import live.bookworms.app.library.Old
import live.bookworms.app.library.Outcome
import live.bookworms.app.library.ShelfModel
import live.bookworms.app.library.row
import live.bookworms.rules.ReportReason
import live.bookworms.rules.SharedShelf
import live.bookworms.rules.ShelfAudience
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Rule
import org.junit.Test
import org.junit.rules.TemporaryFolder

/** One shelf's page, and all you can do there: on a friend's, and on your own. */
class ShelfPageModelTest {
    @get:Rule val main = MainNow()
    @get:Rule val folder = TemporaryFolder()

    private val service = FakeBackend().withShares()
    private val lost = BackendError(null, "offline", "")
    private val broken = BackendError(500, "", "")
    private val copies by lazy { copiesIn(File(folder.root, "copies")) }
    private val notes = Notes()
    private val friends by lazy { main.kept(FriendStore(service, copies, ME, notes) { NOON }) }
    private val activity by lazy { main.kept(ActivityStore(service, friends, copies, ME, notes) { NOON }) }
    private val shelf by lazy { main.kept(ShelfModel(service, copies, ME, clock = { 0 })) }
    private val mine by lazy { main.kept(MyShelves(service, shelf.books, { shelf.refresh() }, copies, ME, notes)) }

    private fun model(id: String) = main.kept(ShelfPageModel(service, activity, friends, mine, shelf.books, merge(shelf.savedChanges, mine.savedChanges), { shelf.refresh() }, notes, id))
    private fun opened(id: String = "cozy", work: suspend CoroutineScope.(ShelfPageModel) -> Unit) = runBlocking {
        friends.load(force = true)
        shelf.refresh()
        mine.load()
        until { mine.all.value != null }
        val model = model(id).also { it.load() }
        service.asked.clear()
        work(model)
    }

    /** With the page on the screen. */
    private fun watched(id: String = "cozy", work: suspend CoroutineScope.(ShelfPageModel) -> Unit) = opened(id) { model ->
        val watching = launch { model.watch() }
        while (asked("sharedShelf").isEmpty()) yield()
        // It asks a moment before it hears of changes.
        repeat(20) { yield() }
        service.asked.clear()
        work(model)
        watching.cancel()
    }

    private suspend fun until(what: () -> Boolean) = withTimeout(2_000) { while (!what()) delay(5) }
    private fun asked(part: String) = service.asked.filter { it.startsWith(part) }
    private fun fails(part: String, error: BackendError = lost) {
        service.before = { if (it.startsWith(part)) throw error }
    }
    private fun loses(part: String) {
        service.after = { if (it.startsWith(part)) throw lost }
    }
    private val ShelfPageModel.now get() = page.value
    private val ShelfPageModel.shelf get() = now.shelf!!
    private val ShelfPageModel.titles get() = shelf.books.map { it.book.title }
    private fun there(id: String) = service.shelfPages.single { it.id == id }
    private fun theirs(change: (SharedShelf) -> SharedShelf) { service.shelfPages = service.shelfPages.map { if (it.id == "cozy") change(it) else it } }

    // What's on the page

    @Test fun `a friend's shelf, with how you stand with it`() = opened { model ->
        assertEquals(listOf("The Goblin Almanac", "Kettle and Crow", "The Inn at Low Water"), model.titles)
        assertEquals(listOf(1, 1), model.shelf.run { listOf(myRead, missing) })
        assertEquals(listOf("finished", "reading", null), model.shelf.books.map { it.mine?.status })
        assertFalse(model.now.gone)
        assertNull(model.now.old)
    }

    @Test fun `one that's gone says so, and one that can't be asked stays`() = opened { model ->
        fails("sharedShelf")
        model.load()
        assertEquals(Old.Offline, model.now.old)
        assertEquals(3, model.titles.size)
        fails("sharedShelf", broken)
        model.load()
        assertEquals(Old.Failed, model.now.old)
        service.before = {}
        model.load()
        assertNull(model.now.old)
        theirs { it.copy(audience = ShelfAudience.Private) }
        model.load()
        assertTrue(model.now.gone)
        assertNull(model.now.shelf)
    }

    @Test fun `what was never asked isn't gone`() = opened("cozy") {
        fails("sharedShelf")
        val other = model("other").also { it.load() }
        assertEquals(ShelfPageModel.Page(old = Old.Offline), other.now)
    }

    @Test fun `whoever you block is gone from it at once, and the shelf with its owner`() = watched { model ->
        assertEquals(Outcome.Saved, friends.block(service.somebody("leo")))
        assertEquals(listOf(0, 0, null), model.shelf.run { listOf(cheers.size, replies.size, books.last().suggestedBy) })
        until { asked("sharedShelf").isNotEmpty() }
        assertEquals(Outcome.Saved, friends.block(service.somebody("ana")))
        assertTrue(model.now.gone)
    }

    @Test fun `a book of it that you add is marked at once, and the page is asked again`() = watched { model ->
        val hold = CompletableDeferred<Unit>()
        service.before = { if (it.startsWith("sharedShelf")) hold.await() }
        service.shelve(INN.id, "want_to_read", null)
        shelf.refresh()
        until { model.shelf.books.last().mine?.status == "want_to_read" }
        assertEquals(0, model.shelf.missing)
        hold.complete(Unit)
        until { asked("sharedShelf").isNotEmpty() }
    }

    @Test fun `a page that's closed isn't asked about`() = opened { model ->
        shelf.refresh()
        service.shelve(INN.id, "want_to_read", null)
        shelf.refresh()
        delay(50)
        assertEquals(emptyList<String>(), asked("sharedShelf"))
        assertEquals("want_to_read", model.shelf.books.last().mine?.status)
    }

    @Test fun `your own is as you have it on this phone`() = opened("rainy") { model ->
        assertEquals(listOf("Kettle and Crow", "Tide Charts"), model.titles)
        val hold = CompletableDeferred<Unit>()
        service.before = { if (it.startsWith("sharedShelf")) hold.await() }
        mine.change("rainy", "Storms", null)
        mine.number("rainy", true)
        mine.show("rainy", ShelfAudience.Link)
        mine.put(mine.all.value!!.first(), listOf("goblin"), tell = false)
        mine.arrange(mine.all.value!!.first(), listOf("tide", "goblin", "kettle"))
        assertEquals(listOf("Storms", null, true, ShelfAudience.Link, 3), model.shelf.run { listOf(name, description, numbered, audience, count) })
        assertEquals(listOf("Tide Charts", "The Goblin Almanac", "Kettle and Crow"), model.titles)
        assertEquals(listOf("tide", "goblin", "kettle"), model.shelf.books.map { it.copyId })
        hold.complete(Unit)
    }

    @Test fun `what you changed on another device shows once the page is asked again`() = opened("rainy") { model ->
        val before = service.mine
        service.mine = before.map { if (it.id == "rainy") it.copy(name = "Storms", books = listOf("tide")) else it }
        model.load()
        assertEquals("Storms" to listOf("Tide Charts"), model.shelf.name to model.titles)
        service.mine = before
        // And a book that's new in your library too.
        service.books += row("Salt Roads", id = "new")
        service.mine = before.map { if (it.id == "rainy") it.copy(books = it.books + "new") else it }
        model.load()
        assertEquals(listOf("Kettle and Crow", "Tide Charts", "Salt Roads"), model.titles)
    }

    @Test fun `one that's the same in both asks for nothing more, and a friend's never does`() = opened("rainy") { model ->
        model.load()
        model("cozy").load()
        assertEquals(listOf("sharedShelf rainy", "sharedShelf cozy"), service.asked)
    }

    @Test fun `one of yours that this phone doesn't know yet is shown as the database has it`() = opened("cozy") {
        service.mine += live.bookworms.app.data.MyShelf("new", "Made elsewhere", "Hm", listOf("tide"))
        val page = model("new").also { it.load() }
        assertEquals("Made elsewhere" to listOf("Tide Charts"), page.shelf.name to page.titles)
    }

    // Your own

    @Test fun `sharing it, once, and why not`() = opened("rainy") { model ->
        loses("shareShelf")
        assertEquals("the answer got lost, not the sharing", Outcome.Saved, model.share())
        assertTrue(model.shelf.sharedAt != null)
        service.after = {}
        val empty = model("someday").also { it.load() }
        assertEquals(Outcome.Failed("Put a book on the shelf first. A private book doesn't count."), empty.share())
        fails("shareShelf")
        assertEquals(Outcome.Failed(BookActions.OFFLINE), empty.share())
        fails("shareShelf", broken)
        assertEquals(Outcome.Failed("Couldn't share the shelf. Try again."), empty.share())
    }

    @Test fun `a note on a book, a new one, and none`() = opened("rainy") { model ->
        fun note() = model.shelf.books.first().note
        assertEquals(Outcome.Saved, model.note("kettle", "  For the storm.\n"))
        assertEquals("For the storm.", note())
        loses("noteOnShelf")
        assertEquals(Outcome.Saved, model.note("kettle", "For any storm."))
        assertEquals("For any storm.", note())
        service.after = {}
        fails("noteOnShelf")
        assertEquals(Outcome.Failed(BookActions.OFFLINE), model.note("kettle", "Lost"))
        fails("noteOnShelf", BackendError(404, BackendError.GONE, ""))
        assertEquals(Outcome.Failed("Couldn't save the note. Try again."), model.note("kettle", "Lost"))
        service.before = {}
        assertEquals(Outcome.Saved, model.note("kettle", " "))
        assertNull(note())
        assertEquals("noteOnShelf rainy kettle null", asked("noteOnShelf").last())
    }

    @Test fun `a friend's book goes on at the end with their reason, and into your library`() = opened("rainy") { model ->
        assertEquals(Outcome.Saved, model.decide("g1", add = true))
        assertEquals(listOf("Kettle and Crow", "Tide Charts", "A Thief of Tea"), model.titles)
        assertEquals("It's the rainiest." to "leo", model.shelf.books.last().run { note to suggestedBy?.id })
        assertEquals(emptyList<Any>(), model.shelf.suggestions)
        assertTrue(shelf.books.value!!.any { it.bookId == TEA.id })
        assertTrue("copy-book-tea" in mine.all.value!!.first().books)
    }

    @Test fun `no is said once, also when the answer got lost`() = opened("rainy") { model ->
        loses("decideSuggestion")
        assertEquals(Outcome.Saved, model.decide("g1", add = false))
        assertEquals(1, asked("decideSuggestion").size)
        assertEquals(2 to 0, model.titles.size to model.shelf.suggestions.size)
    }

    @Test fun `yes whose answer got lost is looked at, and one that was taken back says so`() = opened("rainy") { model ->
        loses("decideSuggestion")
        assertEquals(Outcome.Saved, model.decide("g1", add = true))
        assertEquals(3, model.titles.size)
        service.after = {}
        service.withShares()
        model.load()
        service.shelfPages = service.shelfPages.map { it.copy(suggestions = emptyList()) }
        assertEquals(Outcome.Failed("That suggestion was taken back, or you answered it on another device."), model.decide("g1", add = true))
        assertEquals(emptyList<Any>(), model.shelf.suggestions)
        service.withShares()
        model.load()
        fails("decideSuggestion")
        assertEquals(Outcome.Failed(BookActions.OFFLINE), model.decide("g1", add = true))
    }

    @Test fun `yes that never arrived, for one you said no to elsewhere, isn't taken for saved`() = opened("rainy") { model ->
        service.before = {
            if (it.startsWith("decideSuggestion")) {
                service.shelfPages = service.shelfPages.map { page -> page.copy(suggestions = emptyList()) }
                throw lost
            }
        }
        assertEquals(Outcome.Failed("That suggestion was taken back, or you answered it on another device."), model.decide("g1", add = true))
        assertEquals(2, model.titles.size)
    }

    // A friend's

    @Test fun `of several copies of a book the furthest along counts, in any edition`() = opened { model ->
        service.books += live.bookworms.app.library.row("The Inn at Low Water", "want_to_read", 0.0, "Bea Strand", id = "inn-again")
        service.books += live.bookworms.app.library.row("Kettle and Crow", "finished", 100.0, "Ida Renn", id = "kettle-again")
        shelf.refresh()
        assertEquals(listOf("finished", "finished", "want_to_read"), model.shelf.books.map { it.mine?.status })
    }

    @Test fun `a reply goes up once and the feed knows`() = opened { model ->
        activity.load(force = true)
        loses("answerShelf")
        assertEquals(Outcome.Saved, model.answer("Cozy is right."))
        assertEquals(listOf("No Salt Road?", "Cozy is right."), model.shelf.replies.map { it.body })
        assertEquals(2, activity.feed.value!!.entries.filterIsInstance<FeedEntry.Shelf>().single().shelf.replyCount)
        service.after = {}
        assertEquals(Outcome.Saved, model.removeReply("said-2"))
        assertEquals(1, model.shelf.replies.size)
    }

    @Test fun `a suggestion waits for its answer, once`() = opened { model ->
        loses("suggestForShelf")
        assertEquals("the answer got lost, not the suggestion", Outcome.Saved, model.suggest(ROADS.id, " It has an inn. "))
        assertEquals(listOf("The Salt Road" to "It has an inn."), model.shelf.suggestions.map { it.book.title to it.note })
        service.after = {}
        assertEquals(Outcome.Failed("You've suggested that one already. Ana decides whether it goes on."), model.suggest(ROADS.id, ""))
        assertEquals(Outcome.Failed("That book is on the shelf already."), model.suggest(INN.id, ""))
        assertEquals("suggestForShelf cozy book-inn null", asked("suggest").last())
        fails("suggestForShelf", broken)
        assertEquals(Outcome.Failed("Couldn't send your suggestion. Try again."), model.suggest(TEA.id, ""))
    }

    @Test fun `when nobody can say whether it was sent, the next try takes one that's there for yours`() = opened { model ->
        loses("suggestForShelf")
        fails("sharedShelf")
        assertEquals(Outcome.Failed(BookActions.OFFLINE), model.suggest(ROADS.id, ""))
        service.after = {}
        service.before = {}
        assertEquals(Outcome.Saved, model.suggest(ROADS.id, ""))
        assertEquals(1, there("cozy").suggestions.size)
    }

    @Test fun `taking a suggestion back, unless it was answered`() = opened { model ->
        model.suggest(ROADS.id, "")
        val id = model.shelf.suggestions.single().id
        loses("takeBackSuggestion")
        assertEquals(Outcome.Saved, model.takeBack(id))
        assertEquals(0, model.shelf.suggestions.size)
        service.after = {}
        assertEquals(Outcome.Failed("Couldn't take it back. It may have been answered already."), model.takeBack(id))
    }

    @Test fun `what you don't have goes on your list, and it says how many`() = opened { model ->
        var said: String? = null
        assertEquals(Outcome.Saved, model.addMissing { said = it })
        assertEquals("Added 1 book to Want to read.", said)
        assertEquals(0, model.shelf.missing)
        assertEquals("want_to_read", shelf.books.value!!.single { it.bookId == INN.id }.status)
        assertEquals(Outcome.Saved, model.addMissing { said = it })
        assertEquals("They're all in your library already.", said)
    }

    @Test fun `when that answer gets lost it's counted`() = opened { model ->
        var said: String? = null
        loses("addShelfToList")
        assertEquals(Outcome.Saved, model.addMissing { said = it })
        assertEquals("Added 1 book to Want to read.", said)
        service.withShares()
        service.after = {}
        model.load()
        said = null
        fails("addShelfToList")
        assertEquals(Outcome.Failed(BookActions.OFFLINE), model.addMissing { said = it })
        fails("addShelfToList", broken)
        assertEquals(Outcome.Failed("Couldn't add them. Try again."), model.addMissing { said = it })
        assertNull(said)
    }

    @Test fun `a copy of your own, with its books in your library`() = opened { model ->
        var made: String? = null
        assertEquals(Outcome.Saved, model.copy { made = it })
        val copy = mine.all.value!!.single { it.id == made }
        assertEquals("Cozy for beginners" to 3, copy.name to copy.books.size)
        assertEquals(0, model.shelf.missing)
    }

    @Test fun `it or a reply is reported`() = opened { model ->
        assertEquals(Outcome.Saved, model.report(ReportReason.Spam, " "))
        assertEquals(Outcome.Saved, model.reportReply("a1", ReportReason.Other, "Rude "))
        assertEquals(listOf("reportShelf cozy spam null", "reportShelfReply a1 other Rude"), asked("report"))
        fails("reportShelf")
        assertTrue(model.report(ReportReason.Spam, "") is Outcome.Failed)
    }

    @Test fun `a change goes on when whoever asked for it is gone, and says what went wrong`() = opened("rainy") { model ->
        val hold = CompletableDeferred<Unit>()
        service.before = {
            if (it.startsWith("noteOnShelf")) {
                hold.await()
                throw broken
            }
        }
        val saving = async { model.note("kettle", "For the storm.") }
        until { asked("noteOnShelf").isNotEmpty() }
        saving.cancel()
        hold.complete(Unit)
        until { notes.now.value?.text == "Couldn't save the note. Try again." }
    }
}
