package live.bookworms.app.library

import android.os.SystemClock
import androidx.lifecycle.ViewModel
import androidx.lifecycle.viewModelScope
import java.time.ZoneId
import kotlinx.coroutines.Job
import kotlinx.coroutines.coroutineScope
import kotlinx.coroutines.flow.Flow
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.flow.distinctUntilChanged
import kotlinx.coroutines.flow.map
import kotlinx.coroutines.flow.update
import kotlinx.coroutines.launch
import kotlinx.serialization.builtins.ListSerializer
import kotlinx.serialization.builtins.SetSerializer
import kotlinx.serialization.builtins.serializer
import live.bookworms.app.data.Backend
import live.bookworms.app.data.BackendError
import live.bookworms.app.data.ReadingStats
import live.bookworms.app.data.SavedCopies
import live.bookworms.app.data.ShelfRow
import live.bookworms.rules.Arrangement
import live.bookworms.rules.Bookcase
import live.bookworms.rules.LibraryArrangement
import live.bookworms.rules.ShelfBook

/** One shelf of the Library, with its books in order. */
data class Shelf(val key: String, val title: String, val books: List<ShelfRow>)

/** Why the books on the page are from last time. */
enum class Old { Offline, Failed }

sealed interface ShelfState {
    data object Loading : ShelfState

    /** [count] is all of your books, [read] the ones you finished. */
    data class Books(val shelves: List<Shelf>, val count: Int, val read: Int, val old: Old? = null) : ShelfState

    /** The service said so. */
    data object Empty : ShelfState

    /** Nothing came, and there's nothing from last time either. [offline]: no connection. */
    data class Failed(val offline: Boolean) : ShelfState
}

/**
 * Your books, for every screen: last time's at once, then as they are now. A change is shown before
 * it's saved ([show]), and is laid over what the database last said until its answer is in, so it
 * makes no difference in which order answers and loads arrive. BookActions makes the changes.
 *
 * A load is the model's own, so it goes on when the page that asked goes away, and ends when you
 * sign out. Everything here happens on the main thread.
 */
