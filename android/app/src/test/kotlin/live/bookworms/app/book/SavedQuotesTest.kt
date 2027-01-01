package live.bookworms.app.book

import java.io.File
import kotlinx.coroutines.CompletableDeferred
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.async
import kotlinx.coroutines.cancelAndJoin
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch
import kotlinx.coroutines.runBlocking
import kotlinx.coroutines.withTimeout
import live.bookworms.app.MainNow
import live.bookworms.app.data.BackendError
import live.bookworms.app.data.BookQuotes
import live.bookworms.app.data.ClubRead
import live.bookworms.app.data.FakeBackend
import live.bookworms.app.data.ME
import live.bookworms.app.data.Me
import live.bookworms.app.data.NewQuote
import live.bookworms.app.data.SavedQuote
import live.bookworms.app.data.copiesIn
import live.bookworms.app.library.BookActions
import live.bookworms.app.library.Outcome
import live.bookworms.app.library.ShelfModel
import live.bookworms.app.library.row
import live.bookworms.app.library.Notes
import live.bookworms.rules.QuotePlace
import live.bookworms.rules.ReportReason
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Rule
import org.junit.Test
import org.junit.rules.TemporaryFolder

class SavedQuotesTest {
    @get:Rule val main = MainNow()
    @get:Rule val folder = TemporaryFolder()

    private val mine = SavedQuote("q1", ME, "Beware.", percent = 12.0, placeLabel = "Chapter 3", mine = true)
    private val theirs = SavedQuote("q2", "u2", "Careful.", percent = 10.0, username = "ana", displayName = "Ana")
    private val new = NewQuote("Onward.", null, QuotePlace(41.0), onlyMe = false)

    private val service = FakeBackend().apply {
        books = listOf(row("Piranesi", percent = 41.0, id = "c1"))
        quotes = BookQuotes(listOf(this@SavedQuotesTest.mine, theirs), 2, 61.0)
        clubsReading = listOf(ClubRead("cb0", "Later", "upcoming", "c0"), ClubRead("cb1", "Night Owls", "finished", "c1"), ClubRead("cb2", "Leaves", "current", "c2"))
    }
    private val shelf by lazy { main.kept(ShelfModel(service, copiesIn(File(folder.root, "copies")), ME) { 0L }) }
    private val notes = Notes()

    private fun test(work: suspend CoroutineScope.() -> Unit) = runBlocking { work() }
    private suspend fun until(what: () -> Boolean) = withTimeout(2_000) { while (!what()) delay(5) }
    private suspend fun quotes(): SavedQuotes {
        shelf.load()
        return main.kept(BookModel(service, shelf, "book-c1", notes = notes)).quotes.also { until { it.state.value.known } }
    }
    private fun asked(what: String) = service.asked.count { it.startsWith(what) }

    private val lost = BackendError(null, "offline", "")

    @Test fun `yours, theirs, what waits, and the clubs it can go to`() = test {
        val state = quotes().state.value
        assertEquals(listOf(mine), state.mine)
        assertEquals(listOf(theirs), state.others)
        assertEquals("2 quotes from further on, the next at 61%. Keep reading to unlock them.", state.locked)
        assertEquals(listOf("Leaves", "Night Owls"), state.clubs.map { it.clubName })
        assertTrue(state.covers)
        assertFalse(state.failed)
    }

    @Test fun `swear words show for who asked for that`() = test {
        service.me = Me("Sam", "sam", filterProfanity = false)
        assertFalse(quotes().state.value.covers)
    }

    @Test fun `only somebody else's words can need covering`() = test {
        service.quotes = BookQuotes(listOf(mine))
        quotes()
        assertFalse("me" in service.asked)
    }

    @Test fun `not loading says so, and what was there stays`() = test {
        service.before = { if (it.startsWith("quotes")) throw lost }
        shelf.load()
        val quotes = main.kept(BookModel(service, shelf, "book-c1")).quotes
        until { quotes.state.value.failed }
        assertFalse(quotes.state.value.known)
        service.before = {}
        quotes.load()
        assertEquals(listOf(mine), quotes.state.value.mine)
        assertFalse(quotes.state.value.failed)
        service.before = { if (it.startsWith("quotes")) throw lost }
        quotes.load()
        assertEquals(listOf(mine), quotes.state.value.mine)
        assertTrue(quotes.state.value.failed)
    }

