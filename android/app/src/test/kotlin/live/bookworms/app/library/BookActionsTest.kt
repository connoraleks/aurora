package live.bookworms.app.library

import androidx.lifecycle.ViewModelStore
import java.io.File
import kotlinx.coroutines.CompletableDeferred
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.NonCancellable
import kotlinx.coroutines.async
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch
import kotlinx.coroutines.runBlocking
import kotlinx.coroutines.withContext
import kotlinx.coroutines.withTimeout
import kotlinx.coroutines.yield
import kotlinx.serialization.builtins.ListSerializer
import kotlinx.serialization.builtins.SetSerializer
import kotlinx.serialization.builtins.serializer
import live.bookworms.app.MainNow
import live.bookworms.app.data.BackendError
import live.bookworms.app.data.CopyChange
import live.bookworms.app.data.FakeBackend
import live.bookworms.app.data.LogEvent
import live.bookworms.app.data.ME
import live.bookworms.app.data.NewLog
import live.bookworms.app.data.ShelfRow
import live.bookworms.app.data.copiesIn
import live.bookworms.app.usage.Counted
import live.bookworms.rules.FinishMoment
import live.bookworms.rules.Format
import live.bookworms.rules.ProgressMode
import live.bookworms.rules.Screen
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Rule
import org.junit.Test
import org.junit.rules.TemporaryFolder

class BookActionsTest {
    @get:Rule val main = MainNow()
    @get:Rule val folder = TemporaryFolder()

    private val service = FakeBackend().apply { books = listOf(row("Piranesi", percent = 41.0, id = "c1"), row("Circe", "want_to_read", id = "c2")) }
    private val copies by lazy { copiesIn(File(folder.root, "copies")) }
    private val shelf by lazy { main.kept(ShelfModel(service, copies, ME) { 0L }) }
    private val notes = Notes()
    private val actions by lazy { main.kept(BookActions(service, shelf, notes, counts = counted, today = { "2026-12-29" })) }
    private val counted = Counted()

    private fun opened(work: suspend CoroutineScope.() -> Unit) = runBlocking {
        shelf.load()
        service.asked.clear()
        work()
    }

    private suspend fun until(what: suspend () -> Boolean) = withTimeout(2_000) { while (!what()) delay(5) }
    private fun shown(id: String = "c1") = shelf.row(id)!!
    private suspend fun kept() = copies.read(ME, "library", ListSerializer(ShelfRow.serializer()))?.associate { it.id to it.status }
    private fun asked(part: String) = service.asked.filter { it.startsWith(part) }

    /** Answers a question that starts with [part] with [error], and lets the rest through. */
    private fun fails(part: String, error: BackendError) {
        service.before = { if (it.startsWith(part)) throw error }
    }

    private val lost = BackendError(null, "offline", "")
    private val broken = BackendError(500, "", "")

    @Test fun `when it fails after the page that asked went away, a note says so`() = opened {
        val answer = CompletableDeferred<Unit>()
        service.before = {
            if (it.startsWith("setStatus")) {
                answer.await()
                throw lost
            }
        }
        val page = async { actions.setStatus(shown(), "want_to_read") }
        until { asked("setStatus").isNotEmpty() }
        page.cancel()
        answer.complete(Unit)
        until { notes.now.value != null }
        assertEquals(BookActions.OFFLINE, notes.now.value?.text)
        assertEquals("reading", shown().status)
    }

    @Test fun `a status shows at once, is saved, and can be taken back`() = opened {
        val answer = CompletableDeferred<Unit>()
        service.before = { if (it.startsWith("setStatus")) answer.await() }
        val saving = async { actions.setStatus(shown(), "want_to_read") }
        until { asked("setStatus").isNotEmpty() }
        assertEquals("want_to_read", shown().status)
        assertEquals("The point comes before the move", listOf("undoPoint c1", "setStatus c1 want_to_read"), service.asked)
        assertNull("Nothing is said before it's saved", notes.now.value)
        answer.complete(Unit)
        assertEquals(Outcome.Saved, saving.await())
        assertEquals("Moved to Want to read", notes.now.value?.text)
        until { kept()?.get("c1") == "want_to_read" }
        until { asked("library").size == 1 }

        service.before = {}
        notes.undo()
        assertNull(notes.now.value)
        until { shown().status == "reading" }
        assertEquals(41.0, shown().percent, 0.0)
        until { shelf.undone.value == 1 }
    }

    @Test fun `a status that didn't save goes back, and says so`() = opened {
        fails("setStatus", broken)
        assertEquals(Outcome.Failed("That didn't save. Try again."), actions.setStatus(shown(), "finished"))
        assertEquals("reading", shown().status)
        assertNull(notes.now.value)
        fails("setStatus", lost)
        assertEquals(Outcome.Failed("You're offline. Check your connection and try again."), actions.setStatus(shown(), "finished"))
        assertEquals("reading", shown().status)
    }

