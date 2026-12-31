package live.bookworms.app.library

import androidx.lifecycle.ViewModel
import androidx.lifecycle.viewModelScope
import kotlinx.coroutines.CoroutineScope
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
import live.bookworms.app.data.SpineAnswer
import live.bookworms.rules.SpinePalette

/**
 * The colors of your books' covers, for their spines. The website works them out, once for each
 * cover and for everybody. They're kept on the phone, so the shelves open with them.
 */
class SpineColors(private val backend: Backend, private val books: StateFlow<List<ShelfRow>?>, private val copies: SavedCopies, private val userId: String) : ViewModel() {
    private val search = ColorSearch(viewModelScope, { backend.spineColors() }, { books.value.orEmpty() }) { copies.write(userId, COPY, all, it) }

    /** By a cover's address. */
    val palettes: StateFlow<Map<String, SpinePalette>> = search.palettes

    private val reading = viewModelScope.launch { copies.read(userId, COPY, all)?.let(search::knew) }

    /** Asks for those that are missing, a few at a time. It goes on when you leave the page. */
    fun find() = search.find(after = reading)

    private companion object {
        const val COPY = "spine colors"
        val all = MapSerializer(String.serializer(), SpinePalette.serializer())
    }
}

/** Finds the colors of these [books]' covers: [ask] answers with a few more each time, and all that are known then are [keep]t. */
internal class ColorSearch(private val scope: CoroutineScope, private val ask: suspend () -> SpineAnswer, private val books: () -> List<ShelfRow>, private val keep: suspend (Map<String, SpinePalette>) -> Unit = {}) {
    private val now = MutableStateFlow<Map<String, SpinePalette>>(emptyMap())
    val palettes: StateFlow<Map<String, SpinePalette>> = now.asStateFlow()

    private var finding: Job? = null

    /** The covers that nobody could read. */
    private var unreadable: Set<String> = emptySet()

    /** From last time. */
    fun knew(before: Map<String, SpinePalette>) {
        now.value = before + now.value
    }

    fun find(after: Job? = null) {
        if (finding?.isActive == true) return
        finding = scope.launch {
            after?.join()
            repeat(MOST_TURNS) { turn ->
                val missing = covers() - now.value.keys
                if (unreadable.containsAll(missing)) return@launch
                if (turn > 0) delay(1_000)
                val answer = try {
                    ask()
                } catch (_: BackendError) {
                    return@launch
                }
                val covers = covers()
                val known = (now.value + answer.palettes).filterKeys { it in covers }
                val more = known.keys.any { it !in now.value }
                now.value = known
                keep(known)
                if (answer.pending == 0) unreadable = missing - known.keys
                // A book that came meanwhile wasn't looked at yet.
                val asked = missing.containsAll(covers - known.keys)
                if (asked && (answer.pending == 0 || !more)) return@launch
            }
        }
    }

    /** The ones the website reads. */
    private fun covers(): Set<String> = books().mapNotNullTo(HashSet()) { row -> row.coverUrl?.takeIf { it.startsWith("https://") && it.length <= LONGEST } }

    private companion object {
        const val MOST_TURNS = 60
        const val LONGEST = 500
    }
}
