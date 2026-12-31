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
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.JsonElement
import kotlinx.serialization.json.JsonPrimitive
import live.bookworms.app.data.Backend
import live.bookworms.app.data.BackendError
import live.bookworms.app.data.Bookcase
import live.bookworms.app.data.SavedCopies
import live.bookworms.rules.Keepsake
import live.bookworms.rules.KeepsakeSpot
import live.bookworms.rules.Keepsakes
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

    /** Keepsakes you moved or put away, until each is saved, in the order you did. */
    private val asked = mutableListOf<Change>()

    /** Goes up with every change, so an answer from before one is known to be old. */
    private var changes = 0
    private val turn = Mutex()

    /** How often your account was asked, and which of those times is the newest that was answered. */
    private var asks = 0
    private var newest = 0

    private val drawn = MutableStateFlow(saved)
    val look: StateFlow<ShelfLook> = drawn.asStateFlow()

    private val has = MutableStateFlow<List<Keepsake>?>(null)

    /** The keepsakes your stamps come with. Null until your account has answered. */
    val earned: StateFlow<List<Keepsake>?> = has.asStateFlow()

    private val whole = MutableStateFlow(0)

    /** How often a look was saved as a whole, or a keepsake put away: your page has it too. */
    val wholes: StateFlow<Int> = whole.asStateFlow()

    private val told = MutableStateFlow<String?>(null)

    /** Why the style you picked isn't there. */
    val problem: StateFlow<String?> = told.asStateFlow()

    private val reading = viewModelScope.launch {
        val last = copies.read(userId, COPY, all) ?: return@launch
        if (!answered) keep(ShelfLook.of(last.getOrNull(0), last.getOrNull(1), last.getOrNull(2), last.getOrNull(3).json(), last.getOrNull(4).json()))
    }

    /** What can't be asked stays as it was, and then this says false. */
    suspend fun load(): Boolean {
        reading.join()
        val before = changes
        val mine = ++asks
        val fresh = ask() ?: return false
        // One that was asked earlier and answers later would take back a stamp you got in between.
        if (mine < newest) return true
        newest = mine
        has.value = fresh.earned
        if (changes == before) known(fresh.look)
        return true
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
                if (e.isUnsure) ask()?.look?.takeIf { it.style == style } else null
            }
            if (picked == style) {
                picked = null
                if (done == null) told.value = CANT
            }
            changes++
            if (done != null) known(done) else draw()
        }
    }

    /** Stands a keepsake somewhere else at once, or lets it find its own shelf again. */
    suspend fun move(keepsake: Keepsake, spot: KeepsakeSpot?): Outcome = change(
        "Couldn't move the ${keepsake.name()}. Try again.", Change { it.moving(keepsake, spot) },
    ) { backend.moveKeepsake(keepsake, spot) }

    suspend fun putAway(keepsake: Keepsake): Outcome = change(
        "Couldn't put the ${keepsake.name()} away. Try again.", Change { it.copy(keepsakes = it.keepsakes - keepsake) },
    ) { backend.putAway(keepsake) }.also { if (it == Outcome.Saved) whole.value++ }

    /** Sets out one whose stamp you have, behind the others. */
    suspend fun setOut(keepsake: Keepsake): Outcome {
        val had = look.value
        if (keepsake in had.keepsakes) return Outcome.Saved
        // The stamp may be newer than what's known here, and the database looks at it anyway.
        val out = when (val set = Keepsakes.toggled(had.keepsakes, keepsake, earned.value.orEmpty() + keepsake)) {
            is Keepsakes.Toggled.Out -> set.keepsakes
            is Keepsakes.Toggled.Refused -> return Outcome.Failed(set.why)
        }
        val saved = save(had.copy(keepsakes = out), had.keepsakes)
        return if (saved is Outcome.Failed && saved.words != BookActions.OFFLINE) Outcome.Failed("Couldn't change your keepsakes. Try again.") else saved
    }

    /** Each waits its turn, and one that can't be saved goes back while those after it stay. */
    private suspend fun change(failed: String, change: Change, work: suspend () -> Unit): Outcome = viewModelScope.outlasting(notes) {
        asked += change
        changes++
        draw()
        try {
            turn.withLock {
                try {
                    work()
                } catch (e: BackendError) {
                    if (!e.isUnsure || ask()?.look?.let { it == change.on(it) } != true) return@withLock Outcome.Failed(failed)
                }
                asked -= change
                known(change.on(saved))
                Outcome.Saved
            }
        } finally {
            asked -= change
            changes++
            draw()
        }
    }

    /** All of it at once. It shows once it's saved. Which keepsakes are out is left as it is unless you changed them from [before], and where they stand always is. */
    suspend fun save(look: ShelfLook, before: List<Keepsake>? = null): Outcome {
        if (saving) return Outcome.Busy
        saving = true
        return viewModelScope.outlasting(notes) {
            try {
                turn.withLock {
                    val out = try {
                        backend.saveShelfLook(look, before)?.filter { it in has.value.orEmpty() || it in look.keepsakes } ?: saved.keepsakes
                    } catch (e: BackendError) {
                        val fresh = if (e.isUnsure) ask()?.look else null
                        fresh?.takeIf { it == look.copy(keepsakes = before?.let { had -> Keepsakes.shown(it.keepsakes, had, look.keepsakes) } ?: it.keepsakes, spots = it.spots) }?.keepsakes
                            ?: return@withLock Outcome.Failed(if (e.isOffline) BookActions.OFFLINE else BookActions.DIDNT_SAVE)
                    }
                    changes++
                    told.value = null
                    known(look.copy(keepsakes = out, spots = saved.spots))
                    whole.value++
                    Outcome.Saved
                }
            } finally {
                saving = false
            }
        }
    }

    /** Null when it can't be asked. */
    private suspend fun ask(): Bookcase? = try {
        backend.bookcase()
    } catch (_: BackendError) {
        null
    }

    private suspend fun known(look: ShelfLook) {
        answered = true
        keep(look)
        copies.write(userId, COPY, all, listOf(look.style.key, look.back.key, look.edge.key, JsonArray(look.keepsakes.map { JsonPrimitive(it.key) }).toString(), Keepsakes.json(look.spots).toString()))
    }

    private fun keep(look: ShelfLook) {
        saved = look
        draw()
    }

    private fun draw() {
        drawn.value = asked.fold(picked?.let { saved.copy(style = it) } ?: saved) { look, change -> change.on(look) }
    }

    private fun interface Change {
        fun on(look: ShelfLook): ShelfLook
    }

    private fun Keepsake.name() = label.lowercase()

    /** As it was kept. A copy from an earlier version has none. */
    private fun String?.json(): JsonElement? = this?.let { runCatching { Json.parseToJsonElement(it) }.getOrNull() }

    private companion object {
        const val COPY = "shelf-look"
        const val CANT = "Couldn't change your shelves. Try again."
        val all = ListSerializer(String.serializer())
    }
}