    @Test fun `without a way back it's saved all the same, and offers no Undo`() = opened {
        fails("undoPoint", broken)
        assertEquals(Outcome.Saved, actions.setStatus(shown(), "want_to_read"))
        assertEquals("Moved to Want to read", notes.now.value?.text)
        assertNull(notes.now.value?.undo)
    }

    @Test fun `an Undo that fails says so, and the book shows as the database has it`() = opened {
        actions.setStatus(shown(), "want_to_read")
        fails("undo c1", broken)
        notes.undo()
        until { notes.now.value?.text == "That didn't save. Try again." }
        assertEquals("want_to_read", shown().status)
    }

    /** Both are picked before the first has an answer. */
    private fun twoPicks(first: Boolean, second: Boolean) = opened {
        val answer = CompletableDeferred<Unit>()
        service.before = {
            if (it.startsWith("setStatus")) {
                answer.await()
                if (if (it.endsWith("want_to_read")) !first else !second) throw broken
            }
        }
        val one = launch { actions.setStatus(shown(), "want_to_read") }
        val two = launch { actions.setStatus(shown(), "did_not_finish") }
        until { shown().status == "did_not_finish" }
        answer.complete(Unit)
        one.join()
        two.join()
        val last = if (second) "did_not_finish" else if (first) "want_to_read" else "reading"
        assertEquals(last, shown().status)
        assertEquals(last, service.books.first { it.id == "c1" }.status)
        assertEquals("One at a time, in the order they were picked", listOf("setStatus c1 want_to_read", "setStatus c1 did_not_finish"), asked("setStatus"))
    }

    @Test fun `two quick picks, both saved`() = twoPicks(first = true, second = true)
    @Test fun `two quick picks, the first not saved`() = twoPicks(first = false, second = true)
    @Test fun `two quick picks, the second not saved`() = twoPicks(first = true, second = false)
    @Test fun `two quick picks, neither saved`() = twoPicks(first = false, second = false)

    @Test fun `the same tap again while it's being saved does nothing`() = opened {
        val answer = CompletableDeferred<Unit>()
        service.before = { if (it.startsWith("saveLog")) answer.await() }
        val saving = async { actions.log(shown(), NewLog("ebook", 50.0)) }
        until { asked("saveLog").isNotEmpty() }
        assertEquals(Outcome.Busy, actions.log(shown(), NewLog("ebook", 50.0)))
        assertEquals("Not for another number either: it's one form", Outcome.Busy, actions.log(shown(), NewLog("ebook", 51.0)))
        assertEquals("Another book has its own", Outcome.Saved, actions.setStatus(shown("c2"), "reading"))
        answer.complete(Unit)
        assertEquals(Outcome.Saved, saving.await())
        assertEquals(1, asked("saveLog").size)
    }

    @Test fun `stars changed your mind about, and back, end as you left them`() = opened {
        val answer = CompletableDeferred<Unit>()
        service.before = { if (it.startsWith("saveCopy")) answer.await() }
        val taps = listOf(6, 8, 6).map { stars -> async { actions.rate(shown(), stars) }.also { until { shown().rating == stars } } }
        assertEquals("What's shown is being saved already", Outcome.Busy, actions.rate(shown(), 6))
        answer.complete(Unit)
        assertEquals(List(3) { Outcome.Saved }, taps.map { it.await() })
        assertEquals(6, shown().rating)
        assertEquals(6, service.books.first().rating)
    }

    @Test fun `a log moves the book, and its numbers are asked for again`() = opened {
        assertEquals(Outcome.Saved, actions.log(shown(), NewLog("ebook", 50.0, copy = NewLog.Copy(totalPages = 300))))
        assertEquals(50.0, shown().percent, 0.0)
        until { asked("stats").isNotEmpty() && asked("library").isNotEmpty() }
        assertEquals("ebook" to 300, shown().format to shown().totalPages)
        assertNull("A plain log says nothing", notes.now.value)
        assertNull(notes.moment.value)
    }

    @Test fun `logging something on your list starts it`() = opened {
        actions.log(shown("c2"), NewLog("ebook", 5.0))
        assertEquals("reading", shown("c2").status)
    }

    @Test fun `a log to the end finishes the book, with the moment and an Undo`() = opened {
        assertEquals(Outcome.Saved, actions.log(shown(), NewLog("ebook", 100.0)))
        assertEquals("finished", shown().status)
        assertEquals("Finished. Nice one!", notes.now.value?.text)
        assertTrue(notes.now.value?.undo != null)
        assertEquals(FinishMoment.Stamp to "DEC 29, 2026", notes.moment.value?.let { it.style to it.date })
        notes.played()
        // Logged once more, it was finished already.
        notes.clear()
        actions.log(shown(), NewLog("ebook", 100.0))
        assertNull(notes.now.value)
        assertNull(notes.moment.value)
    }

