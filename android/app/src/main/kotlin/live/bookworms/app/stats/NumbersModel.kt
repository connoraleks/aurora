package live.bookworms.app.stats

import androidx.lifecycle.ViewModel
import java.time.ZoneId
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.flow.update
import live.bookworms.app.data.BackendError
import live.bookworms.app.data.StatsBackend
import live.bookworms.app.friends.NumbersReader
import live.bookworms.app.library.Old
import live.bookworms.rules.ReaderNumbers

/**
 * Your books in numbers, each year you've looked at (NumbersMemory on the iPhone). The page of the
 * books behind a number, and the numbers on the way back, are there at once and then ask again.
 */
class NumbersModel(private val backend: StatsBackend, private val reader: String? = null, private val zone: () -> ZoneId = ZoneId::systemDefault) : ViewModel() {
    private var theirs: NumbersModel? = null

    /** Somebody else's, or these without one. Of the others only the last you looked at are remembered. */
    fun of(reader: NumbersReader?): NumbersModel =
        if (reader == null) this else theirs?.takeIf { it.reader == reader.id } ?: NumbersModel(backend, reader.id, zone).also { theirs = it }

    /** Nothing of [readerId]'s stays. */
    fun forget(readerId: String) {
        if (theirs?.reader == readerId) theirs = null
    }

    /** A scope is "all" or a year, and null is the website's own pick. */
    data class State(
        private val pages: Map<String, ReaderNumbers> = emptyMap(),
        /** What each scope that was asked for was answered with: a year may have no book left. */
        private val answered: Map<String?, String> = emptyMap(),
        private val lost: Map<String?, Old> = emptyMap(),
        /** They don't share their library with you. */
        val hidden: Boolean = false,
    ) {
        fun page(scope: String?): ReaderNumbers? = pages[answered[scope] ?: scope]

        /** Why the last answer didn't come. */
        fun lost(scope: String?): Old? = lost[scope]

        internal fun with(asked: String?, page: ReaderNumbers) = page.numbers.scope.param.let { State(pages + (it to page), answered + (asked to it)) }

        internal fun without(asked: String?, why: Old) = copy(lost = lost + (asked to why))
    }

    private val state = MutableStateFlow(State())
    val now: StateFlow<State> = state.asStateFlow()

    /** False when no answer came. What was there stays, unless they don't share it anymore. */
    suspend fun load(scope: String?): Boolean = try {
        val fresh = backend.numbers(scope, zone(), reader)
        state.update { it.with(scope, fresh) }
        true
    } catch (e: BackendError) {
        state.update { if (e.status == NOT_SHARED) State(hidden = true) else it.without(scope, if (e.status == null) Old.Offline else Old.Failed) }
        false
    }
}

/** The website's answer when you may not see somebody's library. */
private const val NOT_SHARED = 404