    @Test fun `clubs that don't come are no trouble`() = test {
        service.before = { if (it.startsWith("clubsReading")) throw lost }
        val quotes = quotes()
        assertEquals(emptyList<ClubRead>(), quotes.state.value.clubs)
        assertFalse(quotes.state.value.failed)
    }

    @Test fun `reading on may unlock some`() = test {
        val quotes = quotes()
        service.quotes = BookQuotes(listOf(mine, theirs, theirs.copy(id = "q3", percent = 61.0)))
        service.books = listOf(row("Piranesi", percent = 62.0, id = "c1"))
        shelf.refresh()
        until { quotes.state.value.others.size == 2 }
        assertNull(quotes.state.value.locked)
        val before = asked("quotes")
        shelf.refresh()
        assertEquals("nothing changed", before, asked("quotes"))
    }

    private val further = theirs.copy(id = "q3", percent = 61.0)

    @Test fun `the shield hides what's further on once it's saved, not while it's on its way`() = test {
        service.quotes = BookQuotes(listOf(mine, theirs, further))
        val quotes = quotes()
        val on = shelf.show("c1") { it.copy(spoilerShield = true) }
        delay(20)
        assertEquals("the database would still answer as before", 1, asked("quotes"))
        service.quotes = BookQuotes(listOf(mine, theirs), 1, 61.0)
        shelf.keep(on)
        until { quotes.state.value.others == listOf(theirs) }
        assertEquals("1 quote from further on, the next at 61%. Keep reading to unlock it.", quotes.state.value.locked)
    }

    @Test fun `when it can't be asked what you may see now, others' go`() = test {
        val quotes = quotes()
        service.before = { if (it.startsWith("quotes")) throw lost }
        shelf.changed("c1") { it.copy(spoilerShield = true) }
        until { quotes.state.value.failed }
        assertEquals(emptyList<SavedQuote>(), quotes.state.value.others)
        assertNull(quotes.state.value.locked)
        assertEquals(listOf(mine), quotes.state.value.mine)
    }

    @Test fun `an old answer that comes late changes nothing`() = test {
        service.quotes = BookQuotes(listOf(mine, theirs, further))
        val quotes = quotes()
        val hold = CompletableDeferred<Unit>()
        service.after = { if (it == "quotes") hold.await() }
        val late = CoroutineScope(Dispatchers.Main).async { quotes.load() }
        until { asked("quotes") == 2 }
        service.after = {}
        service.quotes = BookQuotes(listOf(mine, theirs), 1, 61.0)
        shelf.changed("c1") { it.copy(spoilerShield = true) }
        until { quotes.state.value.others == listOf(theirs) }
        hold.complete(Unit)
        late.await()
        assertEquals(listOf(theirs), quotes.state.value.others)
    }

    @Test fun `a new one and a changed one stand there once they're saved`() = test {
        val quotes = quotes()
        assertEquals(Outcome.Saved, quotes.save(null, new))
        assertEquals(listOf("Beware.", "Onward."), quotes.state.value.mine.map { it.body })
        assertEquals(Outcome.Saved, quotes.save("q1", new.copy(body = "Beware!", onlyMe = true)))
        assertEquals("Beware!" to true, quotes.state.value.mine.first().run { body to onlyMe })
    }

    @Test fun `one whose answer got lost isn't saved twice`() = test {
        val quotes = quotes()
        service.after = { if (it.startsWith("addQuote")) throw lost }
        assertEquals(Outcome.Saved, quotes.save(null, new))
        assertEquals(1, asked("addQuote"))
        assertEquals(2, quotes.state.value.mine.size)
    }

    @Test fun `nor when the list can't be asked for until later`() = test {
        val quotes = quotes()
        service.after = {
            if (it.startsWith("addQuote")) {
                service.before = { throw lost }
                throw lost
            }
        }
        assertEquals(Outcome.Failed(BookActions.OFFLINE), quotes.save(null, new))
        assertEquals(Outcome.Failed(BookActions.OFFLINE), quotes.save(null, new))
        service.before = {}
        service.after = {}
        assertEquals(Outcome.Saved, quotes.save(null, new))
        assertEquals("only the first went out", 1, asked("addQuote"))
        assertEquals(2, service.quotes.quotes.count { it.mine })
    }

