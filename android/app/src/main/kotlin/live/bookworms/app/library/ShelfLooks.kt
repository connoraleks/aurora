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
import kotlinx.serialization.builtins.serializer
import live.bookworms.app.data.Backend
import live.bookworms.app.data.BackendError
import live.bookworms.app.data.SavedCopies
import live.bookworms.rules.ShelfLook
import live.bookworms.rules.ShelfStyle

/**
 * How your bookcase is built. It's on your account, and kept on the phone so your shelves open as
 * they were. A style shows as soon as you pick it, and goes back when it can't be saved.
 */
class ShelfLooks(private val backend: Backend, private val copies: SavedCopies, private val userId: String, private val notes: Notes) : ViewModel() {
    /** What your account has, as far as the phone knows. */
    private var saved = ShelfLook()
    private var answered = false

    /** The style you picked last, until it's saved. */
    private var picked: ShelfStyle? = null
    private var picking: Job? = null
    private var saving = false

    /** Goes up with every change, so an answer from before one is known to be old. */
    private var changes = 0
    private val turn = Mutex()

    private val drawn = MutableStateFlow(saved)
    val look: StateFlow<ShelfLook> = drawn.asStateFlow()

    private val told = MutableStateFlow<String?>(null)

    /** Why the style you picked isn't there. */
    val problem: StateFlow<String?> = told.asStateFlow()

    private val reading = viewModelScope.launch {
        val last = copies.read(userId, COPY, all) ?: return@launch
        if (!answered) keep(ShelfLook.of(last.getOrNull(0), last.getOrNull(1), last.getOrNull(2)))
    }

    /** What can't be asked stays as it was. */
    suspend fun load() {
        reading.join()
        val before = changes
        val fresh = ask() ?: return
        if (changes == before) known(fresh)
    }

    /** You saw it, or left. */
    fun told() {
        told.value = null
    }

    fun pick(style: ShelfStyle) {
        told.value = null
        if (style == drawn.value.style) return
        picked = style
        changes++
        draw()
        if (picking?.isActive != true) picking = viewModelScope.launch { turn.withLock { savePicks() } }
    }

    /** One after the other. Those you went past meanwhile aren't sent. */
    private suspend fun savePicks() {
        while (true) {
            val style = picked ?: return
            val done = try {
                backend.saveShelfStyle(style)
                saved.copy(style = style)
            } catch (e: BackendError) {
                // It may be saved all the same.
                if (e.isUnsure) ask()?.takeIf { it.style == style } else null
            }
            if (picked == style) {
                picked = null
                if (done == null) told.value = CANT
            }
            changes++
            if (done != null) known(done) else draw()
        }
    }

    /** All of it at once. It shows once it's saved. */
    suspend fun save(look: ShelfLook): Outcome {
        if (saving) return Outcome.Busy
        saving = true
        return viewModelScope.outlasting(notes) {
            try {
                turn.withLock {
                    try {
                        backend.saveShelfLook(look)
                    } catch (e: BackendError) {
                        if (!e.isUnsure || ask() != look) return@withLock Outcome.Failed(if (e.isOffline) BookActions.OFFLINE else BookActions.DIDNT_SAVE)
                    }
                    changes++
                    told.value = null
                    known(look)
                    Outcome.Saved
                }
            } finally {
                saving = false
            }
        }
    }

    /** Null when it can't be asked. */
    private suspend fun ask(): ShelfLook? = try {
        backend.shelfLook()
    } catch (_: BackendError) {
        null
    }

    private suspend fun known(look: ShelfLook) {
        answered = true
        keep(look)
        copies.write(userId, COPY, all, listOf(look.style.key, look.back.key, look.edge.key))
    }

    private fun keep(look: ShelfLook) {
        saved = look
        draw()
    }

    private fun draw() {
        drawn.value = picked?.let { saved.copy(style = it) } ?: saved
    }

    private companion object {
        const val COPY = "shelf-look"
        const val CANT = "Couldn't change your shelves. Try again."
        val all = ListSerializer(String.serializer())
    }
}
