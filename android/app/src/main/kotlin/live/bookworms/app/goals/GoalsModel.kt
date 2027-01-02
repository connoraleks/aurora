package live.bookworms.app.goals

import androidx.lifecycle.ViewModel
import androidx.lifecycle.viewModelScope
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.sync.Mutex
import kotlinx.coroutines.sync.withLock
import live.bookworms.app.data.BackendError
import live.bookworms.app.data.DailyGoal
import live.bookworms.app.data.GoalsBackend
import live.bookworms.app.data.MyShelf
import live.bookworms.app.data.ReadingStats
import live.bookworms.app.library.BookActions
import live.bookworms.app.library.MyShelves
import live.bookworms.app.library.Notes
import live.bookworms.app.library.Outcome
import live.bookworms.app.library.ShelfModel
import live.bookworms.app.library.outlasting
import live.bookworms.app.library.twice
import live.bookworms.app.library.unlessOffline
import live.bookworms.rules.GoalChoice
import live.bookworms.rules.PaceGoal

/**
 * The only thing that changes your goals. They come with your stats, so a change shows once the
 * database said yes and the website has worked them out again. When an answer gets lost, the stats
 * say whether it was saved. One change at a time.
 *
 * A change goes on when the page that asked for it goes away, and ends when you sign out.
 */
class Goals(private val backend: GoalsBackend, private val shelf: ShelfModel, private val mine: MyShelves, val notes: Notes) : ViewModel() {
    private val turn = Mutex()

    /** Your own shelves, some of which you want to read. Null until they're known. */
    val shelves: StateFlow<List<MyShelf>?> get() = mine.all

    suspend fun askShelves() = mine.load()

    /** Names of which nobody could say whether their list got made, each with the shelves there were before. */
    private val unsure = HashMap<String, Set<String>>()

    /** The goals of these years, or none. A year whose goal is null has it taken away. */
    suspend fun setYears(goals: List<Pair<Int, GoalChoice?>>): Outcome {
        if (goals.isEmpty()) return Outcome.Saved
        return saving({ stats -> goals.all { (year, goal) -> stats.goalFor(year) == goal } }) { for ((year, goal) in goals) backend.setYearGoal(year, goal) }
    }

    /** Puts Home's card for this year's goal away. It's back when that didn't save. */
    suspend fun closePrompt(year: Int): Outcome {
        shelf.askForGoal(year, ask = false)
        return viewModelScope.outlasting(notes) {
            try {
                twice { backend.closeGoalPrompt(year) }
                Outcome.Saved
            } catch (e: BackendError) {
                shelf.askForGoal(year, ask = true)
                Outcome.Failed(BookActions.DIDNT_SAVE.unlessOffline(e))
            }
        }
    }

    /** With only what changed in it. */
    suspend fun setDaily(goal: DailyGoal): Outcome {
        if (goal == DailyGoal()) return Outcome.Saved
        return saving({ it.daily == goal.over(it.daily) }) { backend.saveDailyGoal(goal) }
    }

    /** The day to finish a copy by. */
    suspend fun finishBy(shelfId: String, day: String, remind: Boolean): Outcome =
        saving({ stats -> stats.finishGoals.any { it.userBookId == shelfId && it.club == null && it.finishBy == day && it.remind == remind } }) { backend.setFinishBy(shelfId, day, remind) }

    /** A club's day stays. */
    suspend fun anyDay(shelfId: String): Outcome =
        saving({ stats -> stats.finishGoals.none { it.userBookId == shelfId && it.club == null } }) { backend.removeFinishBy(shelfId) }

    /** Makes a shelf with these copies on it, and a goal to read them. */
    suspend fun makeShelf(name: String, books: List<String>, finishBy: String?): Outcome = shelves {
        val key = name.lowercase()
        val earlier = unsure[key]
        val before = earlier ?: mine.all.value.orEmpty().mapTo(HashSet()) { it.id }
        fun List<MyShelf>.made() = find { it.id !in before && it.name.equals(name, ignoreCase = true) }
        try {
            backend.saveShelfGoal(null, name, books, finishBy)
        } catch (e: BackendError) {
            // It may have been made all the same, now or the time before, and a second one isn't what you asked for.
            if (!e.isUnsure && (e.code != TAKEN || earlier == null)) throw e
            // Not finding it now doesn't settle it: it can still be on its way.
            unsure[key] = before
            val made = mine.refresh()?.made() ?: throw e
            // The time before you may have picked other books.
            if (!e.isUnsure) backend.saveShelfGoal(made.id, null, books, finishBy)
        }
        unsure -= key
    }

