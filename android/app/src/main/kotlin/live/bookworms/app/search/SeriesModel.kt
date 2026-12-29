package live.bookworms.app.search

import androidx.compose.foundation.layout.size
import androidx.compose.runtime.getValue
import androidx.lifecycle.ViewModel
import androidx.lifecycle.viewModelScope
import kotlinx.coroutines.Job
import kotlinx.coroutines.cancel
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.flow.update
import kotlinx.coroutines.launch
import live.bookworms.app.data.Backend
import live.bookworms.app.data.BackendError
import live.bookworms.rules.ComicIssue
import live.bookworms.rules.ComicSeries

data class SeriesNow(
    /** Null until the first come. */
    val issues: List<ComicIssue>? = null,
    /** The trades of yours that have some of them, by issue. */
    val inTrades: Map<String, String> = emptyMap(),
    val hasMore: Boolean = false,
    val loading: Boolean = false,
    /** Why the last ones asked for didn't come. */
    val failed: String? = null,
) {
    /** How many there are, when that's known. */
    fun count(series: ComicSeries): Int? = if (hasMore) series.issueCount else issues?.size
}

/** A comic's run, whose issues come a page at a time. */
class SeriesModel(private val backend: Backend, val series: ComicSeries) : ViewModel() {
    private val now = MutableStateFlow(SeriesNow())
    val state: StateFlow<SeriesNow> = now.asStateFlow()
    private var page = 0
    private var asking: Job? = null

    init {
        load()
    }

    /** From its first issue. */
    fun load(): Job = ask(1)

    fun more() {
        if (!now.value.loading) ask(page + 1)
    }

    private fun ask(wanted: Int): Job {
        asking?.cancel()
        now.update { it.copy(loading = true, failed = null) }
        return viewModelScope.launch {
            try {
                val answer = backend.comicIssues(series, wanted)
                page = wanted
                now.update {
                    val before = if (wanted == 1) SeriesNow() else it
                    SeriesNow((before.issues.orEmpty() + answer.issues).distinctBy(ComicIssue::metronId), answer.inTrades + before.inTrades, answer.hasMore)
                }
            } catch (e: BackendError) {
                now.update { it.copy(loading = false, failed = e.forReader ?: "Couldn't load this series. Try again in a minute.") }
            }
        }.also { asking = it }
    }
}
