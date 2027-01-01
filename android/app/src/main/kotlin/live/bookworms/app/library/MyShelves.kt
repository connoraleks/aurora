package live.bookworms.app.library

import androidx.lifecycle.ViewModel
import androidx.lifecycle.viewModelScope
import kotlinx.coroutines.Job
import kotlinx.coroutines.flow.Flow
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.SharingStarted
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.combine
import kotlinx.coroutines.flow.drop
import kotlinx.coroutines.flow.filterNotNull
import kotlinx.coroutines.flow.map
import kotlinx.coroutines.flow.stateIn
import kotlinx.coroutines.launch
import kotlinx.coroutines.sync.Mutex
import kotlinx.coroutines.sync.withLock
import kotlinx.serialization.builtins.ListSerializer
import live.bookworms.app.data.Backend
import live.bookworms.app.data.BackendError
import live.bookworms.app.data.MyShelf
import live.bookworms.app.data.SavedCopies
import live.bookworms.app.data.ShelfPlace
import live.bookworms.app.data.ShelfRow
import live.bookworms.rules.SharedShelves
import live.bookworms.rules.ShelfAudience
import live.bookworms.rules.Words

/**
 * The shelves you make yourself, last time's first, and the only thing that changes them. Like
 * [TagStore], a change shows at once and lies over what the database last said until its answer is
 * in. Changes are saved one after the other. When an answer gets lost, the shelves are asked for
 * again before anything is said.
 *
 * A change goes on when the page that asked for it goes away, and ends when you sign out.
 */