    /** Whether this shelf is one [makeShelf] made without hearing so. Saving under its name again is then the same list. */
    fun mayBeMade(shelf: MyShelf): Boolean = unsure[shelf.name.lowercase()]?.let { shelf.id !in it } == true

    /** A goal to read what's on a shelf you have. */
    suspend fun useShelf(shelf: String, finishBy: String?): Outcome = changeShelf(shelf, emptyList(), emptyList(), finishBy)

    /** Its goal, with these copies [added] and [removed]. */
    suspend fun changeShelf(shelf: String, added: List<String>, removed: List<String>, finishBy: String?): Outcome = shelves(shelf) {
        // From the shelf as it is now: what was put there meanwhile on another device stays.
        val books = if (added.isEmpty() && removed.isEmpty()) null else {
            val now = (mine.refresh() ?: mine.all.value.orEmpty()).find { it.id == shelf } ?: throw BackendError(404, BackendError.GONE, "No such shelf")
            added.filter { it !in now.books } + (now.books - removed.toSet())
        }
        try {
            backend.saveShelfGoal(shelf, null, books, finishBy)
        } catch (e: BackendError) {
            val now = if (e.isUnsure && this.shelf.askStats()) mine.refresh()?.find { it.id == shelf } else null
            val saved = now != null && (books == null || now.books.toSet() == books.toSet()) && this.shelf.stats.value?.shelfGoals.orEmpty().any { it.shelfId == shelf && it.finishBy == finishBy }
            if (!saved) throw e
        }
    }

    /** The shelf and its books stay. */
    suspend fun dropShelf(shelf: String): Outcome = saving({ stats -> stats.shelfGoals.none { it.shelfId == shelf } }) { backend.removeShelfGoal(shelf) }

    suspend fun readMore(goal: PaceGoal): Outcome = saving({ it.paceGoal == goal }) { backend.savePaceGoal(goal) }

    suspend fun dropPace(): Outcome = saving({ it.paceGoal == null }) { backend.removePaceGoal() }

    /** A change that's done once [save] is through, or once your stats say it [arrived]. */
    private suspend fun saving(arrived: (ReadingStats) -> Boolean, save: suspend () -> Unit): Outcome = change {
        try {
            save()
            shelf.askStats()
            Outcome.Saved
        } catch (e: BackendError) {
            if (e.code == BackendError.GONE) shelf.refresh()
            // Also after a refusal: the first of two years can be in.
            val known = shelf.askStats()
            if (e.isUnsure && known && shelf.stats.value?.let(arrived) == true) Outcome.Saved else Outcome.Failed(why(e, BookActions.GONE))
        }
    }

    /** A change that also changes your shelves. [shelf] is the one it's about, unless it makes one. */
    private suspend fun shelves(shelf: String? = null, save: suspend () -> Unit): Outcome = change {
        try {
            save()
            this.shelf.askStats()
            mine.load()
            Outcome.Saved
        } catch (e: BackendError) {
            if (e.code != BackendError.GONE) return@change Outcome.Failed(why(e, ""))
            // The answer doesn't tell a book that's gone from a shelf that is.
            val now = mine.refresh()
            this.shelf.refresh()
            Outcome.Failed(if (shelf != null && now?.any { it.id == shelf } != true) MyShelves.GONE else BOOK_GONE)
        }
    }

    private suspend fun change(work: suspend () -> Outcome): Outcome = viewModelScope.outlasting(notes) { turn.withLock { work() } }

    private fun why(e: BackendError, gone: String): String = when {
        e.isOffline -> BookActions.OFFLINE
        e.code == BackendError.GONE -> gone
        e.code == TAKEN -> "You already have a shelf with that name."
        // The database's own sentence.
        e.code == SAID -> e.message ?: BookActions.DIDNT_SAVE
        else -> BookActions.DIDNT_SAVE
    }

    companion object {
        const val BOOK_GONE = "A book you picked isn't in your library anymore. Save again to go on without it."
        private const val TAKEN = "23505"
        private const val SAID = "P0001"
    }
}

/** With what it leaves as it was taken from [was]. */
private fun DailyGoal.over(was: DailyGoal) = DailyGoal(pages ?: was.pages, unit ?: was.unit, minutes ?: was.minutes, weekDays ?: was.weekDays)

/** The goal a year has, this one or the next. */
internal fun ReadingStats.goalFor(year: Int): GoalChoice? =
    if (year == upcomingGoal?.year) upcomingGoal.goal else if (year == today.take(4).toInt()) currentGoal?.let { GoalChoice(it.unit, it.target) } else null