    @Test fun `finishing today doesn't say how you read it`() = opened {
        assertEquals(Outcome.Saved, actions.finishToday(shown(), note = "Lovely", minutes = 20))
        assertEquals(listOf(NewLog("physical", 100.0, note = "Lovely", minutes = 20)), service.logged)
        assertNull(shown().format)
        assertEquals("finished" to "2026-12-29", shown().status to shown().finishedOn)
        assertEquals("Finished. Nice one!", notes.now.value?.text)
    }

    @Test fun `finished before has a day or none, and the moment only for today`() = opened {
        assertEquals(Outcome.Saved, actions.finishEarlier(shown(), "2026-05-01"))
        assertEquals("finished" to "2026-05-01", shown().status to shown().finishedOn)
        assertNull(notes.moment.value)
        assertTrue(notes.now.value?.undo != null)
        // Changing the date of a finished book isn't a move.
        service.asked.clear()
        notes.clear()
        actions.finishEarlier(shown(), null)
        assertEquals(emptyList<String>(), asked("undoPoint"))
        assertNull(shown().finishedOn)
        assertNull(notes.now.value)
        actions.finishEarlier(shown("c2"), "2026-12-29")
        assertEquals(FinishMoment.Stamp, notes.moment.value?.style)
    }

    // An answer that got lost

    @Test fun `a log whose answer got lost is looked for, and isn't written twice`() = opened {
        service.after = { if (it.startsWith("saveLog")) throw lost }
        assertEquals(Outcome.Saved, actions.log(shown(), NewLog("ebook", 50.0, note = " Hm ")))
        assertEquals(1, service.logged.size)
        assertEquals(50.0, shown().percent, 0.0)
    }

    @Test fun `a log that never arrived is told, and can be tried again`() = opened {
        service.log = listOf(LogEvent(1, "ebook", 50.0, createdAt = "2026-11-01T10:00:00Z"))
        fails("saveLog", lost)
        assertEquals("The older entry isn't this one", Outcome.Failed("Couldn't save. You're offline. Check your connection and try again."), actions.log(shown(), NewLog("ebook", 50.0)))
        service.before = {}
        assertEquals(Outcome.Saved, actions.log(shown(), NewLog("ebook", 50.0)))
        assertEquals(1, service.logged.size)
    }

    @Test fun `with no way to look, the next try looks first`() = opened {
        service.after = { if (it.startsWith("saveLog")) throw lost }
        fails("log c1", lost)
        assertTrue(actions.log(shown(), NewLog("ebook", 50.0)) is Outcome.Failed)
        assertTrue("Still no way to look", actions.log(shown(), NewLog("ebook", 50.0)) is Outcome.Failed)
        assertEquals(1, asked("saveLog").size)
        service.before = {}
        service.after = {}
        assertEquals("It was there all along", Outcome.Saved, actions.log(shown(), NewLog("ebook", 50.0)))
        assertEquals(1, asked("saveLog").size)
        // The next one is a new one.
        assertEquals(Outcome.Saved, actions.log(shown(), NewLog("ebook", 50.0)))
        assertEquals(2, asked("saveLog").size)
    }

    @Test fun `a log that arrives after it was looked for isn't written again`() = opened {
        // The connection gave up first: what was sent is still on its way.
        fails("saveLog", lost)
        val late = NewLog("ebook", 50.0, note = "Hm")
        assertTrue(actions.log(shown(), late) is Outcome.Failed)
        service.before = {}
        service.saveLog("c1", late)
        assertEquals("It got there after all", Outcome.Saved, actions.log(shown(), late))
        assertEquals("Written once", 1, service.logged.size)
    }

    @Test fun `an answer from somewhere on the way says nothing about the log`() = opened {
        for ((day, gateway) in listOf(502, 503, 504, 522).withIndex()) {
            service.now = "2027-01-0${day + 1}T10:00:00Z"
            service.logged.clear()
            service.log = emptyList()
            service.after = { if (it.startsWith("saveLog")) throw BackendError(gateway, "", "") }
            assertEquals("$gateway", Outcome.Saved, actions.log(shown(), NewLog("ebook", 50.0)))
            assertEquals("$gateway", 1, service.logged.size)
        }
        service.after = { if (it.startsWith("setStatus")) throw BackendError(504, "", "") }
        assertEquals(Outcome.Saved, actions.setStatus(shown(), "want_to_read"))
    }

    @Test fun `a change whose answer got lost is what the database says`() = opened {
        service.after = { if (it.startsWith("setStatus")) throw lost }
        assertEquals(Outcome.Saved, actions.setStatus(shown(), "want_to_read"))
        assertEquals("want_to_read", shown().status)
    }

    // The rest of a copy

    @Test fun `stars show at once and go back`() = opened {
        assertEquals(Outcome.Saved, actions.rate(shown(), 9))
        assertEquals(9, shown().rating)
        fails("saveCopy", broken)
        assertEquals(Outcome.Failed("Couldn't save your rating. Try again."), actions.rate(shown(), null))
        assertEquals(9, shown().rating)
    }

