package live.bookworms.app.stats

import androidx.lifecycle.ViewModel
import androidx.lifecycle.viewModelScope
import java.time.LocalDate
import java.time.ZoneId
import kotlinx.coroutines.Job
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.flow.drop
import kotlinx.coroutines.flow.update
import kotlinx.coroutines.launch
import live.bookworms.app.data.BackendError
import live.bookworms.app.data.ReadingHistory
import live.bookworms.app.data.StatsBackend
import live.bookworms.app.library.BookActions
import live.bookworms.app.library.Outcome
import live.bookworms.app.library.ShelfModel
import live.bookworms.rules.HistoryCalendar

/** Your log by month, a day at a time. Months you've seen are kept until something is logged. It opens on [startDay], or today without one. */
class HistoryModel(
    private val backend: StatsBackend,
    private val shelf: ShelfModel,
    private val actions: BookActions,
    startDay: String?,
    private val zone: () -> ZoneId = ZoneId::systemDefault,
    today: () -> String = { LocalDate.now(zone()).toString() },
) : ViewModel() {
    /** [today] is the phone's own word until the website's comes, and [first] the month of your first entry. [problem] is why an entry is still there. */
    data class State(
        val month: String,
        val today: String,
        val first: String? = null,
        val problem: String? = null,
        internal val chosen: String? = null,
        internal val months: Map<String, ReadingHistory> = emptyMap(),
        internal val lost: Set<String> = emptySet(),
        internal val deleted: Set<Long> = emptySet(),
    ) {
        /** The month that shows, once it's here. */
        val history: ReadingHistory? = months[month]?.let { deleted.fold(it, ReadingHistory::without) }
        val failed: Boolean = history == null && month in lost
        val picked: String = HistoryCalendar.dayToShow(month, today, history?.days?.lastOrNull()?.date, chosen)
        val day: ReadingHistory.Day? = history?.day(picked)
        val atToday: Boolean = picked == today

        /** The months the arrows lead to, where there are any. */
        val before: String? = if (first != null && month > first) HistoryCalendar.add(month, -1) else null
        val after: String? = if (month < HistoryCalendar.month(today)) HistoryCalendar.add(month, 1) else null
    }

    private val state = MutableStateFlow(
        today().let { today ->
            // A day it can't show opens today.
            val asked = startDay?.takeIf { it <= today && runCatching { LocalDate.parse(it) }.isSuccess }
            State(HistoryCalendar.month(asked ?: today), today, chosen = asked)
        },
    )
    val now: StateFlow<State> = state.asStateFlow()

    private val asking = HashMap<String, Job>()

    init {
        follow()
        // Something may have been logged, and then other months can count differently too.
        viewModelScope.launch {
            shelf.loads.drop(1).collect {
                asking.values.forEach(Job::cancel)
                asking.clear()
                state.update { was -> was.copy(months = was.months.filterKeys { it == was.month }) }
                ask(state.value.month)
            }
        }
    }

    fun show(month: String) = turn(month, null)

    fun toToday() = state.value.today.let { turn(HistoryCalendar.month(it), it) }

    fun pick(day: String) = state.update { it.copy(chosen = day) }

    /** The month that shows, with the day you came for. */
    fun retry() = state.value.let { turn(it.month, it.chosen) }

    /** Pulled down: the month comes again. */
    suspend fun refresh() = ask(state.value.month).join()

    /** You read the problem. */
    fun told() = state.update { it.copy(problem = null) }

    private fun turn(month: String, day: String?) {
        state.update { it.copy(month = month, chosen = day, lost = it.lost - month) }
        follow()
    }

    /** Asks for the month that shows, and once that's here for the one before it, so the arrow finds it ready. */
    private fun follow() {
        val now = state.value
        val next = if (now.month !in now.months) now.month else now.before?.takeIf { it !in now.months }
        if (next != null) ask(next)
    }

    private fun ask(month: String): Job = asking[month]?.takeIf { it.isActive } ?: viewModelScope.launch { if (load(month) != null) follow() }.also { asking[month] = it }

    /** An answer is kept under its own month, whichever shows by now. Null when none came. */
    private suspend fun load(month: String): ReadingHistory? {
        val fresh = try {
            backend.history(month, zone())
        } catch (_: BackendError) {
            state.update { it.copy(lost = it.lost + month) }
            return null
        }
        state.update { was ->
            val now = HistoryCalendar.month(fresh.today)
            val shows = when {
                // Past midnight, or on a phone whose clock is wrong, this month may be another one.
                was.month > now || was.chosen == null && was.month == HistoryCalendar.month(was.today) -> now
                was.month == month -> fresh.month
                else -> was.month
            }
            was.copy(month = shows, today = fresh.today, first = fresh.firstMonth, months = was.months + (fresh.month to fresh), lost = was.lost - month - fresh.month)
        }
        return fresh
    }

    /** Takes an entry off a book's log. It's gone at once, and comes back when it wasn't deleted. */
    fun delete(shelfId: String, entry: Long) {
        val month = state.value.month
        state.update { it.copy(deleted = it.deleted + entry, problem = null) }
        viewModelScope.launch {
            // A book that was added elsewhere isn't known here yet.
            val row = shelf.row(shelfId) ?: shelf.refresh().let { shelf.row(shelfId) }
            val failed = (if (row == null) Outcome.Failed(BookActions.DIDNT_SAVE) else actions.deleteLog(row, entry)) as? Outcome.Failed ?: return@launch
            // When no answer came it may be gone all the same, and your history knows.
            val fresh = load(month)
            if (fresh == null || fresh.days.any { day -> day.books.any { book -> book.entries.any { it.id == entry } } }) state.update { it.copy(deleted = it.deleted - entry, problem = failed.words) }
        }
    }
}