    @Test fun `nor when it arrives after the list was asked for`() = test {
        val quotes = quotes()
        service.before = { if (it.startsWith("addQuote")) throw lost }
        assertEquals(Outcome.Failed(BookActions.OFFLINE), quotes.save(null, new))
        service.before = {}
        service.addQuote("book-c1", new)
        assertEquals(Outcome.Saved, quotes.save(null, new))
        assertEquals(2, service.quotes.quotes.count { it.mine })
        // Once that's known, the same words can be saved again.
        assertEquals(Outcome.Saved, quotes.save(null, new))
        assertEquals(3, service.quotes.quotes.count { it.mine })
    }

    @Test fun `the same words saved before don't count as this one`() = test {
        service.quotes = BookQuotes(listOf(mine.copy(body = "Onward.", percent = 41.0, placeLabel = null)))
        val quotes = quotes()
        service.before = { if (it.startsWith("addQuote")) throw lost }
        assertEquals(Outcome.Failed(BookActions.OFFLINE), quotes.save(null, new))
        service.before = {}
        assertEquals(Outcome.Saved, quotes.save(null, new))
        assertEquals(2, quotes.state.value.mine.size)
    }

    @Test fun `why it didn't save`() = test {
        val quotes = quotes()
        suspend fun fails(e: BackendError, id: String? = null): Outcome {
            service.before = { if ("Quote " in it) throw e }
            return quotes.save(id, new)
        }
        assertEquals(Outcome.Failed("A book can have 100 quotes at most."), fails(BackendError(400, "23514", "", forReader = "A book can have 100 quotes at most.")))
        assertEquals(Outcome.Failed(BookActions.DIDNT_SAVE), fails(BackendError(500, "", "")))
        assertEquals(Outcome.Failed("That quote is gone. It may have been deleted on another device."), fails(BackendError(404, BackendError.GONE, ""), "q1"))
    }

    @Test fun `one that's gone leaves the list`() = test {
        val quotes = quotes()
        service.quotes = BookQuotes(listOf(theirs))
        service.before = { if (it.startsWith("pinQuote")) throw BackendError(404, BackendError.GONE, "") }
        assertEquals(Outcome.Failed("That quote is gone. It may have been deleted on another device."), quotes.pin("q1", true))
        assertEquals(emptyList<SavedQuote>(), quotes.state.value.mine)
    }

    @Test fun `pinned, taken down, deleted`() = test {
        val quotes = quotes()
        assertEquals(Outcome.Saved, quotes.pin("q1", true))
        assertTrue(quotes.state.value.mine.single().pinned)
        assertEquals(Outcome.Saved, quotes.pin("q1", false))
        assertFalse(quotes.state.value.mine.single().pinned)
        assertEquals(Outcome.Saved, quotes.delete("q1"))
        assertEquals(emptyList<SavedQuote>(), quotes.state.value.mine)
    }

    @Test fun `what was changed shows even when the list doesn't come again`() = test {
        val quotes = quotes()
        service.before = { if (it.startsWith("quotes")) throw lost }
        assertEquals(Outcome.Saved, quotes.pin("q1", true))
        assertTrue(quotes.state.value.mine.single().pinned)
        assertEquals(Outcome.Saved, quotes.save("q1", new))
        assertEquals("Onward.", quotes.state.value.mine.single().body)
        assertEquals(Outcome.Saved, quotes.delete("q1"))
        assertEquals(emptyList<SavedQuote>(), quotes.state.value.mine)
        assertTrue(quotes.state.value.failed)
    }

    @Test fun `a change whose answer got lost is looked up`() = test {
        val quotes = quotes()
        service.after = { if ("Quote " in it) throw lost }
        assertEquals(Outcome.Saved, quotes.pin("q1", true))
        assertEquals(Outcome.Saved, quotes.save("q1", new))
        assertEquals(Outcome.Saved, quotes.delete("q1"))
        service.after = {}
        service.quotes = BookQuotes(listOf(mine))
        quotes.load()
        service.before = { if (it.startsWith("deleteQuote")) throw lost }
        assertEquals(Outcome.Failed(BookActions.OFFLINE), quotes.delete("q1"))
        assertEquals(listOf(mine), quotes.state.value.mine)
    }

