package live.bookworms.app.clubs

import androidx.lifecycle.ViewModel
import androidx.lifecycle.viewModelScope
import kotlinx.coroutines.coroutineScope
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.SharingStarted
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.combine
import kotlinx.coroutines.flow.distinctUntilChanged
import kotlinx.coroutines.flow.map
import kotlinx.coroutines.flow.stateIn
import kotlinx.coroutines.flow.update
import kotlinx.coroutines.launch
import live.bookworms.app.data.Backend
import live.bookworms.app.data.BackendError
import live.bookworms.app.data.ClubCareBackend
import live.bookworms.app.data.FreeBook
import live.bookworms.app.data.LibraryBook
import live.bookworms.app.data.ShelfRow
import live.bookworms.app.friends.FriendLists
import live.bookworms.app.friends.FriendStore
import live.bookworms.app.friends.Ticks
import live.bookworms.app.library.Notes
import live.bookworms.app.library.Old
import live.bookworms.app.library.Outcome
import live.bookworms.app.library.outlasting
import live.bookworms.app.library.unlessOffline
import live.bookworms.rules.ClubLibrary

/** What you have of a book, as the club's library tells it. */
internal fun ShelfRow.inClub(me: String) = ClubLibrary.Copy(me, bookId, status, percent, rating)

/** A club's free books, the newest first, null until they're known, and the others' [copies] of what stands there, as far as each of them lets you see. [old] when the last try to ask failed. */
data class KnownLibrary(val free: List<LibraryBook>? = null, val copies: List<ClubLibrary.Copy> = emptyList(), val old: Old? = null) {
    /** Who else is reading it now. */
    fun readers(bookId: String): List<String> = copies.filter { it.bookId == bookId && it.status == "reading" }.map { it.userId }

    /** Everyone with a place in it, you with the one in [yours]. */
    fun places(bookId: String, yours: ShelfRow?, me: String): List<ClubLibrary.Copy> = ClubLibrary.places(bookId, listOfNotNull(yours?.inClub(me)) + copies)
}

/**
 * What stands in a club's library, where everyone is in it, and putting free books in. Only members
 * count, without those you blocked. Your own place is your library's, so yours isn't asked for.
 */
class LibraryModel(
    private val backend: Backend, private val club: ClubModel, friends: FriendStore, private val clubId: String, private val me: String, private val notes: Notes,
) : ViewModel() {
    /** What the database said, asked for [at] that time (Ticks). */
    private data class Said(val free: List<LibraryBook>? = null, val at: Long = 0, val old: Old? = null)

    private val said = MutableStateFlow(Said())
    private val copies = MutableStateFlow(emptyList<ClubLibrary.Copy>())
    private val blocked = friends.lists

    val page: StateFlow<KnownLibrary> = combine(said, copies, friends.lists, club.page) { said, copies, lists, club ->
        // What a club says to who isn't in it.
        if (club.gone) return@combine KnownLibrary()
        val here = club.others(lists)
        KnownLibrary(said.free, copies.filter { it.userId in here }, said.old)
    }.stateIn(viewModelScope, SharingStarted.Eagerly, KnownLibrary())

    private fun KnownClub.others(lists: FriendLists?): Set<String> {
        val blocked = lists?.blocked.orEmpty().mapTo(HashSet()) { it.id }
        return club?.members.orEmpty().map { it.userId }.filterTo(LinkedHashSet()) { it != me && it !in blocked }
    }

    init {
        viewModelScope.launch {
            club.page.map { it.gone }.distinctUntilChanged().collect { gone ->
                if (!gone) return@collect
                said.value = Said()
                copies.value = emptyList()
            }
        }
    }

    /** Each time the page comes up. */
    suspend fun load() = viewModelScope.launch {
        coroutineScope {
            launch { club.load() }
            ask()
        }
        askCopies()
    }.join()

    /** Null when it couldn't be asked. */
    private suspend fun ask(): List<LibraryBook>? {
        val at = Ticks.next()
        return try {
            backend.clubLibrary(clubId).also { free -> said.update { if (at < it.at) it else Said(free, at) } }
        } catch (e: BackendError) {
            said.update { it.copy(old = if (e.isOffline) Old.Offline else Old.Failed) }
            null
        }
    }

    private var copiesAt = 0L

    /** Of everything that stands there. The page can do without, and says nothing about it. */
    private suspend fun askCopies() {
        val now = club.page.value
        val books = now.club?.books.orEmpty().mapTo(LinkedHashSet()) { it.book.id } + said.value.free.orEmpty().map { it.book.id }
        val at = Ticks.next()
        try {
            val answer = backend.libraryCopies(books, now.others(blocked.value))
            if (at > copiesAt && !club.page.value.gone) {
                copiesAt = at
                copies.value = answer
            }
        } catch (_: BackendError) {
            // They stay as they were.
        }
    }

    suspend fun find(words: String): List<FreeBook> = backend.freeBooks(clubId, words)

    private val busy = HashSet<String>()

    /** What's done to one book is done once at a time. */
    private suspend fun one(book: String, work: suspend () -> Outcome): Outcome {
        if (!busy.add(book)) return Outcome.Busy
        return viewModelScope.outlasting(notes) {
            try {
                work()
            } finally {
                busy.remove(book)
            }
        }
    }

    /** Whoever reads it keeps their copy and their place. */
    suspend fun remove(book: LibraryBook): Outcome = one(book.book.id) {
        try {
            backend.removeFromLibrary(clubId, book.book.id)
        } catch (e: BackendError) {
            val free = ask()
            // To who isn't in the club anymore its library is empty.
            club.load()
            if (free == null || free.any { it.book.id == book.book.id }) {
                return@one Outcome.Failed((if (e.code == ClubCareBackend.NOT_YOURS) NOT_YOURS else "Couldn't remove that book. Try again.").unlessOffline(e))
            }
        }
        said.update { it.copy(free = it.free?.filter { one -> one.book.id != book.book.id }, at = Ticks.next()) }
        Outcome.Saved
    }

    /** Puts it in for everyone in the club. An answer that got lost is looked up. */
    suspend fun add(book: FreeBook): Outcome = one(book.key) {
        try {
            backend.addToLibrary(clubId, book)
        } catch (e: BackendError) {
            val free = if (e.isUnsure) ask() else null
            val there = free.orEmpty().any { if (book.bookId != null) it.book.id == book.bookId else it.addedBy == me && it.book.title == book.title }
            if (!there) {
                if (!e.isUnsure) club.load()
                return@one Outcome.Failed(e.forReader ?: NOT_ADDED.unlessOffline(e))
            }
            return@one Outcome.Saved
        }
        ask()
        Outcome.Saved
    }

    private companion object {
        const val NOT_YOURS = "Only whoever added a book or an admin can remove it."
        const val NOT_ADDED = "That didn't work. Try again in a moment."
    }
}
