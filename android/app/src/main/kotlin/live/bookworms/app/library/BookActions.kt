package live.bookworms.app.library

import androidx.lifecycle.ViewModel
import androidx.lifecycle.viewModelScope
import java.time.Instant
import java.time.LocalDate
import kotlin.time.Duration.Companion.minutes
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.async
import kotlinx.coroutines.launch
import kotlinx.coroutines.sync.Mutex
import kotlinx.coroutines.sync.withLock
import kotlinx.coroutines.withTimeoutOrNull
import kotlinx.serialization.json.JsonElement
import live.bookworms.app.data.AudibleEdition
import live.bookworms.app.data.Backend
import live.bookworms.app.data.BackendError
import live.bookworms.app.data.ChapterKind
import live.bookworms.app.data.CopyChange
import live.bookworms.app.data.CoverOption
import live.bookworms.app.data.LogEvent
import live.bookworms.app.data.Moves
import live.bookworms.app.data.NewLog
import live.bookworms.app.data.ShelfRow
import live.bookworms.app.usage.Counts
import live.bookworms.app.usage.NoCounts
import live.bookworms.rules.Bookcase
import live.bookworms.rules.Comics
import live.bookworms.rules.Days
import live.bookworms.rules.FinishMoment
import live.bookworms.rules.Format
import live.bookworms.rules.Percent
import live.bookworms.rules.ProgressMode
import live.bookworms.rules.ProgressVia
import live.bookworms.rules.Signal
import live.bookworms.rules.Words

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
 * [notes] say so, because that page can't. They pass on that something was saved, too.
 */
internal suspend fun CoroutineScope.outlasting(notes: Notes?, work: suspend () -> Outcome): Outcome {
    val going = async { work().also { if (it == Outcome.Saved) notes?.saved() } }
    try {
        return going.await()
    } catch (left: CancellationException) {
        if (notes != null) launch { (going.await() as? Outcome.Failed)?.let { notes.show(it.words) } }
        throw left
    }
}

/** What's the same done twice is done once more when nobody knows whether it was done. */
internal suspend fun twice(work: suspend () -> Unit) = try {
    work()
} catch (e: BackendError) {
    if (!e.isUnsure) throw e
    work()
}