    @Test fun `a review, and taking it off`() = opened {
        actions.saveReview(shown(), CopyChange.Review(8, "Good", true, listOf("dark"), "fast"))
        assertEquals("Good", shown().review)
        fails("saveCopy", broken)
        assertEquals(Outcome.Failed("Couldn't remove your review. Something went wrong on our end. Try again in a moment."), actions.removeReview(shown()))
        assertEquals("Good", shown().review)
        service.before = {}
        actions.removeReview(shown())
        assertEquals(null to null, shown().review to shown().rating)
    }

    @Test fun `private shows at once, and what it says when it fails`() = opened {
        assertEquals(emptySet<String>(), shelf.private.value)
        assertEquals(Outcome.Saved, actions.setPrivate(shown(), true))
        assertEquals(setOf("c1"), shelf.private.value)
        fails("setPrivate", broken)
        assertEquals(Outcome.Failed("Couldn't share this book again. It's still private. Try again."), actions.setPrivate(shown(), false))
        assertEquals(setOf("c1"), shelf.private.value)
        assertEquals(Outcome.Failed("Couldn't make this book private. It's still shared. Try again."), actions.setPrivate(shown("c2"), true))
        assertEquals(setOf("c1"), shelf.private.value)
    }

    @Test fun `private is what the database says when the answer got lost`() = opened {
        service.after = { if (it.startsWith("setPrivate")) throw lost }
        assertEquals(Outcome.Saved, actions.setPrivate(shown(), true))
        assertEquals(setOf("c1"), shelf.private.value)
        // It never got there.
        fails("setPrivate", lost)
        assertEquals(Outcome.Failed("Couldn't share this book again. It's still private. Try again."), actions.setPrivate(shown(), false))
        assertEquals(setOf("c1"), shelf.private.value)
    }

    @Test fun `with no way to ask, nothing says a book is private`() = opened {
        actions.setPrivate(shown(), true)
        until { copies.read(ME, "private", SetSerializer(String.serializer())) == setOf("c1") }
        service.after = {
            if (it.startsWith("setPrivate")) {
                service.before = { throw lost }
                throw lost
            }
        }
        assertEquals(Outcome.Failed("Couldn't check whether this book is private. Look again once you're online."), actions.setPrivate(shown(), false))
        assertNull(shelf.private.value)
        until { copies.read(ME, "private", SetSerializer(String.serializer())) == null }
        service.before = {}
        shelf.refresh()
        until { shelf.private.value == emptySet<String>() }
    }

    @Test fun `an old answer doesn't turn the private switch back`() = opened {
        val old = CompletableDeferred<Unit>()
        val answer = CompletableDeferred<Unit>()
        service.before = {
            if (it == "privateIds") {
                old.await()
                service.private = emptySet()
            } else if (it.startsWith("setPrivate")) answer.await()
        }
        launch { shelf.refresh() }
        until { asked("privateIds").isNotEmpty() }
        val saving = async { actions.setPrivate(shown(), true) }
        until { asked("setPrivate").isNotEmpty() }
        old.complete(Unit)
        delay(50)
        assertEquals(setOf("c1"), shelf.private.value)
        service.before = {}
        answer.complete(Unit)
        assertEquals(Outcome.Saved, saving.await())
        until { shelf.private.value == setOf("c1") }
    }

    @Test fun `spoiler shield and details`() = opened {
        actions.setSpoilerShield(shown(), true)
        assertTrue(shown().spoilerShield)
        assertEquals(Outcome.Saved, actions.saveDetails(shown(), listOf(CopyChange.Format("ebook"), CopyChange.Genre("fantasy")), kind = "manga"))
        assertEquals("ebook" to "fantasy", shown().format to shown().ownGenre)
        assertEquals(listOf("setComicKind book-c1 manga"), asked("setComicKind"))
        fails("setComicKind", BackendError(400, "P0001", ""))
        assertEquals(Outcome.Failed("Someone already set what kind of book this is."), actions.saveDetails(shown(), emptyList(), kind = "issue"))
        assertEquals("Nothing changed, nothing asked", 1, asked("saveCopy c1 Format").size)
    }

    // Cover art

    private val spanish = "https://covers.openlibrary.org/b/id/2-L.jpg"
    private val english = "https://covers.openlibrary.org/b/id/3-L.jpg"
    private val mine = "https://made-up.supabase.co/storage/v1/object/public/covers/$ME/book-c1-1.jpg"

    @Test fun `a cover you pick shows at once, and stays`() = opened {
        val answer = CompletableDeferred<Unit>()
        service.before = { if (it.startsWith("chooseCover")) answer.await() }
        val saving = async { actions.chooseCover(shown(), spanish) }
        until { asked("chooseCover").isNotEmpty() }
        assertEquals(spanish, shown().coverUrl)
        assertEquals("The same again", Outcome.Busy, actions.chooseCover(shown(), spanish))
        answer.complete(Unit)
        assertEquals(Outcome.Saved, saving.await())
        assertEquals(spanish, shown().coverUrl)
        assertEquals(Outcome.Saved, actions.chooseCover(shown(), null))
        assertNull(shown().ownCoverUrl)
        assertEquals(listOf("chooseCover book-c1 $spanish", "chooseCover book-c1 null"), asked("chooseCover"))
    }