class ShelfModel(
    private val backend: Backend,
    private val copies: SavedCopies,
    private val userId: String,
    private val zone: () -> ZoneId = ZoneId::systemDefault,
    private val clock: () -> Long = SystemClock::elapsedRealtime,
) : ViewModel() {
    private val now = MutableStateFlow<ShelfState>(ShelfState.Loading)
    val state: StateFlow<ShelfState> = now.asStateFlow()

    private val mine = MutableStateFlow<List<ShelfRow>?>(null)

    /** Null until they're known. */
    val books: StateFlow<List<ShelfRow>?> = mine.asStateFlow()

    private val pace = MutableStateFlow<ReadingStats?>(null)

    /** When you'll finish each book. They come after your books, from the website. */
    val stats: StateFlow<ReadingStats?> = pace.asStateFlow()

    private val hidden = MutableStateFlow<Set<String>?>(null)

    /** As the database last said, and what's on its way there. */
    private var privates: Set<String>? = null
    private val switching = HashMap<String, Boolean>()

    /** The copies only you see. Null until that's known, and then nothing may say a book is shared. */
    val private: StateFlow<Set<String>?> = hidden.asStateFlow()

    private val came = MutableStateFlow(0)

    /** Counts the times your books came, for what has to be asked again with them. */
    val loads: StateFlow<Int> = came.asStateFlow()

    private val back = MutableStateFlow(0)

    /** Counts the changes taken back, so an open page asks again for what else went back with them. */
    val undone: StateFlow<Int> = back.asStateFlow()

    private val lists = MutableStateFlow<Map<String, Int>>(emptyMap())

    /** Counts the changes made here to a book's chapters, for whoever shows them. It starts with what it stands at. */
    fun chapterChanges(bookId: String): Flow<Int> = lists.map { it[bookId] ?: 0 }.distinctUntilChanged()

    fun chaptersChanged(bookId: String) = lists.update { it + (bookId to (it[bookId] ?: 0) + 1) }

    /** A change on its way to the database. */
    class Shown internal constructor(internal val id: String, internal val change: (ShelfRow) -> ShelfRow)

    /** As the database last said. */
    private var rows: List<ShelfRow>? = null
    private val waiting = mutableListOf<Shown>()
    private var old: Old? = null
    private var failed: ShelfState.Failed? = null

    private var asking: Job? = null
    private var writing: Job? = null
    private var writingPrivate: Job? = null
    private var loadedAt: Long? = null

    fun row(id: String): ShelfRow? = mine.value?.find { it.id == id }

    /** As the database last said, without what's still on its way. */
    fun saved(id: String): ShelfRow? = rows?.find { it.id == id }
    fun byBook(bookId: String): ShelfRow? = mine.value?.find { it.bookId == bookId }

    /** Unless [force]d it joins a load that's under way, and leaves books from the last minute alone. */
    suspend fun load(force: Boolean = false) {
        if (!force) {
            asking?.takeIf { it.isActive }?.let { return it.join() }
            loadedAt?.let { if (clock() - it < FRESH_FOR) return }
        }
        asking?.cancel()
        viewModelScope.launch { fetch() }.also { asking = it }.join()
    }

    /** Loads once more, whoever is asking already. False when nothing new came. */
    suspend fun refresh(): Boolean {
        load(force = true)
        // Another load may have taken this one's place.
        while (asking?.isActive == true) asking?.join()
        return loadedAt != null
    }

    private suspend fun fetch() = coroutineScope {
        if (rows == null) {
            pace.value = copies.read(userId, STATS, ReadingStats.serializer())
            privates = copies.read(userId, PRIVATE, ids)
            drawPrivate()
            // An empty copy could be long out of date, so that one waits for the answer.
            copies.read(userId, COPY, all)?.takeIf { it.isNotEmpty() }?.let {
                rows = it
                draw()
            }
        }
        // Slower, and your books don't wait for them. What can't be asked stays as it was.
        launch {
            val fresh = orNull { backend.stats(zone()) } ?: return@launch
            pace.value = fresh
            copies.write(userId, STATS, ReadingStats.serializer(), fresh)
        }
        launch {
            nowPrivate(orNull { backend.privateIds() } ?: return@launch)
        }
        val fresh = try {
            backend.library()
        } catch (error: BackendError) {
            loadedAt = null
            if (rows.isNullOrEmpty()) {
                rows = null
                failed = ShelfState.Failed(error.isOffline)
            } else {
                old = if (error.isOffline) Old.Offline else Old.Failed
            }
            return@coroutineScope draw()
        }
        loadedAt = clock()
        old = null
        failed = null
        rows = fresh
        draw()
        came.value++
        keepCopy().join()
    }

    private suspend fun <T : Any> orNull(ask: suspend () -> T): T? = try {
        ask()
    } catch (_: BackendError) {
        null
    }

    // Changes

    /** Shows [change] on a copy at once. Then [keep] or [drop] it. */
    fun show(id: String, change: (ShelfRow) -> ShelfRow): Shown = Shown(id, change).also {
        waiting += it
        draw()
    }

    /** It's saved. */
    fun keep(shown: Shown) {
        waiting -= shown
        changed(shown.id, shown.change)
    }

    /** It wasn't saved: what the database has shows again. */
    fun drop(shown: Shown) {
        if (waiting.remove(shown)) draw()
    }

    /** How many changes to a copy have no answer yet. */
    fun waiting(id: String): Int = waiting.count { it.id == id }

    /** The database just saved [change] to a copy. */
    fun changed(id: String, change: (ShelfRow) -> ShelfRow) = saved { all -> all.map { if (it.id == id) change(it) else it } }

    /** A copy left your library. */
    fun gone(id: String) = saved { all -> all.filter { it.id != id } }

    /** Shows who sees a copy before it's saved. Then [privateSaved] or [askPrivate], and [privateShown]. */
    fun showPrivate(id: String, on: Boolean) {
        switching[id] = on
        drawPrivate()
    }

    /** What the database has for it shows again. */
    fun privateShown(id: String) {
        switching -= id
        drawPrivate()
    }

    fun privateSaved(id: String, on: Boolean) = nowPrivate(privates?.let { if (on) it + id else it - id })

    /** Whether only you see a copy. Null when it can't be asked, and then it's forgotten who sees what until it can. */
    suspend fun askPrivate(id: String): Boolean? = orNull { backend.privateIds() }.also(::nowPrivate)?.contains(id)

    private fun nowPrivate(known: Set<String>?) {
        privates = known
        drawPrivate()
        writingPrivate?.cancel()
        writingPrivate = viewModelScope.launch { if (known == null) copies.remove(userId, PRIVATE) else copies.write(userId, PRIVATE, ids, known) }
    }

    private fun drawPrivate() {
        hidden.value = privates?.let { known -> switching.entries.fold(known) { it, (id, on) -> if (on) it + id else it - id } }
    }

    fun tookBack() {
        back.value++
    }

    private fun saved(change: (List<ShelfRow>) -> List<ShelfRow>) {
        rows = rows?.let(change)
        draw()
        keepCopy()
        // A load that's under way may have asked before this was saved.
        if (asking?.isActive == true) viewModelScope.launch { load(force = true) }
    }

    /** What the database said, as the page shows it: with every change that has no answer yet. */
    private fun draw() {
        val books = rows?.map { row -> waiting.fold(row) { it, shown -> if (shown.id == row.id) shown.change(it) else it } }
        mine.value = books
        now.value = when {
            books == null -> failed ?: ShelfState.Loading
            books.isEmpty() -> ShelfState.Empty
            else -> shelved(books)
        }
    }

    private fun keepCopy(): Job {
        writing?.cancel()
        val saved = rows
        return viewModelScope.launch { if (saved != null) copies.write(userId, COPY, all, saved) }.also { writing = it }
    }

    private fun shelved(books: List<ShelfRow>): ShelfState.Books {
        val byId = books.associateBy { it.id }
        val shelves = Arrangement.sections(books.map { ShelfBook(it.id, it.status, it.updatedAt, it.finishedOn) }, LibraryArrangement())
            .map { Shelf(it.key, it.title, it.ids.map(byId::getValue)) }
        return ShelfState.Books(shelves, count = books.size, read = books.count { it.status == "finished" }, old = old)
    }

    private companion object {
        const val COPY = "library"
        const val STATS = "stats"
        const val PRIVATE = "private"
        const val FRESH_FOR = 60_000
        val all = ListSerializer(ShelfRow.serializer())
        val ids = SetSerializer(String.serializer())
    }
}

/** What you're reading, the book you were last in first: Home's main book. */
fun List<ShelfRow>.reading(): List<ShelfRow> = Bookcase.byRecentActivity(filter { it.status == "reading" }, { it.lastActiveAt }, { it.updatedAt })

/** What you want to read, in your shelf's order. */
fun List<ShelfRow>.upNext(): List<ShelfRow> = filter { it.status == "want_to_read" }
