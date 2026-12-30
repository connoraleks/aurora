package live.bookworms.app.library

import androidx.lifecycle.ViewModel
import androidx.lifecycle.viewModelScope
import kotlinx.coroutines.Job
import kotlinx.coroutines.delay
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.launch
import kotlinx.serialization.builtins.MapSerializer
import kotlinx.serialization.builtins.serializer
import live.bookworms.app.data.Backend
import live.bookworms.app.data.BackendError
import live.bookworms.app.data.SavedCopies
import live.bookworms.app.data.ShelfRow
import live.bookworms.rules.SpinePalette

/**
 * The colors of your books' covers, for their spines. The website works them out, once for each
 * cover and for everybody. They're kept on the phone, so the shelves open with them.
 */
class SpineColors(private val backend: Backend, private val books: StateFlow<List<ShelfRow>?>, private val copies: SavedCopies, private val userId: String) : ViewModel() {
    private val now = MutableStateFlow<Map<String, SpinePalette>>(emptyMap())

    /** By a cover's address. */
    val palettes: StateFlow<Map<String, SpinePalette>> = now.asStateFlow()

    private val reading = viewModelScope.launch { copies.read(userId, COPY, all)?.let { copy -> now.value = copy + now.value } }

    private var finding: Job? = null

    /** The covers that nobody could read. */
    private var unreadable: Set<String> = emptySet()

    /** Asks for those that are missing, a few at a time. It goes on when you leave the page. */
    fun find() {
        if (finding?.isActive == true) return
        finding = viewModelScope.launch {
            reading.join()
            repeat(MOST_TURNS) { turn ->
                val missing = covers() - now.value.keys
                if (unreadable.containsAll(missing)) return@launch
                if (turn > 0) delay(1_000)
                val answer = try {
                    backend.spineColors()
                } catch (_: BackendError) {
                    return@launch
                }
                val covers = covers()
                val known = (now.value + answer.palettes).filterKeys { it in covers }
                val more = known.keys.any { it !in now.value }
                now.value = known
                copies.write(userId, COPY, all, known)
                if (answer.pending == 0) unreadable = missing - known.keys
                // A book that came meanwhile wasn't looked at yet.
                val asked = missing.containsAll(covers - known.keys)
                if (asked && (answer.pending == 0 || !more)) return@launch
            }
        }
    }

    /** The ones the website reads. */
    private fun covers(): Set<String> = books.value.orEmpty().mapNotNullTo(HashSet()) { row -> row.coverUrl?.takeIf { it.startsWith("https://") && it.length <= LONGEST } }

    private companion object {
        const val COPY = "spine colors"
        const val MOST_TURNS = 60
        const val LONGEST = 500
        val all = MapSerializer(String.serializer(), SpinePalette.serializer())
    }
}
