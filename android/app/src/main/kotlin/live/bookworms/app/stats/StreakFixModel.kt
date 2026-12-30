package live.bookworms.app.stats

import androidx.lifecycle.ViewModel
import androidx.lifecycle.viewModelScope
import java.time.ZoneId
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.SharingStarted
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.combine
import kotlinx.coroutines.flow.stateIn
import kotlinx.coroutines.flow.update
import kotlinx.coroutines.launch
import live.bookworms.app.data.BackendError
import live.bookworms.app.data.ReadingStats
import live.bookworms.app.data.StatsBackend
import live.bookworms.app.library.ShelfModel
import live.bookworms.rules.FixDay
import live.bookworms.rules.FixState
import live.bookworms.rules.FixWeek
import live.bookworms.rules.StreakFix

/** Marks a missed day as read, or takes that back. A day shows it once the database said so. */
class StreakFixModel(private val backend: StatsBackend, private val shelf: ShelfModel, private val zone: () -> ZoneId = ZoneId::systemDefault) : ViewModel() {
    /** [working] is the day that's on its way. */
    data class State(val week: FixWeek? = null, val working: String? = null, val problem: String? = null)

    /** Days the database changed since the numbers in [on] came. */
    private class Changed(val on: ReadingStats?, val days: Map<String, FixState>)

    private val changed = MutableStateFlow(Changed(null, emptyMap()))
    private val working = MutableStateFlow<String?>(null)
    private val problem = MutableStateFlow<String?>(null)

    val now: StateFlow<State> = combine(shelf.stats, changed, working, problem) { stats, changed, working, problem -> State(week(stats, changed), working, problem) }
        .stateIn(viewModelScope, SharingStarted.Eagerly, State(week(shelf.stats.value, changed.value)))

    private fun week(stats: ReadingStats?, changed: Changed): FixWeek? {
        val week = stats?.streakFix ?: return null
        if (changed.on !== stats) return week
        val days = week.days.map { day -> changed.days[day.date]?.let { day.copy(state = it) } ?: day }
        fun fixed(days: List<FixDay>) = days.count { it.state == FixState.Fixed }
        return FixWeek(days, (week.left + fixed(week.days) - fixed(days)).coerceAtLeast(0))
    }

    /** A tap on a [day]: a missed one is marked, a fixed one is missed again. One at a time. */
    fun turn(day: FixDay) {
        if (working.value != null || day.state == FixState.Read) return
        val to = if (day.state == FixState.Missed) FixState.Fixed else FixState.Missed
        working.value = day.date
        problem.value = null
        viewModelScope.launch {
            try {
                if (to == FixState.Fixed) backend.fixDay(day.date, zone()) else backend.unfixDay(day.date)
                changed.update { was ->
                    val on = shelf.stats.value
                    Changed(on, (if (was.on === on) was.days else emptyMap()) + (day.date to to))
                }
                shelf.askStats()
            } catch (error: BackendError) {
                // When no answer came it may be done all the same, and your numbers know.
                val done = error.isUnsure && shelf.askStats() && shelf.stats.value?.streakFix?.days?.any { it.date == day.date && it.state == to } == true
                if (!done) problem.value = StreakFix.error(error.message.orEmpty())
            } finally {
                working.value = null
            }
        }
    }
}
