package live.bookworms.app.news

import androidx.lifecycle.ViewModel
import androidx.lifecycle.viewModelScope
import java.time.Instant
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.launch
import live.bookworms.app.data.BackendError
import live.bookworms.app.data.NewsBackend
import live.bookworms.rules.News
import live.bookworms.rules.NewsDay
import live.bookworms.rules.NewsUpdate

/** Everything that came out, a day at a time. */
sealed interface NewsList {
    data object Loading : NewsList
    data object Failed : NewsList
    data class Days(val days: List<NewsDay>) : NewsList
}

/** What's new (WhatsNew on the iPhone): told once on a phone after an update, and all of it whenever you ask. */
class NewsModel(private val backend: NewsBackend, private val phone: ThisPhone, private val now: () -> Instant = Instant::now) : ViewModel() {
    private val waits = MutableStateFlow<NewsUpdate?>(null)

    /** Something is new, and waits for a quiet moment. */
    val waiting: StateFlow<NewsUpdate?> = waits.asStateFlow()
    private val tells = MutableStateFlow<NewsUpdate?>(null)

    /** What is being told now. */
    val telling: StateFlow<NewsUpdate?> = tells.asStateFlow()
    private val all = MutableStateFlow<NewsList>(NewsList.Loading)
    val list: StateFlow<NewsList> = all.asStateFlow()
    private var asked = false
    private var loading = false

    /** Once while the app is open, or once more when no answer came. */
    suspend fun look() {
        if (asked) return
        asked = true
        var known = false
        try {
            val answer = backend.news()
            waits.value = News.update(News.toShow(answer.releases, phone.seenNews(), answer.joinedAt, phone.builtAt, now()))
            known = true
        } catch (_: BackendError) {
        } finally {
            // Also when you left the app before the answer came.
            asked = known
        }
    }

    /** It's told, so it counts as seen. */
    fun tell() {
        val update = waits.value ?: return
        waits.value = null
        tells.value = update
        saw(update.id)
    }

    fun close() {
        tells.value = null
    }

    /** All of it, for its own page. Whoever opens that needs no telling. */
    fun load() {
        if (loading) return
        loading = true
        if (all.value == NewsList.Failed) all.value = NewsList.Loading
        viewModelScope.launch {
            try {
                val releases = News.inBuild(backend.news().releases, phone.builtAt, now())
                all.value = NewsList.Days(News.byDay(releases))
                waits.value = null
                releases.firstOrNull()?.let { saw(it.id) }
            } catch (_: BackendError) {
                if (all.value !is NewsList.Days) all.value = NewsList.Failed
            } finally {
                loading = false
            }
        }
    }

    private fun saw(id: String) {
        viewModelScope.launch { phone.sawNews(id) }
    }
}