    @Test fun `a cover that didn't save goes back`() = opened {
        fails("chooseCover", broken)
        assertEquals(Outcome.Failed("Couldn't change the cover. Try again."), actions.chooseCover(shown(), spanish))
        assertNull(shown().ownCoverUrl)
        fails("chooseCover", lost)
        assertEquals(Outcome.Failed(BookActions.OFFLINE), actions.chooseCover(shown(), spanish))
        assertNull(shown().ownCoverUrl)
        fails("chooseCover", BackendError(404, BackendError.GONE, ""))
        assertEquals(Outcome.Failed(BookActions.GONE), actions.chooseCover(shown(), spanish))
    }

    @Test fun `a cover whose answer got lost but arrived is saved`() = opened {
        service.after = { if (it.startsWith("chooseCover")) throw lost }
        assertEquals(Outcome.Saved, actions.chooseCover(shown(), spanish))
        assertEquals(spanish, shown().coverUrl)
    }

    @Test fun `the last cover you pick is the one that stays`() = opened {
        val answer = CompletableDeferred<Unit>()
        service.before = { if (it == "chooseCover book-c1 $spanish") answer.await() }
        val first = async { actions.chooseCover(shown(), spanish) }
        until { asked("chooseCover").isNotEmpty() }
        val second = async { actions.chooseCover(shown(), english) }
        until { shown().coverUrl == english }
        answer.complete(Unit)
        assertEquals(listOf<Outcome>(Outcome.Saved, Outcome.Saved), listOf(first.await(), second.await()))
        assertEquals(english, shown().coverUrl)
        assertEquals(english, service.books.first().ownCoverUrl)
    }

    @Test fun `a picture of yours becomes the cover, and the one before it goes`() = opened {
        assertEquals(Outcome.Saved, actions.uploadCover(shown(), { byteArrayOf(1, 2, 3) }))
        assertEquals(mine, shown().coverUrl)
        assertEquals(listOf("uploadCover book-c1 3", "chooseCover book-c1 $mine"), service.asked.take(2))
        assertEquals(Outcome.Saved, actions.uploadCover(shown(), { byteArrayOf(1) }))
        until { service.pictures == listOf(shown().coverUrl) && shown().coverUrl != mine }
        assertEquals(Outcome.Saved, actions.chooseCover(shown(), null))
        until { service.pictures.isEmpty() }
        assertNull(notes.now.value)
    }

    @Test fun `a picture that doesn't get there leaves the cover, and nothing of it stays behind`() = opened {
        fails("uploadCover", broken)
        assertEquals(Outcome.Failed("Couldn't upload that picture. Try again."), actions.uploadCover(shown(), { byteArrayOf(1) }))
        fails("uploadCover", lost)
        assertEquals(Outcome.Failed(BookActions.OFFLINE), actions.uploadCover(shown(), { byteArrayOf(1) }))
        assertEquals("Nothing was kept", emptyList<String>(), asked("chooseCover"))
        fails("chooseCover", broken)
        assertEquals(Outcome.Failed("Couldn't upload that picture. Try again."), actions.uploadCover(shown(), { byteArrayOf(1) }))
        assertNull(shown().ownCoverUrl)
        until { service.pictures.isEmpty() && asked("tidyCovers").size == 2 }
        fails("chooseCover", lost)
        assertEquals(Outcome.Failed(BookActions.OFFLINE), actions.uploadCover(shown(), { byteArrayOf(1) }))
        delay(50)
        assertEquals("It may still turn out to be chosen", 2, asked("tidyCovers").size)
    }

    @Test fun `a picture that got there though its answer was lost doesn't stay behind`() = opened {
        service.after = { if (it.startsWith("uploadCover")) throw lost }
        assertEquals(Outcome.Failed(BookActions.OFFLINE), actions.uploadCover(shown(), { byteArrayOf(1) }))
        until { asked("tidyCovers").isNotEmpty() && service.pictures.isEmpty() }
    }

    @Test fun `a picture that can't be opened, or takes forever, frees the way for another`() = opened {
        val unread = Outcome.Failed("Couldn't read that picture. Try another one.")
        assertEquals(unread, actions.uploadCover(shown(), { null }))
        // Nor does it wait for one that can't be told to stop.
        val album = CompletableDeferred<ByteArray>()
        val sending = async { actions.uploadCover(shown(), { withContext(NonCancellable) { album.await() } }) }
        yield()
        main.after(59_000)
        assertEquals(Outcome.Busy, actions.uploadCover(shown(), { byteArrayOf(1) }))
        main.after(2_000)
        assertEquals(unread, sending.await())
        assertEquals(emptyList<String>(), asked("uploadCover"))
        assertEquals(Outcome.Saved, actions.uploadCover(shown(), { byteArrayOf(1, 2) }))
        album.complete(byteArrayOf(9))
        delay(50)
        assertEquals("It came too late", listOf("uploadCover book-c1 2"), asked("uploadCover"))
    }

