package live.bookworms.app.stats

import androidx.lifecycle.ViewModel
import java.time.ZoneId
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.flow.update
import live.bookworms.app.data.BackendError
import live.bookworms.app.data.StatsBackend
import live.bookworms.app.library.Old
import live.bookworms.rules.ReaderNumbers

/**
 * Your books in numbers, each year you've looked at (NumbersMemory on the iPhone). The page of the
 * books behind a number, and the numbers on the way back, are there at once and then ask again.
 */
class NumbersModel(private val backend: StatsBackend, private val zone: () -> ZoneId = ZoneId::systemDefault) : ViewModel() {
    /** A scope is "all" or a year, and null is the website's own pick. */
    data class State(
        private val pages: Map<String, ReaderNumbers> = emptyMap(),
        /** What each scope that was asked for was answered with: a year may have no book left. */
        private val answered: Map<String?, String> = emptyMap(),
        private val lost: Map<String?, Old> = emptyMap(),
    ) {
        fun page(scope: String?): ReaderNumbers? = pages[answered[scope] ?: scope]

        /** Why the last answer didn't come. */
        fun lost(scope: String?): Old? = lost[scope]

        internal fun with(asked: String?, page: ReaderNumbers) = page.numbers.scope.param.let { State(pages + (it to page), answered + (asked to it)) }

        internal fun without(asked: String?, why: Old) = copy(lost = lost + (asked to why))
    }

    private val state = MutableStateFlow(State())
    val now: StateFlow<State> = state.asStateFlow()

    /** False when no answer came. What was there stays. */
    suspend fun load(scope: String?): Boolean = try {
        val fresh = backend.numbers(scope, zone())
        state.update { it.with(scope, fresh) }
        true
    } catch (e: BackendError) {
        state.update { it.without(scope, if (e.status == null) Old.Offline else Old.Failed) }
        false
    }
}
