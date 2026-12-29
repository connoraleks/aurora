package live.bookworms.app.library

import androidx.lifecycle.ViewModel
import androidx.lifecycle.viewModelScope
import java.time.LocalDate
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.async
import kotlinx.coroutines.launch
import kotlinx.coroutines.sync.Mutex
import kotlinx.coroutines.sync.withLock
import kotlinx.serialization.json.JsonElement
import live.bookworms.app.data.AudibleEdition
import live.bookworms.app.data.Backend
import live.bookworms.app.data.BackendError
import live.bookworms.app.data.ChapterKind
import live.bookworms.app.data.CopyChange
import live.bookworms.app.data.LogEvent
import live.bookworms.app.data.NewLog
import live.bookworms.app.data.ShelfRow
import live.bookworms.rules.Bookcase
import live.bookworms.rules.Comics
import live.bookworms.rules.Days
import live.bookworms.rules.FinishMoment
import live.bookworms.rules.Format
import live.bookworms.rules.Percent

/** How a change to a book ended. */
sealed interface Outcome {
    data object Saved : Outcome

    /** [words] are for the reader. What was shown is as it was before. */
    data class Failed(val words: String) : Outcome

    /** The same is being saved already, so this did nothing. */
    data object Busy : Outcome
}

/**
 * What came of [work], which goes on when the page that asked for it goes away. If it fails then,
 * [notes] say so, because that page can't.
 */
internal suspend fun CoroutineScope.outlasting(notes: Notes?, work: suspend () -> Outcome): Outcome {
    val going = async { work() }
    try {
        return going.await()
    } catch (left: CancellationException) {
        if (notes != null) launch { (going.await() as? Outcome.Failed)?.let { notes.show(it.words) } }
        throw left
    }
}

/**
 * The only thing that changes the books you have; [Adding] brings in new ones. What you pick shows at once and goes back when it didn't
 * save. Changes to one book are saved one after the other, in the order you made them. When an
 * answer gets lost, the database is asked what it has before anything is said or written again.
 *
 * A change goes on when the page that asked for it goes away, and ends when you sign out.
 */
