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
import kotlinx.serialization.builtins.ListSerializer
import kotlinx.serialization.builtins.MapSerializer
import kotlinx.serialization.builtins.serializer
import live.bookworms.app.data.Backend
import live.bookworms.app.data.BackendError
import live.bookworms.app.data.SavedCopies
import live.bookworms.rules.BookTags
import live.bookworms.rules.TagIndex

/**
 * Your tags on your books, last time's first. Like [ShelfModel], a change shows at once and lies
 * over what the database last said until its answer is in. When an answer gets lost, the tags are
 * asked for again before anything is said.
 *
 * A change goes on when the page that asked for it goes away, [notes] then say if it fails, and
 * ends when you sign out.
 */
class TagStore(private val backend: Backend, private val copies: SavedCopies, private val userId: String, private val notes: Notes? = null) : ViewModel() {
    private data class Change(val id: String, val tag: String, val on: Boolean) {
        val what = Triple(id, BookTags.key(tag), on)
    }

    private val now = MutableStateFlow<TagIndex?>(null)

    /** Null until they're known. */
    val index: StateFlow<TagIndex?> = now.asStateFlow()

    /** As the database last said. */
    private var saved: TagIndex? = null
    private val waiting = mutableListOf<Change>()
    private val turns = HashMap<String, Mutex>()

    private var asking: Job? = null
    private var writing: Job? = null

    private val reading = viewModelScope.launch {
        copies.read(userId, COPY, all)?.let { copy -> if (saved == null) put(BookTags.index(copy)) }
    }

    /** What can't be asked stays as it was. */
    suspend fun load() {
        asking?.cancel()
        viewModelScope.launch {
            reading.join()
            ask()
        }.also { asking = it }.join()
    }

    /** False when it can't be asked. */
    private suspend fun ask(): Boolean {
        val fresh = try {
            backend.tags()
        } catch (_: BackendError) {
            return false
        }
        put(BookTags.index(fresh))
        keepCopy().join()
        return true
    }

    suspend fun add(id: String, tag: String): Outcome = change(Change(id, tag, on = true)) { backend.addTag(id, tag) }
    suspend fun remove(id: String, tag: String): Outcome = change(Change(id, tag, on = false)) { backend.removeTag(id, tag) }

    private suspend fun change(change: Change, save: suspend () -> Unit): Outcome {
        if (waiting.any { it.what == change.what }) return Outcome.Busy
        waiting += change
        draw()
        return viewModelScope.outlasting(notes) {
            try {
                turns.getOrPut(change.id) { Mutex() }.withLock { settled(change, save) }
            } finally {
                waiting -= change
                draw()
            }
        }
    }

    private suspend fun settled(change: Change, save: suspend () -> Unit): Outcome {
        try {
            save()
        } catch (e: BackendError) {
            // It may have arrived all the same.
            if (!e.isUnsure || !ask() || (change.what.second in saved?.on(change.id).orEmpty().map(BookTags::key)) != change.on) {
                return Outcome.Failed(if (e.isOffline) BookActions.OFFLINE else BookActions.DIDNT_SAVE)
            }
            return Outcome.Saved
        }
        saved?.let { put(it.with(change.id, change.tag, change.on)) }
        keepCopy()
        // A load that's under way may have asked before this was saved.
        if (asking?.isActive == true) viewModelScope.launch { load() }
        return Outcome.Saved
    }

    private fun put(index: TagIndex) {
        saved = index
        draw()
    }

    private fun draw() {
        now.value = saved?.let { waiting.fold(it) { index, change -> index.with(change.id, change.tag, change.on) } }
    }

    private fun keepCopy(): Job {
        writing?.cancel()
        val index = saved
        return viewModelScope.launch { if (index != null) copies.write(userId, COPY, all, index.byBook) }.also { writing = it }
    }

    private companion object {
        const val COPY = "tags"
        val all = MapSerializer(String.serializer(), ListSerializer(String.serializer()))
    }
}
