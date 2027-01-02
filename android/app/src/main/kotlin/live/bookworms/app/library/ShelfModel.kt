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
import kotlinx.coroutines.flow.drop
import kotlinx.coroutines.flow.filterNotNull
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
import live.bookworms.rules.Bookcase
import live.bookworms.rules.Series
import live.bookworms.rules.ShelfBook

/** Why the books on the page are from last time. */
enum class Old { Offline, Failed }

sealed interface ShelfState {
    data object Loading : ShelfState

    /** There are some, in [ShelfModel.books]. */
    data class Books(val old: Old? = null) : ShelfState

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

    /** Your numbers, and when you'll finish each book. They come after your books, from the website. */
    val stats: StateFlow<ReadingStats?> = pace.asStateFlow()

    private val lost = MutableStateFlow<Old?>(null)

    /** Why your numbers couldn't be asked for the last time. Then they are from before, or there are none. */
    val statsLost: StateFlow<Old?> = lost.asStateFlow()

    /** The year for which you put Home's card for a goal away. */
    private var noGoalFor: Int? = null

    /** How often they were asked for, and which of those the ones that show are from. */
    private var statsAsked = 0
    private var statsFrom = 0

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

    private val ended = HashSet<String>()

    /** Whether it's a change made here that ended this stack, not one made elsewhere. */
    fun endedHere(stackId: String): Boolean = stackId in ended

    private val lists = MutableStateFlow<Map<String, Int>>(emptyMap())

    /** Counts the changes made here to a book's chapters, for whoever shows them. It starts with what it stands at. */
    fun chapterChanges(bookId: String): Flow<Int> = lists.map { it[bookId] ?: 0 }.distinctUntilChanged()

    fun chaptersChanged(bookId: String) = lists.update { it + (bookId to (it[bookId] ?: 0) + 1) }

    /** A change on its way to the database. */
    class Shown internal constructor(internal val ids: Set<String>, internal val change: (ShelfRow) -> ShelfRow)

    private val said = MutableStateFlow<List<ShelfRow>?>(null)

    /** As the database last said. */
    private var rows by said::value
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

    /**
     * Each time what others wrote about a book may show or hide: where you are in it changed, or its
     * spoiler shield. It waits for the database to have that, which decides what you're given.
     */
    fun spoilerChanges(bookId: String): Flow<Unit> = said.filterNotNull().map { all -> all.find { it.bookId == bookId }?.run { Triple(status, percent, spoilerShield) } }.distinctUntilChanged().drop(1).map {}

    /** Each time the database has other books of yours than before. */
    val savedChanges: Flow<Unit> = said.filterNotNull().drop(1).map {}

    private val saidPrivate = MutableStateFlow<Set<String>?>(null)

