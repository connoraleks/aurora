package live.bookworms.app.home

import androidx.lifecycle.ViewModel
import androidx.lifecycle.viewModelScope
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.launch
import kotlinx.serialization.builtins.ListSerializer
import kotlinx.serialization.builtins.serializer
import live.bookworms.app.data.BackendError
import live.bookworms.app.data.GoalsBackend
import live.bookworms.app.data.SavedCopies
import live.bookworms.app.library.Notes
import live.bookworms.app.library.Outcome
import live.bookworms.app.library.outlasting
import live.bookworms.rules.HomeOrder

/**
 * Home as you arranged it. It's on your account, so the iPhone and the website show the same, and
 * kept on the phone so Home opens as it was.
 */
class HomeCards(private val backend: GoalsBackend, private val copies: SavedCopies, private val userId: String, val notes: Notes) : ViewModel() {
    private var answered = false
    private var saving = false

    /** Goes up with every save, so an answer from before one is known to be old. */
    private var changes = 0

    private val arranged = MutableStateFlow(HomeOrder())

    /** The usual one until yours is [known]. */
    val order: StateFlow<HomeOrder> = arranged.asStateFlow()

    private val has = MutableStateFlow(false)

    /** Whether your account has ever said how you have it. */
    val known: StateFlow<Boolean> = has.asStateFlow()

    private val reading = viewModelScope.launch {
        val last = copies.read(userId, COPY, lines) ?: return@launch
        if (!answered) keep(last.home())
    }

    /** What can't be asked stays as it was. */
    suspend fun load() {
        reading.join()
        val before = changes
        val fresh = ask() ?: return
        if (changes == before) known(fresh)
    }

    /** It shows once it's saved. */
    suspend fun save(order: HomeOrder): Outcome {
        if (saving) return Outcome.Busy
        saving = true
        return viewModelScope.outlasting(notes) {
            try {
                backend.saveHomeOrder(order)
                changes++
                known(order)
                Outcome.Saved
            } catch (e: BackendError) {
                changes++
                // It may be saved all the same.
                if (e.isUnsure && ask() == order) {
                    known(order)
                    Outcome.Saved
                } else {
                    Outcome.Failed(CANT)
                }
            } finally {
                saving = false
            }
        }
    }

    /** Null when it can't be asked. */
    private suspend fun ask(): HomeOrder? = try {
        backend.homeOrder()
    } catch (_: BackendError) {
        null
    }

    private suspend fun known(order: HomeOrder) {
        answered = true
        keep(order)
        copies.write(userId, COPY, lines, order.kept())
    }

    private fun keep(order: HomeOrder) {
        arranged.value = order
        has.value = true
    }

    private companion object {
        const val COPY = "home-order"
        const val CANT = "Couldn't save your Home. Check your connection and try again."
        val lines = ListSerializer(String.serializer())
    }
}

/** The order and what's switched off, each in one line. */
internal fun HomeOrder.kept(): List<String> = listOf(order.joinToString(",") { it.key }, hidden.joinToString(",") { it.key })

internal fun List<String>.home(): HomeOrder = HomeOrder.of(getOrNull(0).orEmpty().split(","), getOrNull(1).orEmpty().split(","))