    @Test fun `a post says it's there, with your note, at its place`() = test {
        val quotes = quotes()
        val club = quotes.state.value.clubs.first()
        assertEquals(Outcome.Saved, quotes.post(mine.copy(note = "Mine"), club))
        assertEquals(1, service.asked.count { it == "postQuote cb2 “Beware.”\n\nMine 12.0 Chapter 3" })
        service.before = { if (it.startsWith("postQuote")) throw BackendError(403, "42501", "") }
        assertEquals(Outcome.Failed("Couldn't post that. Are you still in this club?"), quotes.post(mine, club))
        service.before = { if (it.startsWith("postQuote")) throw BackendError(500, "", "") }
        assertEquals(Outcome.Failed("Couldn't post that. Try again."), quotes.post(mine, club))
        service.before = { throw lost }
        assertEquals(Outcome.Failed(BookActions.OFFLINE), quotes.post(mine, club))
    }

    @Test fun `a post whose answer got lost isn't sent twice`() = test {
        val quotes = quotes()
        val club = quotes.state.value.clubs.first()
        service.after = {
            if (it.startsWith("postQuote")) {
                service.before = { throw lost }
                throw lost
            }
        }
        assertEquals(Outcome.Failed(BookActions.OFFLINE), quotes.post(mine, club))
        service.before = {}
        assertEquals(Outcome.Saved, quotes.post(mine, club))
        assertEquals(1, asked("postQuote"))
        // Later on the same one may go there again.
        service.after = {}
        assertEquals(Outcome.Saved, quotes.post(mine, club))
        assertEquals(2, asked("postQuote"))
    }

    @Test fun `nor one that arrives after the club was asked`() = test {
        val quotes = quotes()
        val club = quotes.state.value.clubs.first()
        service.before = { if (it.startsWith("postQuote")) throw lost }
        assertEquals(Outcome.Failed(BookActions.OFFLINE), quotes.post(mine, club))
        service.before = {}
        service.posted = listOf("cb2 “Beware.” 12.0")
        assertEquals(Outcome.Saved, quotes.post(mine, club))
        assertEquals("only the first went out", 1, asked("postQuote"))
    }

    @Test fun `the same post twice at once goes once`() = test {
        val quotes = quotes()
        val (club, other) = quotes.state.value.clubs
        val hold = CompletableDeferred<Unit>()
        service.before = { if (it.startsWith("postQuote")) hold.await() }
        val first = CoroutineScope(Dispatchers.Main).async { quotes.post(mine, club) }
        until { asked("postQuote") == 1 }
        val second = CoroutineScope(Dispatchers.Main).async { quotes.post(mine, club) }
        val elsewhere = CoroutineScope(Dispatchers.Main).async { quotes.post(mine, other) }
        delay(20)
        hold.complete(Unit)
        assertEquals(listOf(Outcome.Saved, Outcome.Busy, Outcome.Saved), listOf(first.await(), second.await(), elsewhere.await()))
        assertEquals(2, service.posted.size)
    }

    @Test fun `a report goes to who looks at them`() = test {
        val quotes = quotes()
        assertEquals(Outcome.Saved, quotes.report("q2", ReportReason.entries.first(), "x"))
        assertEquals(1, asked("reportQuote q2 ${ReportReason.entries.first().key} x"))
        service.before = { throw lost }
        assertEquals(Outcome.Failed("Couldn't send the report. Try again."), quotes.report("q2", ReportReason.entries.first(), "x"))
    }

    @Test fun `a second change waits for the first`() = test {
        val quotes = quotes()
        val hold = CompletableDeferred<Unit>()
        service.before = { if (it.startsWith("pinQuote")) hold.await() }
        val first = CoroutineScope(Dispatchers.Main).async { quotes.pin("q1", true) }
        val second = CoroutineScope(Dispatchers.Main).async { quotes.delete("q1") }
        delay(20)
        assertEquals(0, asked("deleteQuote"))
        hold.complete(Unit)
        assertEquals(listOf(Outcome.Saved, Outcome.Saved), listOf(first.await(), second.await()))
        assertEquals(emptyList<SavedQuote>(), quotes.state.value.mine)
    }

    @Test fun `a save goes on when the page is left, and says when it failed`() = test {
        val quotes = quotes()
        val hold = CompletableDeferred<Unit>()
        service.before = {
            if (it.startsWith("deleteQuote")) {
                hold.await()
                throw BackendError(500, "", "")
            }
        }
        CoroutineScope(Dispatchers.Main).launch { quotes.delete("q1") }.cancelAndJoin()
        hold.complete(Unit)
        until { notes.now.value?.text == BookActions.DIDNT_SAVE }
    }
}
