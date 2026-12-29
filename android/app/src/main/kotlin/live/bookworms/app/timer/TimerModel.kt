package live.bookworms.app.timer

import androidx.lifecycle.ViewModel
import androidx.lifecycle.viewModelScope
import java.time.Duration
import java.time.Instant
import kotlinx.coroutines.async
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.launch
import kotlinx.coroutines.sync.Mutex
import kotlinx.coroutines.sync.withLock
import live.bookworms.app.data.Backend
import live.bookworms.app.data.BackendError
import live.bookworms.app.data.RunningTimer
import live.bookworms.app.data.ShelfRow
import live.bookworms.app.library.Notes
import live.bookworms.rules.Days
import live.bookworms.rules.ReadingTimer

val RunningTimer.isPaused: Boolean get() = pausedAt != null

/** Seconds read so far. */
fun RunningTimer.elapsed(now: Instant): Int = ReadingTimer.elapsed(Days.instant(startedAt), pausedAt?.let(Days::instant), pausedSeconds, now)

/**
 * The reading timer. It's on your account, so one you started on the website or another phone is
 * here too, and it runs on while the app is closed. What you tap shows at once. When it didn't
 * save, what the account has shows again, and [notes] says so.
 */
class TimerModel(private val backend: Backend, val notes: Notes, private val clock: () -> Instant = Instant::now) : ViewModel() {
    private val shown = MutableStateFlow<RunningTimer?>(null)
    val now: StateFlow<RunningTimer?> = shown.asStateFlow()

    /** As the account last said. */
    private var known: RunningTimer? = null
    private val turn = Mutex()

    /** Counts what was tapped: an answer to anything but the last says nothing about now. */
    private var taps = 0

    fun time(): Instant = clock()

    /** Asks the account. Without an answer it stays as it is. */
    suspend fun refresh() {
        val tap = taps
        val fresh = try {
            backend.timer()
        } catch (_: BackendError) {
            return
        }
        if (tap != taps) return
        known = fresh
        shown.value = fresh
    }

    /** Times a book from now on. If you were timing another one, that ends. */
    suspend fun start(row: ShelfRow) {
        if (shown.value?.shelfId == row.id) return
        change(RunningTimer(row.id, row.bookId, row.book.title, row.book.authors.firstOrNull(), clock().toString(), null, 0), "Couldn't start the timer. Check your connection.") { backend.startTimer(row.id) }
    }

    suspend fun pause() {
        val timer = shown.value?.takeIf { !it.isPaused } ?: return
        change(timer.copy(pausedAt = clock().toString()), "Couldn't pause the timer.") { backend.pauseTimer() }
    }

    suspend fun resume() {
        val timer = shown.value ?: return
        val since = timer.pausedAt ?: return
        val pause = Duration.between(Days.instant(since), clock()).seconds.coerceAtLeast(0).toInt()
        change(timer.copy(pausedAt = null, pausedSeconds = timer.pausedSeconds + pause), "Couldn't start the timer again.") { backend.resumeTimer() }
    }

    suspend fun discard() {
        if (shown.value != null) change(null, "Couldn't discard the timer.") { backend.discardTimer() }
    }

    /** The minutes a log of this copy would get from the timer, if that's what is being timed. */
    fun minutes(shelfId: String): Int? = shown.value?.takeIf { it.shelfId == shelfId }?.let { ReadingTimer.minutes(it.elapsed(clock())) }

    /** Its time is in a log now, so it ends. */
    fun logged(shelfId: String) {
        if (shown.value?.shelfId == shelfId) viewModelScope.launch { discard() }
    }

    /** The model's own, so it goes on when the page that asked goes away. */
    private suspend fun change(to: RunningTimer?, failed: String, save: suspend () -> Unit) {
        val tap = ++taps
        shown.value = to
        viewModelScope.async {
            turn.withLock {
                try {
                    save()
                    known = to
                } catch (_: BackendError) {
                    // The answer may be all that got lost.
                    val fresh = try {
                        backend.timer()
                    } catch (_: BackendError) {
                        known
                    }
                    known = fresh
                    if (tap == taps) shown.value = fresh
                    if (fresh?.shelfId != to?.shelfId || fresh?.isPaused != to?.isPaused) notes.show(failed)
                }
            }
            refresh()
        }.await()
    }
}