    @Test fun `one left behind goes with the next cover you pick`() = opened {
        service.pictures += mine
        assertEquals(Outcome.Saved, actions.chooseCover(shown(), spanish))
        until { service.pictures.isEmpty() }
    }

    @Test fun `one picture at a time, and none is tidied away before it's chosen`() = opened {
        service.books = service.books.map { if (it.id == "c2") it.copy(ownCoverUrl = mine) else it }
        shelf.refresh()
        val answer = CompletableDeferred<Unit>()
        service.before = { if (it == "chooseCover book-c1 $mine") answer.await() }
        val sending = async { actions.uploadCover(shown(), { byteArrayOf(1) }) }
        until { asked("chooseCover").isNotEmpty() }
        assertEquals(Outcome.Busy, actions.uploadCover(shown(), { byteArrayOf(2) }))
        assertEquals(Outcome.Saved, actions.chooseCover(shown("c2"), null))
        delay(50)
        assertEquals(emptyList<String>(), asked("tidyCovers"))
        answer.complete(Unit)
        assertEquals(Outcome.Saved, sending.await())
        until { asked("tidyCovers").isNotEmpty() }
        assertEquals(listOf(mine), service.pictures)
    }

    @Test fun `tidying that fails says nothing`() = opened {
        actions.uploadCover(shown(), { byteArrayOf(1) })
        fails("tidyCovers", broken)
        assertEquals(Outcome.Saved, actions.chooseCover(shown(), spanish))
        until { asked("tidyCovers").isNotEmpty() }
        delay(50)
        assertNull(notes.now.value)
        assertEquals(spanish, shown().coverUrl)
    }

    @Test fun `a book you remove goes when the database said yes`() = opened {
        fails("removeCopy", broken)
        assertEquals(Outcome.Failed("The book wasn't removed. Try again."), actions.remove(shown()))
        assertTrue(shelf.row("c1") != null)
        service.before = {}
        assertEquals(Outcome.Saved, actions.remove(shown()))
        assertNull(shelf.row("c1"))
    }

    @Test fun `what counts your books is asked again after one leaves or gets its stars`() {
        for ((name, change) in listOf<Pair<String, suspend () -> Outcome>>(
            "rate" to { actions.rate(shown("c2"), 8) },
            "remove" to { actions.remove(shown()) },
            "several" to { actions.removeAll(listOf(shown("c2"))) },
        )) opened {
            val loads = shelf.loads.value
            assertEquals(name, Outcome.Saved, change())
            until { shelf.loads.value == loads + 1 }
            assertTrue(name, asked("stats").isNotEmpty())
        }
    }

    @Test fun `a book that's gone elsewhere leaves here too`() = opened {
        service.books = service.books.drop(1)
        val row = shown()
        assertEquals(Outcome.Failed("This book isn't in your library anymore."), actions.setStatus(row, "finished"))
        until { shelf.row("c1") == null }
    }

    @Test fun `taking off an entry asks the book again`() = opened {
        service.log = listOf(LogEvent(7, "ebook", 50.0, createdAt = "2026-12-01T10:00:00Z"))
        assertEquals(Outcome.Saved, actions.deleteLog(shown(), 7))
        assertEquals(emptyList<LogEvent>(), service.log)
        until { asked("library").isNotEmpty() }
    }

    // Loads and leaving

    @Test fun `a load that began before a change doesn't bring the old value back`() = opened {
        val answer = CompletableDeferred<Unit>()
        val old = service.books
        service.before = { if (it == "library" && asked("library").size == 1) answer.await() }
        service.instead = { if (asked("library").size == 1) old else null }
        val loading = launch { shelf.load(force = true) }
        until { asked("library").isNotEmpty() }
        // A change that asks for nothing itself.
        assertFalse(shown().spoilerShield)
        actions.setSpoilerShield(shown(), true)
        answer.complete(Unit)
        loading.join()
        until { asked("library").size == 2 }
        assertTrue(shown().spoilerShield)
    }

    @Test fun `the page that asked may go away, and signing out ends it all`() = opened {
        val answer = CompletableDeferred<Unit>()
        service.before = { if (it.startsWith("setStatus")) answer.await() }
        val page = launch { actions.setStatus(shown(), "want_to_read") }
        until { asked("setStatus").isNotEmpty() }
        page.cancel()
        answer.complete(Unit)
        until { notes.now.value != null }

        val account = ViewModelStore().apply { put("shelf", shelf); put("actions", actions) }
        val late = CompletableDeferred<Unit>()
        service.before = { if (it.startsWith("setStatus")) late.await() }
        launch { actions.setStatus(shown("c2"), "reading") }
        until { asked("setStatus").size == 2 }
        account.clear()
        copies.clear()
        notes.clear()
        late.complete(Unit)
        delay(50)
        assertFalse(File(folder.root, "copies").exists())
        assertNull(notes.now.value)
    }

