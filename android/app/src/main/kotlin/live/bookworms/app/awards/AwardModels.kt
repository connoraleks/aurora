package live.bookworms.app.awards

import android.os.SystemClock
import androidx.compose.runtime.getValue
import androidx.lifecycle.ViewModel
import androidx.lifecycle.viewModelScope
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.flow.update
import live.bookworms.app.data.AwardAnswer
import live.bookworms.app.data.AwardSummary
import live.bookworms.app.data.Backend
import live.bookworms.app.data.BackendError
import live.bookworms.app.discover.SuggestionParts
import live.bookworms.app.discover.Suggestions

data class AwardsNow(
    /** Null until they come. */
    val awards: List<AwardSummary>? = null,
    val failed: Boolean = false,
)

/** Every award. They're asked for each time the page comes up, so a book you just finished counts. */
class AwardsModel(private val backend: Backend) : ViewModel() {
    private val now = MutableStateFlow(AwardsNow())
    val state: StateFlow<AwardsNow> = now.asStateFlow()

    suspend fun load() {
        try {
            val awards = backend.awards()
            now.value = AwardsNow(awards)
        } catch (_: BackendError) {
            now.update { it.copy(failed = it.awards == null) }
        }
    }
}

/** What's picked on an award's page. Null is the website's own first choice. */
data class AwardChoice(val category: String? = null, val winners: Boolean = false, val decade: Int? = null)

/** One award: a decade of it year by year, or all who won it. */
class AwardModel(private val backend: Backend, parts: SuggestionParts, slug: String, category: String? = null, decade: Int? = null, clock: () -> Long = SystemClock::elapsedRealtime) : ViewModel() {
    private val picked = MutableStateFlow(AwardChoice(category, decade = decade))
    val choice: StateFlow<AwardChoice> = picked.asStateFlow()

    private val answer = MutableStateFlow<AwardAnswer?>(null)

    /** What the award is, and what there is to pick. It stays while other books are on their way. */
    val award: StateFlow<AwardAnswer?> = answer.asStateFlow()

    val list = Suggestions(viewModelScope, parts, clock) {
        val now = picked.value
        backend.award(slug, now.category, now.winners, now.decade).also { answer.value = it }.rows
    }

    fun show(winners: Boolean) = pick(picked.value.copy(winners = winners))
    fun decade(decade: Int) = pick(picked.value.copy(decade = decade))

    /** Its newest decade: another prize may not go as far back. */
    fun prize(category: String) = pick(picked.value.copy(category = category, decade = null))

    private fun pick(choice: AwardChoice) {
        if (choice == picked.value) return
        picked.value = choice
        list.load(anew = true)
    }
}