class BookActions(
    private val backend: Backend,
    private val shelf: ShelfModel,
    /** Where it tells what it did, for the screen to show. */
    val notes: Notes,
    /** What you chose to see when you finish a book. */
    private val style: () -> FinishMoment = { FinishMoment.Stamp },
    /** A log took the reading timer's time with it. */
    private val timed: (shelfId: String) -> Unit = {},
    private val today: () -> String = { LocalDate.now().toString() },
) : ViewModel() {
    private val saving = mutableListOf<String>()
    private val turns = HashMap<String, Mutex>()

    /** A log whose answer got lost, and when its book had last changed before it. */
    private class Unsure(val log: NewLog, val since: String)

    private val unsure = HashMap<String, Unsure>()
    private val removed = mutableSetOf<String>()

    /** An open book's copy is gone. Said unless you took it out yourself. */
    fun tellGone(shelfId: String) {
        if (shelfId !in removed) notes.show(GONE)
    }

    // Moving a book

    /** [words] are told instead of the usual ones. */
    suspend fun setStatus(row: ShelfRow, status: String, words: String? = null): Outcome {
        var point: JsonElement? = null
        // Picked again meanwhile: the last pick is the one to tell.
        val told = { if (shelf.waiting(row.id) > 0) again() else moved(row, status, point, words) }
        return change(row, "status $status", { it.copy(status = status) }, told) {
            point = pointBefore(row)
            save(row, { DIDNT_SAVE.unlessOffline(it) }, done = { it.status == status }) { backend.setStatus(row.id, status) }
        }
    }

    /**
     * Finished just now: the last stretch counts as read today. How you read the book stays as it
     * is, or unknown, unless you picked [format] on the way. [ends] the reading timer, as in [log].
     */
    suspend fun finishToday(row: ShelfRow, note: String? = null, minutes: Int? = null, format: Format? = null, ends: Boolean = false): Outcome =
        log(row, NewLog(format?.key ?: row.format ?: Format.Physical.key, 100.0, note = note, minutes = minutes, copy = format?.let { NewLog.Copy() }), ends)

    /** Read before, on [day] (YYYY-MM-DD) or on one you don't remember. Also changes the day of a finished book. */
    suspend fun finishEarlier(row: ShelfRow, day: String?, words: String? = null): Outcome = change(row, "earlier") {
        val point = if (row.status == FINISHED) null else pointBefore(row)
        val finished = { it: ShelfRow -> it.copy(status = FINISHED, percent = 100.0, finishedOn = day) }
        save(row, { "Couldn't save. ${reason(it)}" }, done = { it.status == FINISHED && it.finishedOn == day }) { backend.finishEarlier(row.id, day) }.then {
            shelf.changed(row.id, finished)
            // Another day for a finished book is no news.
            if (row.status == FINISHED) again() else moved(row, FINISHED, point, words)
            if (day == today()) celebrate(row)
        }
    }

    // Logging

    /** With [ends] the log was filled in from the reading timer, which is over once it's saved. */
    suspend fun log(row: ShelfRow, log: NewLog, ends: Boolean = false): Outcome = change(row, "log", told = { if (ends) timed(row.id) }) {
        val before = unsure[row.id]
        if (before != null) {
            val there = try {
                arrived(row.id, before)
            } catch (e: BackendError) {
                return@change Outcome.Failed("Couldn't save. ${reason(e)}")
            }
            unsure -= row.id
            if (there && before.log == log) return@change logged(row, log, point = null)
        }
        val finishes = log.percent >= 100 && row.status != FINISHED
        val point = if (finishes) pointBefore(row) else null
        try {
            backend.saveLog(row.id, log)
        } catch (e: BackendError) {
            if (e.code == BackendError.GONE) return@change lostBook()
            if (!e.isUnsure) return@change Outcome.Failed("Couldn't save. ${reason(e)}")
            val lost = Unsure(log, row.updatedAt)
            val there = try {
                arrived(row.id, lost)
            } catch (_: BackendError) {
                false
            }
            if (!there) {
                // It may still be on its way, so the next try looks once more.
                unsure[row.id] = lost
                return@change Outcome.Failed("Couldn't save. ${reason(e)}")
            }
        }
        logged(row, log, point)
    }

    /** Whether a log is in the database after all: the same words and numbers, written after the book last changed. */
    private suspend fun arrived(id: String, lost: Unsure): Boolean = backend.log(id).any { it.says(lost.log) && Days.instant(it.createdAt) > Days.instant(lost.since) }

    private fun LogEvent.says(log: NewLog) = format == log.format && percent == Percent.clamp(log.percent) && page == log.page &&
        positionSeconds == log.positionSeconds && minutes == log.minutes && note.orEmpty().trim() == log.note.orEmpty().trim().take(1000).trim()

    private fun logged(row: ShelfRow, log: NewLog, point: JsonElement?): Outcome {
        val finishes = log.percent >= 100 && row.status != FINISHED
        shelf.changed(row.id) {
            it.copy(
                percent = Percent.clamp(log.percent),
                status = if (log.percent >= 100) FINISHED else "reading",
                finishedOn = if (finishes) today() else it.finishedOn,
                format = if (log.copy != null) log.format else it.format,
                totalPages = log.copy?.totalPages ?: it.totalPages,
                totalSeconds = log.copy?.totalSeconds ?: it.totalSeconds,
            )
        }
        if (finishes) {
            moved(row, FINISHED, point)
            celebrate(row)
        } else {
            again()
        }
        return Outcome.Saved
    }

    suspend fun deleteLog(row: ShelfRow, id: Long): Outcome = change(row, "entry $id") {
        // Taking it off twice is the same as once, so a lost answer is simply tried again.
        save(row, { DIDNT_SAVE.unlessOffline(it) }, done = { false }) { backend.deleteLog(id) }.then { again() }
    }

    // Your copy

    suspend fun rate(row: ShelfRow, stars: Int?): Outcome = saveCopy(row, "rate $stars", listOf(CopyChange.Rating(stars))) { "Couldn't save your rating. Try again." }

    suspend fun saveReview(row: ShelfRow, review: CopyChange.Review): Outcome = saveCopy(row, "review", listOf(review)) { "Couldn't save your review. ${reason(it)}" }

    suspend fun removeReview(row: ShelfRow): Outcome = saveCopy(row, "review", listOf(CopyChange.Review.None)) { "Couldn't remove your review. ${reason(it)}" }

    suspend fun setSpoilerShield(row: ShelfRow, on: Boolean): Outcome = saveCopy(row, "shield $on", listOf(CopyChange.SpoilerShield(on))) { DIDNT_SAVE.unlessOffline(it) }

    private suspend fun saveCopy(row: ShelfRow, name: String, changes: List<CopyChange>, words: (BackendError) -> String): Outcome {
        val shown = { it: ShelfRow -> changes.fold(it) { copy, change -> change.on(copy) } }
        return change(row, name, shown) { save(row, words, done = { it == shown(it) }) { backend.saveCopy(row.id, changes) } }
    }

    /** [kind] is null when the kind of comic didn't change. Everybody shares that one, so it goes first. */
    suspend fun saveDetails(row: ShelfRow, changes: List<CopyChange>, kind: String?): Outcome = change(row, "details") {
        val words = { e: BackendError -> "Couldn't save that. ${reason(e)}" }
        if (kind != null) {
            val saved = save(row, { if (it.isOffline) words(it) else KIND_TAKEN }, done = { it.book.comicKind == kind }) { backend.setComicKind(row.bookId, kind) }
            if (saved != Outcome.Saved) return@change saved
        }
        val shown = { it: ShelfRow -> changes.fold(it) { copy, change -> change.on(copy) } }
        val saved = if (changes.isEmpty()) Outcome.Saved else save(row, words, done = { it == shown(it) }) { backend.saveCopy(row.id, changes) }
        saved.then {
            shelf.changed(row.id) { shown(it).let { copy -> if (kind == null) copy else copy.copy(book = copy.book.copy(comicKind = kind)) } }
            again()
        }
    }

    suspend fun setPrivate(row: ShelfRow, on: Boolean): Outcome = change(row, "private") {
        shelf.showPrivate(row.id, on)
        val words = if (on) "Couldn't make this book private. It's still shared. Try again." else "Couldn't share this book again. It's still private. Try again."
        val outcome = try {
            backend.setPrivate(row.id, on)
            shelf.privateSaved(row.id, on)
            Outcome.Saved
        } catch (e: BackendError) {
            // Who sees a book is never guessed.
            when (if (e.isUnsure) shelf.askPrivate(row.id) else !on) {
                on -> Outcome.Saved
                !on -> Outcome.Failed(words)
                else -> Outcome.Failed("Couldn't check whether this book is private. Look again once you're online.")
            }
        } finally {
            shelf.privateShown(row.id)
        }
        again()
        outcome
    }

    suspend fun remove(row: ShelfRow): Outcome = change(row, "remove") {
        removed += row.id
        try {
            backend.removeCopy(row.id)
        } catch (e: BackendError) {
            if (!e.isUnsure || !shelf.refresh() || shelf.row(row.id) != null) {
                removed -= row.id
                return@change Outcome.Failed("The book wasn't removed. Try again.")
            }
        }
        shelf.gone(row.id)
        Outcome.Saved
    }

    // How they're all made

    /** One change to a book, when its turn comes. [shown] shows meanwhile, and [told] is for after it's saved. */
    private suspend fun change(row: ShelfRow, name: String, shown: ((ShelfRow) -> ShelfRow)? = null, told: () -> Unit = {}, work: suspend () -> Outcome): Outcome {
        val key = "${row.id} $name"
        // Stars you changed your mind about may come back to what's still being saved.
        val again = shown == null || shelf.row(row.id)?.let { it == shown(it) } == true
        if (key in saving && again) return Outcome.Busy
        saving += key
        return viewModelScope.outlasting(notes) {
            val pending = shown?.let { shelf.show(row.id, it) }
            try {
                turns.getOrPut(row.id) { Mutex() }.withLock {
                    work().then {
                        pending?.let(shelf::keep)
                        told()
                    }
                }
            } finally {
                pending?.let(shelf::drop)
                saving -= key
            }
        }
    }

    /** Asks the database. When the answer gets lost, what it has now decides: [done] looks at the copy. */
    private suspend fun save(row: ShelfRow, words: (BackendError) -> String, done: (ShelfRow) -> Boolean, ask: suspend () -> Unit): Outcome {
        try {
            ask()
        } catch (e: BackendError) {
            if (e.code == BackendError.GONE) return lostBook()
            if (!e.isUnsure || !shelf.refresh() || shelf.saved(row.id)?.let(done) != true) return Outcome.Failed(words(e))
        }
        return Outcome.Saved
    }

    private inline fun Outcome.then(work: () -> Unit): Outcome = also { if (it == Outcome.Saved) work() }

    private fun lostBook(): Outcome {
        again()
        return Outcome.Failed(GONE)
    }

    /** The database sets more than was asked for: dates, places, how long you'll take. */
    private fun again() {
        viewModelScope.launch { shelf.refresh() }
    }

    // A book's chapters, which its readers share

    fun chapterChanges(bookId: String) = shelf.chapterChanges(bookId)

    /** Audible's editions for some words, or a link to one. */
    suspend fun findAudible(bookId: String, words: String): List<AudibleEdition> = backend.findAudible(bookId, words)

    /** Keeps an edition's chapter times with the book. */
    suspend fun useAudible(bookId: String, asin: String): Outcome = chapters(bookId, { "Audible has no chapter times for that edition. Try another, or type them in.".unlessOffline(it) }) {
        backend.useAudible(bookId, asin)
    }

    /** Keeps a typed list, or clears it. [count] is told how many chapters it has. */
    suspend fun saveChapters(bookId: String, kind: ChapterKind, lines: String, pages: Int?, length: String?, count: (Int) -> Unit): Outcome =
        chapters(bookId, { it.forReader ?: "Couldn't save the chapters. Try again.".unlessOffline(it) }) { count(backend.saveChapters(bookId, kind, lines, pages, length)) }

    private suspend fun chapters(bookId: String, words: (BackendError) -> String, ask: suspend () -> Unit): Outcome = viewModelScope.outlasting(notes) {
        try {
            ask()
            shelf.chaptersChanged(bookId)
            Outcome.Saved
        } catch (e: BackendError) {
            Outcome.Failed(words(e))
        }
    }

    // Undo and the finish moment

    /** Null when it can't be had: the move goes ahead, without an Undo. */
    private suspend fun pointBefore(row: ShelfRow): JsonElement? = try {
        backend.undoPoint(row.id)
    } catch (_: BackendError) {
        null
    }

    private fun moved(row: ShelfRow, status: String, point: JsonElement?, words: String? = null) {
        again()
        notes.show(words ?: if (status == FINISHED) "Finished. Nice one!" else "Moved to ${Bookcase.title(status)}", undo = point?.let { { takeBack(row, it) } })
    }

    private fun takeBack(row: ShelfRow, point: JsonElement) {
        viewModelScope.launch {
            val outcome = change(row, "undo") { save(row, { DIDNT_SAVE.unlessOffline(it) }, done = { it.status == row.status }) { backend.undo(row.id, point) } }
            shelf.refresh()
            shelf.tookBack()
            if (outcome is Outcome.Failed) notes.show(outcome.words)
        }
    }

    private fun celebrate(row: ShelfRow) {
        val day = today()
        if (style().plays(row.status, FINISHED, day, day, issue = row.book.comicKind == Comics.ISSUE)) notes.play(style(), day)
    }

    companion object {
        private const val FINISHED = "finished"
        const val DIDNT_SAVE = "That didn't save. Try again."
        private const val GONE = "This book isn't in your library anymore."
        const val OFFLINE = "You're offline. Check your connection and try again."
        const val OUR_END = "Something went wrong on our end. Try again in a moment."
        private const val KIND_TAKEN = "Someone already set what kind of book this is."

        /** Why something failed, after a sentence that says what did. */
        fun reason(error: BackendError): String = if (error.isOffline) OFFLINE else OUR_END

        private fun String.unlessOffline(error: BackendError) = if (error.isOffline) OFFLINE else this
    }
}
