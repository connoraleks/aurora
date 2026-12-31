package live.bookworms.app.friends

import androidx.lifecycle.ViewModel
import androidx.lifecycle.viewModelScope
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import live.bookworms.app.data.BackendError
import live.bookworms.app.data.TrophyBackend
import live.bookworms.app.library.Notes
import live.bookworms.app.library.Outcome
import live.bookworms.app.library.outlasting
import live.bookworms.app.library.twice
import live.bookworms.app.library.unlessOffline
import live.bookworms.rules.Achievements


/** What you do with your achievements. Your page and the trophies page ask for them. */
class Trophies(private val backend: TrophyBackend, private val notes: Notes) : ViewModel() {
    private val times = MutableStateFlow(0)

    /** How often they changed: whoever shows them asks again. */
    val changed: StateFlow<Int> = times.asStateFlow()

    private var saving = false

    /** Has one stand in front, or not anymore. [pinned] are those that do now, in their order. */
    suspend fun pin(key: String, on: Boolean, pinned: List<String>): Outcome {
        if (saving) return Outcome.Busy
        val others = pinned - key
        if (on && others.size >= Achievements.FRONT) return Outcome.Failed("You can pin three. Unpin one first.")
        saving = true
        return viewModelScope.outlasting(notes) {
            try {
                twice { backend.pinTrophies(if (on) others + key else others) }
                times.value++
                Outcome.Saved
            } catch (e: BackendError) {
                Outcome.Failed("Couldn't pin that. Try again.".unlessOffline(e))
            } finally {
                saving = false
            }
        }
    }
}