    /** Each time it has others of yours private. */
    val savedPrivates: Flow<Unit> = saidPrivate.filterNotNull().drop(1).map {}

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
                draw(here = false)
            }
        }
        // Slower, and your books don't wait for them. What can't be asked stays as it was.
        launch { askStats() }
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
            return@coroutineScope draw(here = false)
        }
        loadedAt = clock()
        old = null
        failed = null
        rows = fresh
        draw(here = false)
        came.value++
        keepCopy().join()
    }

    /** Asks for your numbers alone. False when they didn't come: those from before stay. */
    suspend fun askStats(): Boolean {
        val turn = ++statsAsked
        // While there are none it's loading. Those from before stay from before until others come.
        if (pace.value?.known != true) lost.value = null
        val said = try {
            backend.stats(zone())
        } catch (error: BackendError) {
            if (turn == statsAsked) lost.value = if (error.isOffline) Old.Offline else Old.Failed
            return false
        }
        // One that was asked later can have come already.
        if (turn < statsFrom) return true
        statsFrom = turn
        lost.value = null
        // It may have been asked before you closed the card.
        val fresh = if (said.goalPrompt == noGoalFor) said.copy(goalPrompt = null) else said
        pace.value = fresh
        copies.write(userId, STATS, ReadingStats.serializer(), fresh)
        return true
    }

    /** Whether Home asks for a goal for this [year]. Putting that away holds for what the phone keeps, too. */
    fun askForGoal(year: Int, ask: Boolean) {
        noGoalFor = year.takeIf { !ask }
        pace.value?.copy(goalPrompt = year.takeIf { ask })?.let {
            pace.value = it
            viewModelScope.launch { copies.write(userId, STATS, ReadingStats.serializer(), it) }
        }
    }

    private suspend fun <T : Any> orNull(ask: suspend () -> T): T? = try {
        ask()
    } catch (_: BackendError) {
        null
    }

    // Changes

    /** Shows [change] on a copy at once. Then [keep] or [drop] it. */
    fun show(id: String, change: (ShelfRow) -> ShelfRow): Shown = show(setOf(id), change)

    /** The same on several at once. */
    fun show(ids: Set<String>, change: (ShelfRow) -> ShelfRow): Shown = Shown(ids, change).also {
        waiting += it
        draw()
    }

    /** It's saved. */
    fun keep(shown: Shown) {
        waiting -= shown
        changed(shown.ids, shown.change)
    }

    /** It wasn't saved: what the database has shows again. */
    fun drop(shown: Shown) {
        if (waiting.remove(shown)) draw()
    }

    /** How many changes to a copy have no answer yet. */
    fun waiting(id: String): Int = waiting.count { id in it.ids }

    /** The database just saved [change] to a copy. */
    fun changed(id: String, change: (ShelfRow) -> ShelfRow) = changed(setOf(id), change)
    fun changed(ids: Set<String>, change: (ShelfRow) -> ShelfRow) = saved { all -> all.map { if (it.id in ids) change(it) else it } }

    /** A copy left your library. */
    fun gone(id: String) = gone(setOf(id))
    fun gone(ids: Set<String>) = saved { all -> all.filter { it.id !in ids } }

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
        saidPrivate.value = known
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

    /** What the database said, as the page shows it: with every change that has no answer yet. [here] is false when it only said something new. */
    private fun draw(here: Boolean = true) {
        val books = rows?.map { row -> waiting.fold(row) { it, shown -> if (row.id in shown.ids) shown.change(it) else it } }?.let(::apart)
        val stacks = books.orEmpty().mapNotNullTo(HashSet()) { it.stackId }
        if (here) mine.value.orEmpty().mapNotNullTo(ended) { it.stackId }
        ended -= stacks
        mine.value = books
        now.value = when {
            books == null -> failed ?: ShelfState.Loading
            books.isEmpty() -> ShelfState.Empty
            else -> ShelfState.Books(old)
        }
    }

    /** A stack left with one book comes apart. */
    private fun apart(books: List<ShelfRow>): List<ShelfRow> {
        val sizes = books.mapNotNull { it.stackId }.groupingBy { it }.eachCount()
        return if (1 !in sizes.values) books else books.map { if (sizes[it.stackId] == 1) it.copy(stackId = null, stackPlace = 0) else it }
    }

    private fun keepCopy(): Job {
        writing?.cancel()
        val saved = rows
        return viewModelScope.launch { if (saved != null) copies.write(userId, COPY, all, saved) }.also { writing = it }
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

/** As the Library's shelves sort them. Which series a title names takes the whole library to tell. */
fun List<ShelfRow>.shelfBooks(): List<ShelfBook> = Series.byTitle(associate { it.id to it.seriesSource() }).let { named -> map { it.shelfBook(named[it.id]) } }

/** What you're reading, the book you were last in first: Home's main book. */
fun List<ShelfRow>.reading(): List<ShelfRow> = Bookcase.byRecentActivity(filter { it.status == "reading" }, { it.lastActiveAt }, { it.updatedAt })

/** What you want to read, in your shelf's order. */
fun List<ShelfRow>.upNext(): List<ShelfRow> = filter { it.status == "want_to_read" }
