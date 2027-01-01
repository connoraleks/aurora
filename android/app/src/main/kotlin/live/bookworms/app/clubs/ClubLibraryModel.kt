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
import live.bookworms.app.data.ClubMember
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

/**
 * A club's free books, the newest first, null until they're known. The [others] in the club, and their
 * [copies] of what stands there, as far as each of them lets you see: null when nobody could be asked. [old] when the last try to ask for the books failed.
 */
data class KnownLibrary(val free: List<LibraryBook>? = null, val copies: List<ClubLibrary.Copy>? = null, val others: Map<String, ClubMember> = emptyMap(), val old: Old? = null) {
    /** Who else is reading it now, by name. */
    fun readers(bookId: String): List<String> = copies.orEmpty().filter { it.bookId == bookId && it.status == "reading" }.mapNotNull { others[it.userId]?.name }

    /** Everyone with a place in it, you with the one in [yours]. */
    fun places(bookId: String, yours: ShelfRow?, me: String): List<ClubLibrary.Copy> = ClubLibrary.places(bookId, listOfNotNull(yours?.inClub(me)) + copies.orEmpty())
}

/**
 * What stands in a club's library, where everyone is in it, and putting free books in. Only members
 * count, without those you blocked. Your own place is your library's, so yours isn't asked for.
 */
class ClubLibraryModel(
    private val backend: Backend, private val club: ClubModel, friends: FriendStore, internal val clubId: String, private val me: String, private val notes: Notes,
) : ViewModel() {
    /** What the database said, asked for [at] that time (Ticks). */
    private data class Said(val free: List<LibraryBook>? = null, val at: Long = 0, val old: Old? = null)

    /** Who is where, asked for [at] that time. [tried]: the page doesn't wait for it anymore. */
    private data class Where(val copies: List<ClubLibrary.Copy>? = null, val at: Long = 0, val tried: Boolean = false)

    private val said = MutableStateFlow(Said())
    private val where = MutableStateFlow(Where())
    private val blocked = friends.lists

    val page: StateFlow<KnownLibrary> = combine(said, where, friends.lists, club.page) { said, where, lists, club ->
        // What a club says to who isn't in it.
        if (club.gone) return@combine KnownLibrary()
        val others = club.others(lists)
        // All of it comes at once, so no label changes under your eyes.
        KnownLibrary(said.free.takeIf { where.tried }, where.copies?.filter { it.userId in others }, others, said.old)
    }.stateIn(viewModelScope, SharingStarted.Eagerly, KnownLibrary())

    private fun KnownClub.others(lists: FriendLists?): Map<String, ClubMember> {
        val blocked = lists?.blocked.orEmpty().mapTo(HashSet()) { it.id }
        return club?.members.orEmpty().filter { it.userId != me && it.userId !in blocked }.associateBy { it.userId }
    }

    init {
        viewModelScope.launch {
            club.page.map { it.gone }.distinctUntilChanged().collect { gone ->
                if (!gone) return@collect
                said.value = Said()
                where.value = Where()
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

    /** Of everything that stands there. The page can do without, and says nothing about it. */
    private suspend fun askCopies() {
        val now = club.page.value
        val books = now.club?.books.orEmpty().mapTo(LinkedHashSet()) { it.book.id } + said.value.free.orEmpty().map { it.book.id }
        val at = Ticks.next()
        try {
            val answer = backend.libraryCopies(books, now.others(blocked.value).keys)
            where.update { if (at < it.at || club.page.value.gone) it else Where(answer, at, tried = true) }
        } catch (_: BackendError) {
            // They stay as they were.
            where.update { it.copy(tried = true) }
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
            ask()
        } catch (e: BackendError) {
            val free = if (e.isUnsure) ask() else null
            val there = free.orEmpty().any { if (book.bookId != null) it.book.id == book.bookId else it.addedBy == me && it.book.title == book.title }
            if (!there) {
                if (!e.isUnsure) club.load()
                return@one Outcome.Failed(e.forReader ?: NOT_ADDED.unlessOffline(e))
            }
        }
        // Somebody may be reading it already. Whoever added it doesn't wait for that.
        viewModelScope.launch { askCopies() }
        Outcome.Saved
    }

    private companion object {
        const val NOT_YOURS = "Only whoever added a book or an admin can remove it."
        const val NOT_ADDED = "That didn't work. Try again in a moment."
    }
}
