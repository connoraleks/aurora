package live.bookworms.app.clubs

import androidx.lifecycle.ViewModel
import androidx.lifecycle.viewModelScope
import java.time.LocalDate
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import live.bookworms.app.data.Club
import live.bookworms.app.data.ClubBook
import live.bookworms.app.data.ClubBooksBackend
import live.bookworms.app.data.PastBook
import live.bookworms.app.friends.found
import live.bookworms.app.library.BookActions
import live.bookworms.app.library.Notes
import live.bookworms.app.library.Old
import live.bookworms.app.library.Outcome
import live.bookworms.app.library.outlasting
import live.bookworms.rules.ReadWhen
import live.bookworms.rules.SpaceBook

/**
 * What a club reads, for who looks after it. Another admin may be at it at the same time: before one
 * book takes another's place the club is asked, and nothing is replaced that the question didn't name.
 */
class ClubReads(
    private val backend: ClubBooksBackend, private val clubs: ClubStore, val page: ClubModel, private val clubId: String, val notes: Notes, private val today: () -> String = { LocalDate.now().toString() },
) : ViewModel() {
    private val going = MutableStateFlow<String?>(null)

    /** What's being changed: a book's id in the club, or one in the library that isn't in it yet. One at a time. */
    val busy: StateFlow<String?> = going.asStateFlow()

    /** [over] is the id of the book that the question said it takes the place of, and [day] the one it's to be finished by. */
    suspend fun start(book: ClubBook, over: String?, day: String?): Outcome = one(book.id) {
        inPlaceOf(over, NOT_STARTED, { it.id == book.id }) { club ->
            if (club.has(book)) started(book, day) else Outcome.Failed(GONE)
        }
    }

    /** It's in the club then: what it reads [now], or up next. One that's there already moves. */
    suspend fun choose(book: SpaceBook, now: Boolean, over: String?): Outcome = one(book.id) {
        val known = page.page.value.club
        if (!now) {
            if (known?.current?.book?.id == book.id) return@one Outcome.Saved
            return@one change(NOT_SAVED, { club -> club.upNext.any { it.book.id == book.id } }, becomes = { it.next(book) }) { backend.chooseClubBook(clubId, book.id, now = false) }
        }
        if (known?.current?.let { it.book.id == book.id && it.id == over } == true) return@one Outcome.Saved
        inPlaceOf(over, NOT_SAVED, { it.book.id == book.id }) { club ->
            val there = (club.books + club.finished).find { it.book.id == book.id }
            // In one step when the club has it. A day that has passed isn't one to finish it by anymore.
            if (there != null) started(there, there.finishBy?.takeIf { it >= today() }, NOT_SAVED)
            else change(NOT_SAVED, { it.current?.book?.id == book.id }, becomes = { it }) { backend.chooseClubBook(clubId, book.id, now = true) }
        }
    }

    suspend fun finish(book: ClubBook): Outcome = one(book.id) {
        change("Couldn't mark it finished. Try again.", { club -> club.finished.any { it.id == book.id } }, book, { it.ends(book.id) }) { backend.finishClubBook(clubId, book.id) }
    }

    suspend fun drop(book: ClubBook): Outcome = one(book.id) {
        change("Couldn't remove that book. Try again.", { !it.has(book) }, book, { club -> club.copy(books = club.books.filter { it.id != book.id }) }) { backend.dropClubBook(clubId, book.id) }
    }

    suspend fun setDay(book: ClubBook, day: String?): Outcome = one(book.id) {
        change(
            if (day == null) "Couldn't remove the date. Try again." else "Couldn't save the date. Try again.", { club -> club.books.any { it.id == book.id && it.finishBy == day } }, book,
            { club -> club.copy(books = club.books.map { if (it.id == book.id) it.copy(finishBy = day) else it }) }, "Only the owner and admins can change the date.",
        ) { backend.setClubFinishDay(book.id, day) }
    }

    /** What it read before it came here, with when. One the club has in any edition stays as it is, which only the database can tell of every edition, so that's said afterwards. */
    suspend fun addPast(books: List<Pair<SpaceBook, ReadWhen>>): Outcome = one(PAST) {
        var had = 0
        page.saved(clubs, NOT_ADDED, { NOT_YOUR_SHELF }, { club -> books.all { (book) -> club.place(book.found) != null } }, { it }) {
            had = books.size - backend.addPastBooks(clubId, books.map { (book, read) -> PastBook(book.id, read) })
        }.also {
            if (it == Outcome.Saved && had > 0) notes.show(if (had == 1) "The club had one of these already. That one stays as it was." else "The club had $had of these already. Those stay as they were.")
        }
    }

    /** When it [read] one of its finished books, and whether that's its [favorite], of which there is one. Only what's new is sent. */
    suspend fun setShelfBook(book: ClubBook, read: ReadWhen, favorite: Boolean): Outcome = one(book.id) {
        shelf("Couldn't save that. Try again.", book, { club -> club.finished.any { it.id == book.id && it.read == read && it.favorite == favorite } }) {
            if (read != book.read) backend.setReadWhen(clubId, book.id, read)
            if (favorite != book.favorite) backend.setFavorite(book.id, favorite)
        }
    }

    /** Its discussion goes with it. */
    suspend fun takeOff(book: ClubBook): Outcome = one(book.id) {
        shelf("Couldn't take that book off. Try again.", book, { club -> club.finished.none { it.id == book.id } }) { backend.removeFinished(clubId, book.id) }
    }

    /** The club is asked again after it, which has all of it in order. */
    private suspend fun shelf(failed: String, book: ClubBook, done: (Club) -> Boolean, save: suspend () -> Unit): Outcome =
        page.saved(clubs, failed, { closed(it, book) ?: NOT_YOUR_SHELF }, done, { it }, save)

    /** Why [book] can't be changed on the shelf of the [club] as it is now, or null when it can. */
    fun closed(club: Club, book: ClubBook): String? = when {
        !club.role.isAdmin -> NOT_YOUR_SHELF
        club.finished.none { it.id == book.id } -> "That book isn't on the club's shelf anymore."
        else -> null
    }

    private suspend fun one(id: String, work: suspend () -> Outcome): Outcome {
        if (!going.compareAndSet(null, id)) return Outcome.Busy
        return viewModelScope.outlasting(notes) {
            try {
                work()
            } finally {
                going.value = null
            }
        }
    }

    /** The club as it is now, unless it reads another book than the one that [over] names, or can't say what it reads. [it]: the book that's to take its place. */
    private suspend fun inPlaceOf(over: String?, failed: String, it: (ClubBook) -> Boolean, work: suspend (Club) -> Outcome): Outcome {
        page.load()
        val known = page.page.value
        val club = known.club ?: return Outcome.Busy
        val current = club.current
        return when {
            known.old != null -> Outcome.Failed(if (known.old == Old.Offline) BookActions.OFFLINE else failed)
            !club.role.isAdmin -> Outcome.Failed(NOT_YOURS)
            current != null && it(current) -> Outcome.Failed("The club is reading ${current.book.title} already.")
            current != null && current.id != over -> Outcome.Failed("The club is reading ${current.book.title} now. Try again.")
            else -> work(club)
        }
    }

    private suspend fun started(book: ClubBook, day: String?, failed: String = NOT_STARTED) =
        change(failed, { it.current?.id == book.id }, book, { it.starts(book, day) }) { backend.startClubBook(book.id, day) }

    /** [book] is the one it's about, when the club has it. The database gives one answer for who may not change it and for what isn't there, or isn't so anymore. */
    private suspend fun change(failed: String, done: (Club) -> Boolean, book: ClubBook? = null, becomes: (Club) -> Club, refused: String = NOT_YOURS, save: suspend () -> Unit): Outcome = page.saved(clubs, failed, { club ->
        when {
            !club.role.isAdmin || book == null -> refused
            !club.has(book) -> GONE
            club.current?.id == book.id -> "The club is reading ${book.book.title} already."
            else -> refused
        }
    }, done, becomes, save)

    internal companion object {
        const val NOT_ADDED = "Couldn't add them. Try again."
        private const val NOT_YOUR_SHELF = "Only the owner and admins can change the club's shelf."

        /** Of several books at once. */
        private const val PAST = "past books"
        private const val NOT_STARTED = "Couldn't start that book. Try again."
        private const val NOT_SAVED = "Couldn't save that book. Try again."
        private const val NOT_YOURS = "Only club admins can set the club's books."
        private const val GONE = "That book isn't in the club anymore."

        private fun Club.has(book: ClubBook) = (books + finished).any { it.id == book.id }

        private fun Club.ends(id: String): Club {
            val (ended, others) = books.partition { it.id == id }
            return copy(books = others, finished = ended.map { it.copy(current = false) } + finished.filter { it.id != id })
        }

        private fun Club.starts(book: ClubBook, day: String?): Club = (current?.let { ends(it.id) } ?: this).let { club ->
            club.copy(books = listOf(book.copy(current = true, startedAt = null, finishBy = day)) + club.books.filter { it.id != book.id }, finished = club.finished.filter { it.id != book.id })
        }

        /** One it has read waits again. A new one has no id yet, so it comes with the club. */
        private fun Club.next(book: SpaceBook): Club = finished.find { it.book.id == book.id }?.let { copy(books = books + it, finished = finished - it) } ?: this
    }
}
