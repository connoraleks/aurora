package live.bookworms.app.stats

import androidx.lifecycle.ViewModel
import java.time.ZoneId
import kotlinx.coroutines.coroutineScope
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.launch
import live.bookworms.app.data.BackendError
import live.bookworms.app.data.StatsBackend
import live.bookworms.rules.BookSpeed
import live.bookworms.rules.NumbersTeaser
import live.bookworms.rules.QuickRead

/** What Stats asks for beside your numbers. Without one of them the page shows without it. */
class StatsExtras(private val backend: StatsBackend, private val zone: () -> ZoneId = ZoneId::systemDefault) : ViewModel() {
    private val fast = MutableStateFlow<List<BookSpeed>?>(null)
    private val quick = MutableStateFlow<List<QuickRead>>(emptyList())
    private val few = MutableStateFlow<NumbersTeaser?>(null)

    /** Your pages an hour for each book, the latest first. Null until they're known. */
    val speeds: StateFlow<List<BookSpeed>?> = fast.asStateFlow()
    val quickest: StateFlow<List<QuickRead>> = quick.asStateFlow()

    /** A few lines of your books in numbers. */
    val teaser: StateFlow<NumbersTeaser?> = few.asStateFlow()

    /** None waits for another, and one that doesn't come leaves what was there. */
    suspend fun load() = coroutineScope {
        launch { into(fast) { backend.readingSpeeds() } }
        launch { into(quick) { backend.quickestReads() } }
        launch { into(few) { backend.numbersTeaser(zone()) } }
        Unit
    }

    private suspend fun <T> into(kept: MutableStateFlow<T>, ask: suspend () -> T) {
        try {
            kept.value = ask()
        } catch (_: BackendError) {
            // Beside the point of the page, which says so itself when there's no connection.
        }
    }
}