class MyShelves(
    private val backend: Backend,
    /** Your library. A book that left it stands on no shelf. */
    private val books: StateFlow<List<ShelfRow>?>,
    /** Asks for them once more. */
    private val reload: suspend () -> Unit,
    private val copies: SavedCopies,
    private val userId: String,
    val notes: Notes,
) : ViewModel() {
    /** [what] tells a second tap from another change. [show] does to the shelves what it will do to the database's. */
    private class Change(val what: Any, val show: (List<MyShelf>) -> List<MyShelf>)

    private val drawn = MutableStateFlow<List<MyShelf>?>(null)

    /** In your order. Null until they're known. */
    val all: StateFlow<List<MyShelf>?> = combine(drawn, books) { shelves, rows ->
        if (shelves == null || rows == null) return@combine shelves
        val here = rows.mapTo(HashSet()) { it.id }
        shelves.map { shelf -> if (here.containsAll(shelf.books)) shelf else shelf.copy(books = shelf.books.filter { it in here }) }
    }.stateIn(viewModelScope, SharingStarted.Eagerly, null)

    /** As the database last said. */
    private val said = MutableStateFlow<List<MyShelf>?>(null)
    private var saved by said::value

    /** Each time the database has other shelves of yours than before. */
    val savedChanges: Flow<Unit> = said.filterNotNull().drop(1).map {}

    private val waiting = mutableListOf<Change>()
    private val turn = Mutex()

    /** Names of which nobody could say whether their shelf got made, each with the shelves there were before. */
    private val unsure = HashMap<String, Set<String>>()

    /** Whether they came the last time they were asked for. */
    private var reached = false
    private var asking: Job? = null
    private var writing: Job? = null

    private val reading = viewModelScope.launch {
        copies.read(userId, COPY, list)?.let { if (saved == null) keep(it) }
    }

    /** What can't be asked stays as it was. */
    suspend fun load() {
        asking?.cancel()
        viewModelScope.launch {
            reading.join()
            ask()
        }.also { asking = it }.join()
    }

    /** Asks once more, whoever is asking already, and answers them as the database has them. Null when they can't be had. */
    suspend fun refresh(): List<MyShelf>? {
        load()
        // Another load may have taken this one's place.
        while (asking?.isActive == true) asking?.join()
        return saved.takeIf { reached }
    }

    /** False when it can't be asked. */
    private suspend fun ask(): Boolean {
        try {
            askNow()
        } catch (_: BackendError) {
            return false
        }
        return true
    }

    private suspend fun askNow() {
        reached = false
        val fresh = backend.shelves()
        reached = true
        keep(fresh)
        keepCopy().join()
    }

    /** The shelves this copy stands on. */
    fun holding(shelfId: String): List<MyShelf> = all.value.orEmpty().filter { shelfId in it.books }

    /** Makes a shelf, with these copies on it. [made] gets it once it's there. */
    suspend fun make(name: String, with: List<String> = emptyList(), tell: Boolean = false, made: (MyShelf) -> Unit = {}): Outcome =
        change(Change("make" to name.lowercase()) { it }) { told ->
            val key = name.lowercase()
            val earlier = unsure[key]
            val known = earlier ?: saved.orEmpty().mapTo(HashSet()) { it.id }
            val id = try {
                backend.addShelf(name)
            } catch (e: BackendError) {
                // It may have been made all the same, now or the time before, and a second one isn't what you asked for.
                val asked = (e.isUnsure || e.code == TAKEN) && ask()
                if (e.isUnsure && !asked) unsure[key] = known
                val mine = asked && (e.isUnsure || earlier != null)
                saved?.find { mine && it.id !in known && it.name.equals(name, ignoreCase = true) }?.id ?: throw e
            }
            unsure -= key
            keep(saved.orEmpty().filter { it.id != id } + MyShelf(id, name))
            val on = try {
                putting(id, with)
            } catch (e: BackendError) {
                if (e.isUnsure && ask() && saved?.find { it.id == id }?.books.orEmpty().containsAll(with)) with else null
            }
            keep(saved.orEmpty().map { if (it.id == id) it.copy(books = on ?: it.books) else it })
            val shelf = saved?.find { it.id == id } ?: MyShelf(id, name)
            made(shelf)
            if (on == null) told { notes.show("The shelf is made, but the books aren't on it yet. Pick it under “Add to shelf…”.") } else if (tell && on.isNotEmpty()) told { added(shelf, on, with.size) }
            // Where it stands among the others is the database's to say.
            viewModelScope.launch { load() }
        }

    suspend fun change(id: String, name: String, description: String?): Outcome {
        val change = Change(Triple(id, name, description)) { all -> all.map { if (it.id == id) it.copy(name = name, description = description) else it } }
        return saving(change, { all -> all.any { it.id == id && it.name == name && it.description == description } }) { backend.changeShelf(id, name, description) }
    }

    /** Who can see it from now on. */
    suspend fun show(id: String, to: ShelfAudience): Outcome {
        val change = Change("show" to id to to) { all -> all.map { if (it.id == id) it.copy(audience = to.key) else it } }
        return saving(change, { all -> all.any { it.id == id && it.audience == to.key } }) { backend.changeAudience(id, to.key) }
    }

    /** Whether its books are numbered, in your order. */
    suspend fun number(id: String, on: Boolean): Outcome {
        val change = Change("number" to id to on) { all -> all.map { if (it.id == id) it.copy(numbered = on) else it } }
        return saving(change, { all -> all.any { it.id == id && it.numbered == on } }) { backend.numberShelf(id, on) }
    }

    /** Copies of somebody's shelf of which nobody could say whether they got made, each with the shelves there were before. */
    private val uncopied = HashMap<String, Set<String>>()

    /** A shelf of your own with the books of somebody's called [name]. The database names it. [made] gets its id once it's there. */
    suspend fun copyOf(shelfId: String, name: String, made: (id: String) -> Unit): Outcome = change(Change("copy" to shelfId) { it }) {
        try {
            // Without knowing which shelves there were, nobody could tell later which one is the copy.
            if (saved == null || shelfId in uncopied) askNow()
            val before = uncopied[shelfId] ?: saved.orEmpty().mapTo(HashSet()) { it.id }
            fun found() = saved?.find { it.id !in before && isCopy(it.name, name) }?.id
            val id = found().takeIf { shelfId in uncopied } ?: try {
                backend.copyShelf(shelfId).also { ask() }
            } catch (e: BackendError) {
                if (!e.isUnsure) throw e
                if (!ask()) uncopied[shelfId] = before
                found() ?: throw e
            }
            uncopied -= shelfId
            made(id)
        } catch (e: BackendError) {
            throw BackendError(e.status, e.code, e.message.orEmpty(), e.forReader ?: SharedShelves.copyError(""))
        }
    }

    /** As the database names one: "Cozy", or "Cozy (copy 2)" when you have a Cozy. A long name is cut for that. */
    private fun isCopy(name: String, of: String) = name.equals(of.trim(), ignoreCase = true) || name.contains(" (copy") && name.startsWith(of.trim().take(51).trim(), ignoreCase = true)

    /** Only the shelf goes. Its books stay in your library. */
    suspend fun remove(id: String): Outcome =
        saving(Change("remove" to id) { all -> all.filter { it.id != id } }, { all -> all.none { it.id == id } }) { backend.removeShelf(id) }

    /** Puts these copies on it, before the others. */
    suspend fun put(shelf: MyShelf, shelfIds: List<String>, tell: Boolean): Outcome {
        val what = Triple("put", shelf.id, shelfIds.toSet())
        val new = shelfIds - on(shelf)
        if (new.isEmpty() && waiting.any { it.what == what }) return Outcome.Busy
        if (new.isEmpty()) {
            if (tell) notes.show("Already on ${shelf.name}")
            return Outcome.Saved
        }
        var added = new
        return saving(
            Change(what) { all -> all.map { if (it.id == shelf.id) it.copy(books = (new - it.books.toSet()) + it.books) else it } },
            { all -> all.any { it.id == shelf.id && it.books.containsAll(new) } },
            told = { if (tell) added(shelf, added, shelfIds.size) },
        ) { added = putting(shelf.id, new) }
    }

    /** One that left your library on another device keeps the others off, and the answer doesn't tell it from a shelf that's gone. */
    private suspend fun putting(id: String, shelfIds: List<String>, put: suspend (List<String>) -> List<String> = { backend.putOnShelf(id, it) }): List<String> = try {
        put(shelfIds)
    } catch (e: BackendError) {
        if (e.code != BackendError.GONE || !ask() || saved.orEmpty().none { it.id == id }) throw e
        reload()
        val here = books.value.orEmpty().mapTo(HashSet()) { it.id }
        val left = shelfIds.filter { it in here }
        when (left.size) {
            0 -> throw BackendError(e.status, NO_BOOK, "No such copy")
            shelfIds.size -> throw BackendError(e.status, REFUSED, "Neither the shelf nor a copy is gone")
            else -> put(left)
        }
    }

    /** Takes these copies off it. A note can [tell] it, in the words [said]. */
    suspend fun take(shelf: MyShelf, shelfIds: List<String>, tell: Boolean, said: String? = null): Outcome {
        val what = Triple("take", shelf.id, shelfIds.toSet())
        val stood = drawn.value?.find { it.id == shelf.id }?.books.orEmpty()
        val there = shelfIds.filter { it in stood }
        if (there.isEmpty()) return if (waiting.any { it.what == what }) Outcome.Busy else Outcome.Saved
        /** Unknown when the answer got lost. */
        var places: List<ShelfPlace>? = null
        val words = said ?: if (there.size == 1) "Taken off ${shelf.name}" else "Took ${Words.counted(there.size, "book")} off ${shelf.name}"
        return saving(
            Change(what) { all -> all.map { if (it.id == shelf.id) it.copy(books = it.books - there.toSet()) else it } },
            { all -> all.none { it.id == shelf.id && it.books.any(there::contains) } },
            told = { if (tell) notes.show(words) { back { putBack(shelf, there, stood, places) } } },
        ) { places = backend.takeOffShelf(shelf.id, there) }
    }

    /** Back where they stood among the others, each with its note when its place is known. */
    private suspend fun putBack(shelf: MyShelf, shelfIds: List<String>, stood: List<String>, places: List<ShelfPlace>?): Outcome {
        if (places != null) return saving(
            Change(Triple("back", shelf.id, shelfIds.toSet())) { all -> all.map { if (it.id == shelf.id) it.copy(books = it.books - stood.toSet() + stood.filter { id -> id in it.books || id in shelfIds }) else it } },
            { all -> all.any { it.id == shelf.id && it.books.containsAll(shelfIds) } },
            told = { viewModelScope.launch { load() } },
        ) { putting(shelf.id, shelfIds) { ids -> backend.putBackOnShelf(shelf.id, places.filter { it.shelfId in ids }) } }
        val back = put(shelf, shelfIds, tell = false)
        if (back != Outcome.Saved) return back
        val now = drawn.value?.find { it.id == shelf.id }?.books.orEmpty()
        val order = now - stood.toSet() + stood.filter { it in now }
        // They're on it again, and that's what counts.
        if (order != now) arrange(shelf, order)
        return back
    }

    /** Your order of the shelves. One made meanwhile on another device stays first. */
    suspend fun order(ids: List<String>): Outcome = saving(
        Change("order" to ids) { all -> all.sortedBy { ids.indexOf(it.id) } },
        { all -> all.map { it.id }.filter { it in ids } == ids.filter { id -> all.any { it.id == id } } },
    ) { backend.orderShelves(ids) }

    /** Your order of the books on it. One put there meanwhile on another device stays first. */
    suspend fun arrange(shelf: MyShelf, shelfIds: List<String>): Outcome = saving(
        Change(Triple("arrange", shelf.id, shelfIds)) { all -> all.map { if (it.id == shelf.id) it.copy(books = it.books.sortedBy(shelfIds::indexOf)) else it } },
        { all -> all.find { it.id == shelf.id }?.books?.filter { it in shelfIds } == shelfIds },
    ) { backend.orderBooks(shelf.id, shelfIds) }

    private fun on(shelf: MyShelf): Set<String> = drawn.value?.find { it.id == shelf.id }?.books.orEmpty().toSet()

    private fun added(shelf: MyShelf, shelfIds: List<String>, asked: Int) {
        if (shelfIds.isEmpty()) return notes.show("Already on ${shelf.name}")
        notes.show(if (asked == 1) "Added to ${shelf.name}" else "Added ${Words.counted(shelfIds.size, "book")} to ${shelf.name}") { back { take(shelf, shelfIds, tell = false) } }
    }

    /** What Undo does. When it fails, a note says so. */
    private fun back(change: suspend () -> Outcome) {
        viewModelScope.launch { (change() as? Outcome.Failed)?.let { notes.show(it.words) } }
    }

    /** A change that's done once [save] is through, or once the shelves say it [arrived]. */
    private suspend fun saving(change: Change, arrived: (List<MyShelf>) -> Boolean, told: () -> Unit = {}, save: suspend () -> Unit): Outcome = change(change) { tell ->
        try {
            save()
            saved?.let { keep(change.show(it)) }
        } catch (e: BackendError) {
            if (e.code == TAKEN) ask()
            if (!e.isUnsure || !ask() || !arrived(saved.orEmpty())) throw e
        }
        tell(told)
        again()
    }

    /** The same once more. When something else was changed since, it's a change of its own. */
    private fun again(change: Change) = waiting.any { it.what == change.what } && drawn.value?.let { change.show(it) == it } == true

    private suspend fun change(change: Change, work: suspend (tell: (() -> Unit) -> Unit) -> Unit): Outcome {
        if (again(change)) return Outcome.Busy
        waiting += change
        draw()
        return viewModelScope.outlasting(notes) {
            var tell: (() -> Unit)? = null
            try {
                turn.withLock { work { tell = it } }
                Outcome.Saved
            } catch (e: BackendError) {
                if (e.code == BackendError.GONE) ask()
                Outcome.Failed(why(e))
            } finally {
                waiting -= change
                draw()
            }.also { tell?.invoke() }
        }
    }

    private fun why(e: BackendError): String = when {
        e.isOffline -> BookActions.OFFLINE
        e.forReader != null -> e.forReader
        e.code == TAKEN -> "You already have a shelf with that name."
        e.code == BackendError.GONE -> GONE
        e.code == NO_BOOK -> BookActions.GONE
        // The database's own sentence: how many shelves there can be.
        e.code == SAID -> e.message ?: BookActions.DIDNT_SAVE
        else -> BookActions.DIDNT_SAVE
    }

    /** A load that's under way may have asked before a change was saved. */
    private fun again() {
        keepCopy()
        if (asking?.isActive == true) viewModelScope.launch { load() }
    }

    private fun keep(shelves: List<MyShelf>) {
        saved = shelves
        draw()
    }

    private fun draw() {
        drawn.value = saved?.let { waiting.fold(it) { shelves, change -> change.show(shelves) } }
    }

    private fun keepCopy(): Job {
        writing?.cancel()
        val shelves = saved
        return viewModelScope.launch { if (shelves != null) copies.write(userId, COPY, list, shelves) }.also { writing = it }
    }

    companion object {
        const val GONE = "That shelf isn't there anymore."
        private const val COPY = "my-shelves"
        private const val TAKEN = "23505"
        private const val SAID = "P0001"
        private const val NO_BOOK = "no_book"
        private const val REFUSED = "refused"
        private val list = ListSerializer(MyShelf.serializer())
    }
}