    @Test fun `finished on the log sheet, with how you read it picked there`() = opened {
        service.books = service.books.map { it.copy(format = null) }
        shelf.refresh()
        assertEquals(Outcome.Saved, actions.finishToday(shown(), "Wow", 30, Format.Ebook))
        assertEquals(NewLog("ebook", 100.0, note = "Wow", minutes = 30, copy = NewLog.Copy()), service.logged.single())
        until { shown().format == "ebook" }
    }

    // Stacks

    private fun stacked() {
        service.books = listOf("s1", "s2", "s3").mapIndexed { i, id -> row("Dune $id", percent = 10.0, id = id).copy(stackId = "t1", stackPlace = i + 1, libraryPlace = i + 1, readPlace = 4) }
        service.stacks = mapOf("t1" to "Dune")
    }

    @Test fun `a book that moves loses its place and its stack at once, and gets them back when it didn't save`() {
        stacked()
        opened {
            val answer = CompletableDeferred<Unit>()
            service.before = {
                if (it.startsWith("setStatus")) {
                    answer.await()
                    throw broken
                }
            }
            val moving = async { actions.setStatus(shown("s1"), "want_to_read") }
            until { shown("s1").status == "want_to_read" }
            assertEquals(listOf(null, 0, 0, 0), shown("s1").run { listOf(stackId, stackPlace, libraryPlace, readPlace) })
            assertEquals("t1", shown("s2").stackId)
            answer.complete(Unit)
            moving.await()
            assertEquals(listOf("t1", 1, 1, 4), shown("s1").run { listOf(stackId, stackPlace, libraryPlace, readPlace) })
        }
    }

    @Test fun `however a book leaves, one left alone stands by itself`() {
        for ((name, leave) in listOf<Pair<String, suspend (List<ShelfRow>) -> Unit>>(
            "status" to { rows -> rows.forEach { actions.setStatus(it, "did_not_finish") } },
            "finish" to { rows -> rows.forEach { actions.finishToday(it) } },
            "earlier" to { rows -> rows.forEach { actions.finishEarlier(it, null) } },
            "several" to { rows -> actions.moveAll(rows, "finished") },
            "several shown" to { rows -> actions.moveAll(rows, "want_to_read") },
            "remove" to { rows -> actions.removeAll(rows) },
        )) {
            stacked()
            runBlocking {
                shelf.refresh()
                // Nothing the database has since says so for it.
                service.instead = { service.books.map { if (it.id == "s3") it.copy(stackId = "t1") else it } }
                leave(listOf(shown("s1"), shown("s2")))
                assertEquals(name, listOf(null, 0), shown("s3").run { listOf(stackId, stackPlace) })
                assertTrue(name, shelf.books.value!!.all { it.stackId == null })
                service.instead = { null }
            }
        }
    }

    @Test fun `a book finished on another day stays where it is`() {
        stacked()
        service.books = service.books.map { it.copy(status = "finished", percent = 100.0, finishedOn = "2026-01-01") }
        opened {
            actions.finishEarlier(shown("s1"), "2026-02-01")
            assertEquals("t1", shown("s1").stackId)
        }
    }

    // Your own order

    private fun three() = opened {}.also {
        service.books = listOf("a", "b", "c").mapIndexed { i, id -> row("Book $id", "want_to_read", id = id).copy(libraryPlace = i + 1, readPlace = 9) }
    }
    private fun places() = shelf.books.value!!.sortedBy { it.libraryPlace }.joinToString("") { it.id }

    @Test fun `your order shows at once, and goes back when it didn't save`() {
        three()
        opened {
            shelf.refresh()
            val answer = CompletableDeferred<Unit>()
            service.before = {
                if (it.startsWith("orderLibrary")) {
                    answer.await()
                    throw broken
                }
            }
            val saving = async { actions.arrange(listOf("c", "a", "b")) }
            until { places() == "cab" }
            assertEquals("the same once more", Outcome.Busy, actions.arrange(listOf("c", "a", "b")))
            answer.complete(Unit)
            assertEquals(Outcome.Failed(BookActions.DIDNT_SAVE), saving.await())
            assertEquals("abc", places())
        }
    }

    @Test fun `the last order stands, also when the one before it fails`() {
        three()
        opened {
            shelf.refresh()
            val answer = CompletableDeferred<Unit>()
            service.before = {
                if (it == "orderLibrary c,a,b") {
                    answer.await()
                    throw broken
                }
            }
            val first = async { actions.arrange(listOf("c", "a", "b")) }
            until { places() == "cab" }
            val second = async { actions.arrange(listOf("c", "b", "a")) }
            until { places() == "cba" }
            answer.complete(Unit)
            assertEquals(Outcome.Failed(BookActions.DIDNT_SAVE), first.await())
            assertEquals("cba", places())
            assertEquals(Outcome.Saved, second.await())
            assertEquals("cba", places())
            assertEquals(listOf(1, 2, 3), listOf("c", "b", "a").map { id -> service.books.first { it.id == id }.libraryPlace })
        }
    }

