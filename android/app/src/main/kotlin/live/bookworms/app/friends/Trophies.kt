package live.bookworms.app.friends

import androidx.lifecycle.ViewModel
import androidx.lifecycle.viewModelScope
import java.time.Duration
import java.time.Instant
import kotlinx.coroutines.delay
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.launch
import live.bookworms.app.data.BackendError
import live.bookworms.app.data.TrophyBackend
import live.bookworms.app.library.Notes
import live.bookworms.app.library.Outcome
import live.bookworms.app.library.outlasting
import live.bookworms.app.library.twice
import live.bookworms.app.library.unlessOffline
import live.bookworms.rules.Achievements
import live.bookworms.rules.Unlock


/**
 * What you do with your achievements, and the new ones, which show moments after what earned them
 * (AchievementCenter on the iPhone). Your page and the trophies page ask for all of them.
 */
class Trophies(private val backend: TrophyBackend, private val notes: Notes, private val now: () -> Instant = Instant::now) : ViewModel() {
    /** What shows over everything. */
    sealed interface Card {
        /** One you just earned, with [more] to come. */
        data class One(val unlock: Unlock, val more: Boolean) : Card

        /** All that you had earned before there were achievements. */
        data class Summary(val unlocks: List<Unlock>) : Card
    }

    private val times = MutableStateFlow(0)

    /** How often they changed, by you or because you earned one: whoever shows them asks again. */
    val changed: StateFlow<Int> = times.asStateFlow()

    private var saving = false

    /** Those in front as the page still showed them at the last pin, and as they are since. */
    private var since: Pair<List<String>, List<String>>? = null

    private var queue = emptyList<Unlock>()
    private var before = emptyList<Unlock>()
    private val up = MutableStateFlow<Card?>(null)
    val card: StateFlow<Card?> = up.asStateFlow()

    /** Shown already. The database says one until it's marked as seen. */
    private val announced = HashSet<String>()
    private var asking = false
    private var again = false
    private var askedAt: Instant? = null

    init {
        viewModelScope.launch { notes.saves.collect { check() } }
    }

    /** Something was saved that may have earned you one. A few quick ones are one question, and one during a question gets another after it. */
    fun check() {
        again = true
        if (asking) return
        asking = true
        viewModelScope.launch {
            while (again) {
                delay(WAIT_MS)
                again = false
                ask()
            }
            asking = false
        }
    }

    /** The app came to the front, where others may have earned you one: with a cheer, or a reply. */
    fun cameBack() {
        if (askedAt.let { it == null || Duration.between(it, now()) >= GAP }) check()
    }

    private suspend fun ask() {
        askedAt = now()
        val fresh = try {
            backend.newTrophies().filter { it.id !in announced }
        } catch (_: BackendError) {
            // The next change asks again.
            return
        }
        if (fresh.isEmpty()) return
        announced += fresh.map { it.id }
        val (old, new) = fresh.partition { it.backfilled }
        before = before + old
        queue = queue + new
        times.value++
        draw()
    }

    private fun draw() {
        up.value = if (before.isNotEmpty()) Card.Summary(before) else queue.firstOrNull()?.let { Card.One(it, more = queue.size > 1) }
    }

    /** Closes the card that's up. After the last one they're all marked as seen, on your other devices too. */
    fun dismiss() {
        when (up.value) {
            null -> return
            is Card.Summary -> before = emptyList()
            is Card.One -> queue = queue.drop(1)
        }
        draw()
        if (up.value == null) viewModelScope.launch {
            try {
                backend.trophiesSeen()
            } catch (_: BackendError) {
                // They show once more the next time the app opens.
            }
        }
    }

    /** Has one stand in front, or not anymore. [pinned] are those that do now, in their order. */
    suspend fun pin(key: String, on: Boolean, pinned: List<String>): Outcome {
        if (saving) return Outcome.Busy
        val others = (since?.takeIf { it.first == pinned }?.second ?: pinned) - key
        if (on && others.size >= Achievements.FRONT) return Outcome.Failed("You can pin three. Unpin one first.")
        saving = true
        return viewModelScope.outlasting(notes) {
            try {
                val front = if (on) others + key else others
                twice { backend.pinTrophies(front) }
                since = pinned to front
                times.value++
                Outcome.Saved
            } catch (e: BackendError) {
                Outcome.Failed("Couldn't pin that. Try again.".unlessOffline(e))
            } finally {
                saving = false
            }
        }
    }

    private companion object {
        /** Long enough for a few quick taps to be one question, too short to notice. */
        const val WAIT_MS = 250L
        val GAP: Duration = Duration.ofSeconds(20)
    }
}
