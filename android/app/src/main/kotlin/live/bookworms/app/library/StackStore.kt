package live.bookworms.app.library

import androidx.lifecycle.ViewModel
import androidx.lifecycle.viewModelScope
import kotlinx.coroutines.Job
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.launch
import kotlinx.coroutines.sync.Mutex
import kotlinx.coroutines.sync.withLock
import kotlinx.serialization.builtins.MapSerializer
import kotlinx.serialization.builtins.serializer
import live.bookworms.app.data.Backend
import live.bookworms.app.data.BackendError
import live.bookworms.app.data.SavedCopies
import live.bookworms.app.data.ShelfRow
import live.bookworms.rules.Dragging
import live.bookworms.rules.ShelfBook
import live.bookworms.rules.Stacks
import live.bookworms.rules.Words

/**
 * Your stacks' names, last time's first, and the only thing that stacks books or takes stacks
 * apart. Which stack a book is in is the book's own, so that shows and goes back like every change
 * to a book ([ShelfModel]). When an answer gets lost, your books are asked for again before
 * anything is said.
 *
 * A change goes on when the page that asked for it goes away, and ends when you sign out.
 */
class StackStore(
    private val backend: Backend,
    private val shelf: ShelfModel,
    private val actions: BookActions,
    private val copies: SavedCopies,
    private val userId: String,
    internal val notes: Notes,
) : ViewModel() {
    private val now = MutableStateFlow<Map<String, String>?>(null)

    /** By the stacks' ids. Null until they're known. */
    val names: StateFlow<Map<String, String>?> = now.asStateFlow()

    /** As the database last said, and what's on its way there. */
    private var saved: Map<String, String>? = null
    private val naming = mutableListOf<Pair<String, String>>()

    private val busy = mutableListOf<Any>()
    private val turn = Mutex()

    private var asking: Job? = null
    private var askingWebsite: Job? = null
    private var writing: Job? = null

    private val reading = viewModelScope.launch {
        copies.read(userId, COPY, all)?.let { if (saved == null) keep(it) }
    }

    /** What can't be asked stays as it was. The website's names come later: it may have to look a series up. */
    suspend fun load() {
        asking?.cancel()
        viewModelScope.launch {
            reading.join()
            if (ask()) askWebsite()
        }.also { asking = it }.join()
    }

    /** False when they can't be asked. */
    private suspend fun ask(): Boolean {
        val fresh = try {
            backend.stackNames()
        } catch (_: BackendError) {
            return false
        }
        keep(fresh)
        return true
    }

    private fun askWebsite() {
        askingWebsite?.cancel()
        if (saved.isNullOrEmpty()) return
        askingWebsite = viewModelScope.launch {
            val fresh = try {
                backend.automaticStackNames()
            } catch (_: BackendError) {
                return@launch
            }
            keep(saved.orEmpty().mapValues { (id, name) -> fresh[id] ?: name })
        }
    }

    /** Its books in the order it shows them. */
    fun books(stackId: String): List<ShelfBook> = Stacks.order(shelf.books.value.orEmpty().shelfBooks().filter { it.stackId == stackId })

    // Stacking

    /** Why these can't become one stack, for the reader. Null when they can. */
    fun refuses(rows: List<ShelfRow>): String? = when {
        rows.mapTo(HashSet()) { it.status }.size > 1 -> "Stacks hold books with one status, like all Read."
        rows.first().stackId != null && rows.all { it.stackId == rows.first().stackId } -> "Those are one stack already."
        else -> null
    }

    /** One stack of these. A stack among them takes the others in. */
    suspend fun stack(rows: List<ShelfRow>): Outcome {
        val into = rows.firstNotNullOfOrNull { it.stackId }
        val ids = rows.map { it.id }
        val name = if (into == null) ownName(booksOf(ids)) else null
        val joining = rows.filter { it.stackId != into || into == null }
        return change("stack" to ids.toSet(), ids) { tell ->
            val id = stacked(ids, name, into)
            shows(id, name, ids)
            tell {
                // Taking out one that left another stack for this wouldn't bring it back there.
                val undo = { back { unstacked(joining.map { it.id }) } }.takeIf { joining.all { it.stackId == null } }
                notes.show(if (into == null) "Stacked ${Words.counted(ids.size, "book")}" else "Added to the stack", undo)
            }
        }
    }

    /** Answers the stack's id, also when the answer got lost. */
    private suspend fun stacked(ids: List<String>, name: String?, into: String?): String = try {
        backend.stackBooks(ids, name, into)
    } catch (e: BackendError) {
        // The database moves all of them or none, and a stack that lost its books goes by itself.
        val there = if (e.isUnsure && shelf.refresh()) ids.map { shelf.saved(it)?.stackId }.distinct().singleOrNull() else null
        there?.takeIf { into == null || it == into } ?: throw e
    }

    /** What these are called without a name of yours. */
    private fun ownName(books: List<ShelfBook>) = Stacks.name(books).take(LONGEST).trim()

    private fun shows(id: String, name: String?, shelfIds: List<String>, arranged: Boolean = false) {
        if (id !in saved.orEmpty()) keep(saved.orEmpty() + (id to (name ?: "Stack")))
        // A book has no place yet in a stack it joins.
        shelf.changed(shelfIds.toSet()) {
            it.copy(stackId = id, stackPlace = if (arranged) shelfIds.indexOf(it.id) + 1 else if (it.stackId == id) it.stackPlace else 0)
        }
    }

    /** Your order of its books. */
    suspend fun arrange(stackId: String, shelfIds: List<String>): Outcome {
        val placed = { it: ShelfRow -> if (it.stackId == stackId) it.copy(stackPlace = shelfIds.indexOf(it.id) + 1) else it }
        return change("arrange" to shelfIds, shelfIds, placed) {
            ordered(stackId, shelfIds)
            shelf.changed(shelfIds.toSet(), placed)
        }
    }

    /** Just before or after another of the stack's books, or at its end without one. */
    suspend fun place(stackId: String, moved: String, target: String?, after: Boolean): Outcome {
        val order = books(stackId).map { it.id }
        val next = Dragging.beside(order, moved, target ?: order.lastOrNull { it != moved } ?: return Outcome.Saved, after || target == null)
        return if (next == order) Outcome.Saved else arrange(stackId, next)
    }

    private suspend fun ordered(id: String, ids: List<String>) = asked({ ids.withIndex().all { (i, it) -> shelf.saved(it)?.stackPlace == i + 1 } }) { backend.orderStack(id, ids) }

    // Taking out and apart

    /** Takes these, all of one stack, out of it. */
    suspend fun takeOut(rows: List<ShelfRow>): Outcome {
        val stackId = rows.firstNotNullOfOrNull { it.stackId } ?: return Outcome.Saved
        val name = saved?.get(stackId)
        val stood = books(stackId)
        return unstacked(rows.map { it.id }) {
            notes.show("Taken out of the stack") { back { restack(stackId, name ?: ownName(stood), stood) } }
        }
    }

    private suspend fun unstacked(ids: List<String>, told: () -> Unit = {}): Outcome {
        val out = { it: ShelfRow -> it.copy(stackId = null, stackPlace = 0) }
        return change("unstack" to ids.toSet(), ids, out) { tell ->
            asked({ ids.all { shelf.saved(it)?.stackId == null } }) { backend.unstack(ids) }
            shelf.changed(ids.toSet(), out)
            tell(told)
        }
    }

    /** The stack as it stood. One that came apart is made again. */
    private suspend fun restack(stackId: String, name: String, stood: List<ShelfBook>): Outcome = change("restack" to stackId, stood.map { it.id }) {
        // One that left your library or went elsewhere meanwhile isn't brought back.
        val ids = stood.filter { shelf.saved(it.id)?.status == it.status }.map { it.id }
        val arranged = stood.any { it.stackPlace > 0 }
        val there = shelf.books.value.orEmpty().any { it.stackId == stackId }
        if (!there && ids.size < 2) throw BackendError(400, ALONE, "Nothing to stack it with")
        val id = stacked(ids, name.takeIf { !there }, stackId.takeIf { there })
        if (!there && name.trim() != ownName(stood)) named(id, name, automatic = false)
        if (arranged) ordered(id, ids)
        shows(id, name, ids, arranged)
    }

    /** Its books stay in your library. */
    suspend fun takeApart(stackId: String): Outcome {
        val ids = books(stackId).map { it.id }
        val out = { it: ShelfRow -> if (it.stackId == stackId) it.copy(stackId = null, stackPlace = 0) else it }
        return change("apart" to stackId, ids, out) { tell ->
            asked({ ids.none { shelf.saved(it)?.stackId == stackId } }) { backend.removeStack(stackId) }
            shelf.changed(ids.toSet(), out)
            keep(saved.orEmpty() - stackId)
            tell { notes.show("Unstacked ${Words.counted(ids.size, "book")}") }
        }
    }

    /** An empty name goes back to one after its series or author. */
    suspend fun rename(stackId: String, name: String): Outcome {
        val typed = name.trim().take(LONGEST).trim().ifEmpty { null }
        val shown = stackId to (typed ?: ownName(books(stackId)))
        val what = "rename" to shown
        if (what in busy) return Outcome.Busy
        naming += shown
        draw()
        return change(what, emptyList()) {
            try {
                named(stackId, shown.second, automatic = typed == null)
            } finally {
                naming -= shown
                draw()
            }
            keep(saved.orEmpty() + shown)
            // What the website is working out is from before.
            askWebsite()
        }
    }

    private suspend fun named(stackId: String, name: String, automatic: Boolean) {
        try {
            backend.renameStack(stackId, name, automatic)
        } catch (e: BackendError) {
            if (!e.isUnsure || !ask() || saved?.get(stackId) != name) throw e
        }
    }

    // How they're all made

    private fun booksOf(ids: List<String>) = shelf.books.value.orEmpty().shelfBooks().filter { it.id in ids }

    /** Asks the database. When the answer gets lost, what your books say now decides. */
    private suspend fun asked(done: () -> Boolean, ask: suspend () -> Unit) {
        try {
            ask()
        } catch (e: BackendError) {
            if (!e.isUnsure || !shelf.refresh() || !done()) throw e
        }
    }

    /** What Undo does. When it fails, a note says so. */
    private fun back(change: suspend () -> Outcome) {
        viewModelScope.launch { (change() as? Outcome.Failed)?.let { notes.show(it.words) } }
    }

    /** One change, once those before it to stacks and to these books are saved. [shown] shows meanwhile. */
    private suspend fun change(what: Any, ids: List<String>, shown: ((ShelfRow) -> ShelfRow)? = null, work: suspend (tell: (() -> Unit) -> Unit) -> Unit): Outcome {
        // An order that comes back to one still being saved, after another, is a change of its own.
        val again = shown == null || shelf.books.value.orEmpty().all { it.id !in ids || it == shown(it) }
        if (what in busy && again) return Outcome.Busy
        busy += what
        return viewModelScope.outlasting(notes) {
            val pending = shown?.let { shelf.show(ids.toSet(), it) }
            var tell: (() -> Unit)? = null
            try {
                turn.withLock { actions.inTurn(ids.toSet()) { work { tell = it } } }
                Outcome.Saved
            } catch (e: BackendError) {
                if (e.code == BackendError.GONE) ask()
                Outcome.Failed(
                    when {
                        e.isOffline -> BookActions.OFFLINE
                        e.code == BackendError.GONE -> GONE
                        e.code == ALONE -> "The other books of that stack aren't there anymore."
                        else -> BookActions.DIDNT_SAVE
                    },
                )
            } finally {
                pending?.let(shelf::drop)
                busy -= what
            }.also {
                tell?.invoke()
                // The database has more to say: who else is in the stack, and what it's called.
                viewModelScope.launch { shelf.refresh() }
            }
        }
    }

    private fun keep(names: Map<String, String>) {
        saved = names
        draw()
        writing?.cancel()
        writing = viewModelScope.launch { copies.write(userId, COPY, all, names) }
    }

    private fun draw() {
        now.value = saved?.let { it + naming }
    }

    companion object {
        const val GONE = "That stack isn't there anymore."
        private const val COPY = "stacks"
        private const val ALONE = "alone"

        /** What the database takes. */
        const val LONGEST = 60
        private val all = MapSerializer(String.serializer(), String.serializer())
    }
}