    @Test fun `back to the order that's still being saved, it's the last that stands`() {
        three()
        opened {
            shelf.refresh()
            val answer = CompletableDeferred<Unit>()
            service.before = { if (it.startsWith("orderLibrary")) answer.await() }
            val moves = listOf("cab", "cba", "cab").map { order ->
                async { actions.arrange(order.map(Char::toString)) }.also { until { places() == order } }
            }
            assertEquals("the same once more", Outcome.Busy, actions.arrange(listOf("c", "a", "b")))
            answer.complete(Unit)
            assertEquals(List(3) { Outcome.Saved }, moves.map { it.await() })
            assertEquals("cab", places())
            assertEquals(listOf("orderLibrary c,a,b", "orderLibrary c,b,a", "orderLibrary c,a,b"), asked("order"))
        }
    }

    @Test fun `a lost answer is looked for before anything is said`() {
        three()
        opened {
            shelf.refresh()
            service.after = { if (it.startsWith("orderLibrary")) throw lost }
            assertEquals(Outcome.Saved, actions.arrange(listOf("b", "a", "c")))
            assertEquals("bac", places())
            service.after = {}
            fails("orderLibrary", lost)
            assertEquals(Outcome.Failed(BookActions.OFFLINE), actions.arrange(listOf("a", "b", "c")))
            assertEquals("bac", places())
        }
    }

    @Test fun `all of Read has an order of its own`() {
        three()
        opened {
            shelf.refresh()
            assertEquals(Outcome.Saved, actions.arrange(listOf("c", "a", "b"), read = true))
            assertEquals(listOf("orderRead c,a,b"), asked("order"))
            assertEquals("abc", places())
            assertEquals(listOf(2, 3, 1), shelf.books.value!!.map { it.readPlace })
        }
    }

    @Test fun `a book brought to the front of Reading now is Home's main book`() {
        val old = "2026-01-01T00:00:00+00:00"
        service.books = listOf("a", "b", "c").mapIndexed { i, id -> row("Book $id", id = id).copy(libraryPlace = if (id == "c") 0 else i + 1, lastActiveAt = old) }
        opened {
            actions.arrange(listOf("c", "b", "a"))
            assertTrue("it was first already, for one without a place comes first", shelf.books.value!!.all { it.lastActiveAt == old })
            actions.arrange(listOf("b", "c", "a"))
            assertEquals("b", shelf.books.value!!.reading().first().id)
            assertEquals(old, shown("c").lastActiveAt)
        }
    }

    @Test fun `neither one in a stack nor one you don't read is`() {
        val old = "2026-01-01T00:00:00+00:00"
        service.books = listOf(row("A", id = "a"), row("B", id = "b").copy(stackId = "t"), row("C", id = "c").copy(stackId = "t"), row("D", "want_to_read", id = "d"), row("E", "want_to_read", id = "e")).mapIndexed { i, it -> it.copy(libraryPlace = i + 1, lastActiveAt = old) }
        opened {
            actions.arrange(listOf("b", "a", "c"))
            actions.arrange(listOf("e", "d"))
            assertTrue(shelf.books.value!!.all { it.lastActiveAt == old })
        }
    }

    // Counting

    @Test fun `a log counts once it's saved, by the page it was made on`() = opened {
        fails("saveLog", broken)
        val log = NewLog("ebook", 50.0)
        actions.log(shown(), log, mode = ProgressMode.Percent)
        assertEquals(emptyList<String>(), counted.signals)
        service.before = { if (it.startsWith("saveLog")) counted.screen = Screen.Stats }
        actions.log(shown(), log, mode = ProgressMode.Percent)
        assertEquals(listOf("Progress.logged · ebook · percent · home · false"), counted.signals)
        counted.screen = Screen.Book
        actions.log(shown(), NewLog("physical", 100.0, page = 272), mode = ProgressMode.Page)
        assertEquals("Progress.logged · physical · page · book page · true", counted.signals.last())
    }

    @Test fun `one from the timer or a screenshot says so`() = opened {
        actions.log(shown(), NewLog("audiobook", 50.0), ends = true, mode = ProgressMode.Left)
        assertEquals("Progress.logged · audiobook · left · timer · false", counted.signals.last())
        actions.log(shown(), NewLog("audiobook", 60.0), ends = true, mode = ProgressMode.Left, pictured = true)
        assertEquals("Progress.logged · audiobook · left · screenshot · false", counted.signals.last())
    }

    @Test fun `finishing with one tap counts, and moving or a day from before doesn't`() = opened {
        actions.setStatus(shown(), "want_to_read")
        actions.finishEarlier(shown("c2"), "2020-05-01")
        assertEquals(emptyList<String>(), counted.signals)
        actions.finishToday(shown(), format = Format.Ebook)
        assertEquals(listOf("Progress.logged · ebook · finished · home · true"), counted.signals)
    }
}