/** What to say when something failed: these words, or that you're offline. */
internal fun String.unlessOffline(error: BackendError) = if (error.isOffline) BookActions.OFFLINE else this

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
    private val counts: Counts = NoCounts,
    private val today: () -> String = { LocalDate.now().toString() },
) : ViewModel() {
    private val saving = mutableListOf<String>()
    private val turns = HashMap<String, Mutex>()

    /** Held from sending a picture of yours until a book shows it, so that it isn't tidied away before. */
    private val pictures = Mutex()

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
        return change(row, "status $status", { it.on(status) }, told) {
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
        // Another day for a finished book is no news, unless there are words for it.
        val quiet = row.status == FINISHED && words == null
        val point = if (quiet) null else pointBefore(row)
        val finished = { it: ShelfRow -> it.on(FINISHED).copy(percent = 100.0, finishedOn = day) }
        save(row, { "Couldn't save. ${reason(it)}" }, done = { it.status == FINISHED && it.finishedOn == day }) { backend.finishEarlier(row.id, day) }.then {
            shelf.changed(row.id, finished)
            if (quiet) again() else moved(row, FINISHED, point, words)
            if (day == today()) celebrate(row)
        }
    }

    // Logging

    /**
     * With [ends] the log was filled in from the reading timer, which is over once it's saved. It's
     * counted by [mode], how you said where you are, and [pictured] if a screenshot said it.
     */
    suspend fun log(row: ShelfRow, log: NewLog, ends: Boolean = false, mode: ProgressMode = ProgressMode.Finished, pictured: Boolean = false): Outcome {
        val via = if (pictured) ProgressVia.Screenshot else if (ends) ProgressVia.Timer else ProgressVia.from(counts.screen)
        return change(row, "log", told = {
            if (ends) timed(row.id)
            counts.count(Signal.progressLogged(log.format, mode, via, finished = log.percent >= 100))
        }) { saveLog(row, log) }
    }

    private suspend fun saveLog(row: ShelfRow, log: NewLog): Outcome {
        val before = unsure[row.id]
        if (before != null) {
            val there = try {
                arrived(row.id, before)
            } catch (e: BackendError) {
                return Outcome.Failed("Couldn't save. ${reason(e)}")
            }
            unsure -= row.id
            if (there && before.log == log) return logged(row, log, point = null)
        }
        val finishes = log.percent >= 100 && row.status != FINISHED
        val point = if (finishes) pointBefore(row) else null
        try {
            backend.saveLog(row.id, log)
        } catch (e: BackendError) {
            if (e.code == BackendError.GONE) return lostBook()
            if (!e.isUnsure) return Outcome.Failed("Couldn't save. ${reason(e)}")
            val lost = Unsure(log, row.updatedAt)
            val there = try {
                arrived(row.id, lost)
            } catch (_: BackendError) {
                false
            }
            if (!there) {
                // It may still be on its way, so the next try looks once more.
                unsure[row.id] = lost
                return Outcome.Failed("Couldn't save. ${reason(e)}")
            }
        }
        return logged(row, log, point)
    }

    /** Whether a log is in the database after all: the same words and numbers, written after the book last changed. */
    private suspend fun arrived(id: String, lost: Unsure): Boolean = backend.log(id).any { it.says(lost.log) && Days.instant(it.createdAt) > Days.instant(lost.since) }

    private fun LogEvent.says(log: NewLog) = format == log.format && percent == Percent.clamp(log.percent) && page == log.page &&
        positionSeconds == log.positionSeconds && minutes == log.minutes && note.orEmpty().trim() == log.note.orEmpty().trim().take(1000).trim()

    private fun logged(row: ShelfRow, log: NewLog, point: JsonElement?): Outcome {
        val finishes = log.percent >= 100 && row.status != FINISHED
        shelf.changed(row.id) {
            it.on(if (log.percent >= 100) FINISHED else "reading").copy(
                percent = Percent.clamp(log.percent),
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

    suspend fun rate(row: ShelfRow, stars: Int?): Outcome = saveCopy(row, "rate $stars", listOf(CopyChange.Rating(stars))) { "Couldn't save your rating. Try again." }.then { again() }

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

    /** What your copy shows, or null for the book's own cover. */
    suspend fun chooseCover(row: ShelfRow, coverUrl: String?): Outcome = showCover(row, coverUrl) { "Couldn't change the cover. Try again.".unlessOffline(it) }

    /** Every edition's cover for a book, best first. */
    suspend fun coverOptions(bookId: String): List<CoverOption> = backend.coverOptions(bookId)

    /**
     * Keeps a picture of yours and shows it as your copy's cover. [open] may have to fetch it from an
     * album first, for a minute at most; null when it can't. [kept] gets its address before it shows.
     */
    suspend fun uploadCover(row: ShelfRow, open: suspend () -> ByteArray?, kept: (address: String) -> Unit = {}): Outcome {
        val key = "${row.id} upload"
        if (key in saving) return Outcome.Busy
        saving += key
        return viewModelScope.outlasting(notes) {
            val words = { e: BackendError -> "Couldn't upload that picture. Try again.".unlessOffline(e) }
            try {
                // On its own, because an album that hangs can't be told to stop.
                val opening = viewModelScope.async { open() }
                val jpeg = try {
                    withTimeoutOrNull(1.minutes) { opening.await() }
                } finally {
                    opening.cancel()
                } ?: return@outlasting Outcome.Failed("Couldn't read that picture. Try another one.")
                pictures.withLock {
                    val address = try {
                        backend.uploadCover(row.bookId, jpeg)
                    } catch (e: BackendError) {
                        // It may have got there all the same.
                        if (e.isUnsure) tidyCovers()
                        return@withLock Outcome.Failed(words(e))
                    }
                    kept(address)
                    var unsure = false
                    val shown = showCover(row, address) { unsure = it.isUnsure; words(it) }
                    // One that may still turn out to be chosen stays.
                    if (shown != Outcome.Saved && !unsure) tidyCovers()
                    shown
                }
            } finally {
                saving -= key
            }
        }
    }

    private suspend fun showCover(row: ShelfRow, coverUrl: String?, words: (BackendError) -> String): Outcome =
        change(row, "cover $coverUrl", { it.copy(ownCoverUrl = coverUrl) }, told = {
            again()
            tidyCovers()
        }) { save(row, words, done = { it.ownCoverUrl == coverUrl }) { backend.chooseCover(row.bookId, coverUrl) } }

    /** A picture of yours that no book shows is of no use. One left behind bothers nobody. */
    private fun tidyCovers() {
        viewModelScope.launch {
            pictures.withLock {
                try {
                    backend.tidyCovers()
                } catch (_: BackendError) {
                }
            }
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
        again()
        Outcome.Saved
    }

    // Several books at once

    /** Those that stand there already stay as they are. Read is read before, on a day you don't remember. */
    suspend fun moveAll(rows: List<ShelfRow>, status: String): Outcome {
        val moving = rows.filter { it.status != status }
        val shelfName = Bookcase.title(status)
        if (moving.isEmpty()) {
            notes.show("Already on $shelfName.")
            return Outcome.Saved
        }
        // A day comes with Read, so that one shows once it's saved.
        val shown = { it: ShelfRow -> it.on(status) }.takeIf { status != FINISHED }
        return several(moving, shown) {
            val ids = moving.map { it.id }
            val (done, failed) = try {
                backend.moveBooks(ids, status)
            } catch (e: BackendError) {
                Moves(emptyList(), e)
            }
            val moved = if (failed?.isUnsure == true && shelf.refresh()) ids.filter { shelf.saved(it)?.status == status } else done.map { it.id }
            shelf.changed(moved.toSet()) {
                if (status == FINISHED) it.on(status).copy(percent = 100.0, finishedOn = null) else it.on(status)
            }
            again()
            if (moved.isNotEmpty()) {
                // Only when all of them can go back.
                val undo = { takeBackAll(moving) { backend.undoMoves(done) } }.takeIf { moved.size == done.size }
                notes.show("Moved ${Words.counted(moved.size, "book")} to $shelfName", undo)
            }
            if (failed == null) Outcome.Saved else notAll(moving.size, moving.size - moved.size, "didn't move", failed)
        }
    }

    /** How they were read, or null for not known. */
    suspend fun setFormats(rows: List<ShelfRow>, format: Format?): Outcome {
        val key = format?.key
        return several(rows, { it.copy(format = key) }) {
            val ids = rows.map { it.id }
            var saved = true
            val failed = try {
                backend.setFormat(ids, key)
                null
            } catch (e: BackendError) {
                saved = false
                e
            }
            if (saved) shelf.changed(ids.toSet()) { it.copy(format = key) }
            // Some may have been removed on another device, and of many only a part may be saved.
            val fresh = shelf.refresh()
            if (failed != null && !(fresh && ids.all { id -> shelf.saved(id).let { it == null || it.format == key } })) return@several Outcome.Failed(DIDNT_SAVE.unlessOffline(failed))
            val count = Words.counted(if (fresh) ids.count { shelf.saved(it) != null } else ids.size, "book")
            notes.show(if (format == null) "Took the format off $count" else "Set $count to ${format.label}") {
                takeBackAll(rows) { for ((was, those) in rows.groupBy({ it.format }, { it.id })) backend.setFormat(those, was) }
            }
            Outcome.Saved
        }
    }

    suspend fun removeAll(rows: List<ShelfRow>): Outcome = several(rows) {
        val ids = rows.map { it.id }
        removed += ids
        val failed = try {
            backend.removeCopies(ids)
            null
        } catch (e: BackendError) {
            e
        }
        // Of many, a part may be gone.
        val left = if (failed == null) emptyList() else if (shelf.refresh()) ids.filter { shelf.saved(it) != null } else ids
        removed -= left.toSet()
        shelf.gone(ids.toSet() - left.toSet())
        if (failed == null) again()
        if (failed != null && left.isNotEmpty()) return@several notAll(ids.size, left.size, "weren't removed", failed)
        notes.show("Removed ${Words.counted(ids.size, "book")}")
        Outcome.Saved
    }

    /** "2 of 3 books didn't move. Try again." */
    private fun notAll(all: Int, left: Int, what: String, error: BackendError): Outcome = when {
        left == 0 -> Outcome.Saved
        left < all -> Outcome.Failed("${Words.formatCount(left)} of ${Words.counted(all, "book")} $what. ${if (error.isOffline) OFFLINE else "Try again."}")
        else -> Outcome.Failed("The books $what. Try again.".unlessOffline(error))
    }

    /**
     * Your own order: [shelfIds] are all the books of a section. [read] is the one shelf with all of
     * Read, whose order is kept apart. Every order says where all of them stand, so the last one stands.
     */
    suspend fun arrange(shelfIds: List<String>, read: Boolean = false): Outcome {
        val key = "arrange $read ${shelfIds.joinToString()}"
        val place = shelfIds.withIndex().associate { (i, id) -> id to i + 1 }
        // One that comes back to an order still being saved, after another, is a change of its own.
        val again = shelf.books.value.orEmpty().all { row -> place[row.id].let { it == null || it == if (read) row.readPlace else row.libraryPlace } }
        if (key in saving && again) return Outcome.Busy
        // What's brought to the front of Reading now is Home's main book, as at the database.
        val before = shelf.books.value.orEmpty().filter { it.id in place }.sortedByDescending { it.updatedAt }.minByOrNull { it.libraryPlace }?.id
        val front = shelfIds.firstOrNull()?.takeIf { !read && it != before }
        val now = Instant.now().toString()
        saving += key
        return viewModelScope.outlasting(notes) {
            val pending = shelf.show(place.keys) { row ->
                when {
                    read -> row.copy(readPlace = place.getValue(row.id))
                    row.id == front && row.status == "reading" && row.stackId == null -> row.copy(libraryPlace = place.getValue(row.id), lastActiveAt = now)
                    else -> row.copy(libraryPlace = place.getValue(row.id))
                }
            }
            try {
                inTurn(place.keys) {
                    try {
                        if (read) backend.orderRead(shelfIds) else backend.orderLibrary(shelfIds)
                    } catch (e: BackendError) {
                        val arrived = e.isUnsure && shelf.refresh() && place.all { (id, at) -> shelf.saved(id).let { it == null || at == if (read) it.readPlace else it.libraryPlace } }
                        if (!arrived) return@inTurn Outcome.Failed(DIDNT_SAVE.unlessOffline(e))
                    }
                    Outcome.Saved.then { shelf.keep(pending) }
                }
            } finally {
                shelf.drop(pending)
                saving -= key
            }
        }
    }

    /** One change to all of [rows], once the changes to each that came before are saved. */
    private suspend fun several(rows: List<ShelfRow>, shown: ((ShelfRow) -> ShelfRow)? = null, work: suspend () -> Outcome): Outcome {
        if (SEVERAL in saving) return Outcome.Busy
        saving += SEVERAL
        val ids = rows.mapTo(HashSet()) { it.id }
        return viewModelScope.outlasting(notes) {
            val pending = shown?.let { shelf.show(ids, it) }
            try {
                inTurn(ids, work)
            } finally {
                pending?.let(shelf::drop)
                saving -= SEVERAL
            }
        }
    }

    /** Does [work] once the changes to these copies that came before are saved. */
    internal suspend fun <T> inTurn(ids: Set<String>, work: suspend () -> T): T {
        val held = mutableListOf<Mutex>()
        try {
            // Always in the same order, so that two never wait for each other.
            for (id in ids.sorted()) held += turns.getOrPut(id) { Mutex() }.also { it.lock() }
            return work()
        } finally {
            held.forEach { it.unlock() }
        }
    }

    /** Puts [rows] back as they were. */
    private fun takeBackAll(rows: List<ShelfRow>, ask: suspend () -> Unit) {
        viewModelScope.launch {
            val failed = inTurn(rows.mapTo(HashSet()) { it.id }) {
                try {
                    ask()
                    null
                } catch (e: BackendError) {
                    e
                }
            }
            val back = shelf.refresh() && rows.all { was -> shelf.saved(was.id).let { it == null || it.status == was.status && it.format == was.format } }
            shelf.tookBack()
            if (failed != null && !back) notes.show(DIDNT_SAVE.unlessOffline(failed))
        }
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
            val outcome = change(row, "undo") { save(row, { DIDNT_SAVE.unlessOffline(it) }, done = { it.status == row.status && it.finishedOn == row.finishedOn }) { backend.undo(row.id, point) } }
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

        /** What a change to several books is known by while it's saved. */
        private const val SEVERAL = "several"

        /** In the address of every cover picture readers bring themselves. */
        private const val PICTURES = "/storage/v1/object/public/covers/"
        const val DIDNT_SAVE = "That didn't save. Try again."
        const val GONE = "This book isn't in your library anymore."
        const val OFFLINE = "You're offline. Check your connection and try again."
        const val OUR_END = "Something went wrong on our end. Try again in a moment."
        private const val KIND_TAKEN = "Someone already set what kind of book this is."

        /** Why something failed, after a sentence that says what did. */
        fun reason(error: BackendError): String = if (error.isOffline) OFFLINE else OUR_END
    }
}
