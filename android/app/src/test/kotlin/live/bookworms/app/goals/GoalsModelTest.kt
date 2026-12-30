package live.bookworms.app.goals

import java.io.File
import kotlinx.coroutines.CompletableDeferred
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.async
import kotlinx.coroutines.delay
import kotlinx.coroutines.runBlocking
import kotlinx.coroutines.withTimeout
import live.bookworms.app.MainNow
import live.bookworms.app.data.BackendError
import live.bookworms.app.data.DailyGoal
import live.bookworms.app.data.FakeBackend
import live.bookworms.app.data.ME
import live.bookworms.app.data.MyShelf
import live.bookworms.app.data.copiesIn
import live.bookworms.app.library.BookActions
import live.bookworms.app.library.MyShelves
import live.bookworms.app.library.Notes
import live.bookworms.app.library.Outcome
import live.bookworms.app.library.ShelfModel
import live.bookworms.app.library.row
import live.bookworms.app.stats.someStats
import live.bookworms.rules.FinishGoal
import live.bookworms.rules.GoalChoice
import live.bookworms.rules.GoalUnit
import live.bookworms.rules.PaceGoal
import live.bookworms.rules.PaceUnit
import live.bookworms.rules.ShelfGoal
import live.bookworms.rules.UpcomingGoal
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Rule
import org.junit.Test
import org.junit.rules.TemporaryFolder

/** Everything that changes a goal. */
class GoalsModelTest {
    @get:Rule val main = MainNow()
    @get:Rule val folder = TemporaryFolder()

    private val service = FakeBackend().apply {
        books = listOf("a", "b", "c", "d").map { row("Book $it", "reading", id = it) }
        mine = listOf(MyShelf("s1", "Cozy", null, listOf("a", "b")))
        stats = someStats.copy(upcomingGoal = UpcomingGoal(2027))
    }
    private val notes = Notes()
    private val lost = BackendError(null, "offline", "")
    private val broken = BackendError(500, "", "")
    private val books = GoalChoice(GoalUnit.Books, 30)

    private class Here(val goals: Goals, val shelf: ShelfModel, val mine: MyShelves)

    private fun opened(work: suspend CoroutineScope.(Here) -> Unit) = runBlocking {
        val copies = copiesIn(File(folder.root, "copies"))
        val shelf = main.kept(ShelfModel(service, copies, ME) { 0L })
        val mine = main.kept(MyShelves(service, shelf.books, { shelf.refresh() }, copies, ME, notes))
        shelf.load()
        mine.load()
        until { shelf.stats.value != null && mine.all.value != null }
        service.asked.clear()
        work(Here(main.kept(Goals(service, shelf, mine, notes)), shelf, mine))
    }

    private suspend fun until(what: () -> Boolean) = withTimeout(2_000) { while (!what()) delay(5) }
    private fun fails(part: String, error: BackendError) {
        service.before = { if (it.startsWith(part)) throw error }
    }

    /** It gets there, and its answer doesn't. */
    private fun loses(part: String) {
        service.after = { if (it.startsWith(part)) throw lost }
    }

    /** What was asked, without who asks for the stats in which zone. */
    private fun asked() = service.asked.map { it.substringBefore(" ").takeIf { word -> word == "stats" } ?: it }

    @Test fun `the years you changed, then what the website makes of them`() = opened { here ->
        assertEquals(Outcome.Saved, here.goals.setYears(listOf(2026 to books, 2027 to GoalChoice(GoalUnit.Pages, 5_000))))
        assertEquals(listOf("setYearGoal 2026 30 books", "setYearGoal 2027 5,000 pages", "stats"), asked())
        assertEquals(30, here.shelf.stats.value?.currentGoal?.target)
        assertEquals(GoalChoice(GoalUnit.Pages, 5_000), here.shelf.stats.value?.upcomingGoal?.goal)
        here.goals.setYears(listOf(2026 to null))
        assertNull(here.shelf.stats.value?.currentGoal)
    }

    @Test fun `nothing changes until the database said yes, and it says why not`() = opened { here ->
        fails("setYearGoal", broken)
        assertEquals(Outcome.Failed(BookActions.DIDNT_SAVE), here.goals.setYears(listOf(2026 to books)))
        assertEquals(24, here.shelf.stats.value?.currentGoal?.target)
        fails("setYearGoal", lost)
        assertEquals(Outcome.Failed(BookActions.OFFLINE), here.goals.setYears(listOf(2026 to books)))
        service.before = {}
        service.asked.clear()
        assertEquals(Outcome.Saved, here.goals.setYears(emptyList()))
        assertEquals("nothing to save is nothing to ask", emptyList<String>(), asked())
    }

    @Test fun `when the second year didn't save, the first one shows`() = opened { here ->
        fails("setYearGoal 2027", broken)
        assertTrue(here.goals.setYears(listOf(2026 to books, 2027 to books)) is Outcome.Failed)
        assertEquals(30, here.shelf.stats.value?.currentGoal?.target)
    }

    @Test fun `a lost answer is looked for before anything is said`() = opened { here ->
        loses("setYearGoal")
        assertEquals(Outcome.Saved, here.goals.setYears(listOf(2026 to books)))
        loses("saveDailyGoal")
        assertEquals(Outcome.Saved, here.goals.setDaily(DailyGoal(minutes = 45, unit = "minutes")))
        loses("setFinishBy")
        assertEquals(Outcome.Saved, here.goals.finishBy("a", "2027-01-10", remind = true))
        loses("removeFinishBy")
        assertEquals(Outcome.Saved, here.goals.anyDay("a"))
        loses("saveShelfGoal")
        assertEquals(Outcome.Saved, here.goals.useShelf("s1", "2027-03-20"))
        assertEquals(Outcome.Saved, here.goals.changeShelf("s1", listOf("c"), listOf("a"), null))
        loses("removeShelfGoal")
        assertEquals(Outcome.Saved, here.goals.dropShelf("s1"))
        loses("savePaceGoal")
        assertEquals(Outcome.Saved, here.goals.readMore(PaceGoal(PaceUnit.Pages, 18, 22, "2027-01-31")))
        loses("removePaceGoal")
        assertEquals(Outcome.Saved, here.goals.dropPace())
    }

    @Test fun `and one that never got there isn't called saved`() = opened { here ->
        service.before = { if (!it.startsWith("stats") && it != "shelves") throw lost }
        val failed = Outcome.Failed(BookActions.OFFLINE)
        assertEquals(failed, here.goals.setDaily(DailyGoal(pages = 45)))
        assertEquals(failed, here.goals.finishBy("a", "2027-01-10", remind = true))
        assertEquals(failed, here.goals.useShelf("s1", null))
        assertEquals(failed, here.goals.changeShelf("s1", listOf("c"), emptyList(), null))
        assertEquals(failed, here.goals.makeShelf("Prizes", listOf("c"), null))
        assertEquals(failed, here.goals.readMore(PaceGoal(PaceUnit.Pages, 18, 22, "2027-01-31")))
        service.stats = service.stats.copy(shelfGoals = listOf(ShelfGoal("s1")), finishGoals = listOf(FinishGoal("a", "book-a", "2027-01-10")), paceGoal = PaceGoal(PaceUnit.Pages, 18, 22, "2027-01-31"))
        assertEquals("the goal is there, and the book isn't on it", failed, here.goals.changeShelf("s1", listOf("c"), emptyList(), null))
        assertEquals(failed, here.goals.anyDay("a"))
        assertEquals(failed, here.goals.dropShelf("s1"))
        assertEquals(failed, here.goals.dropPace())
    }

    @Test fun `your day and your week, only what changed`() = opened { here ->
        assertEquals(Outcome.Saved, here.goals.setDaily(DailyGoal(pages = 25)))
        assertEquals(listOf("saveDailyGoal 25 null null null", "stats"), asked())
        assertEquals(DailyGoal(25, "pages", 30, 5), here.shelf.stats.value?.daily)
        service.asked.clear()
        assertEquals(Outcome.Saved, here.goals.setDaily(DailyGoal()))
        assertEquals(emptyList<String>(), asked())
    }

    @Test fun `a book by a day, and by any`() = opened { here ->
        here.goals.finishBy("a", "2027-01-10", remind = true)
        assertEquals("2027-01-10", here.shelf.stats.value?.finishGoals?.single()?.finishBy)
        here.goals.anyDay("a")
        assertEquals(listOf("setFinishBy a 2027-01-10 true", "stats", "removeFinishBy a", "stats"), asked())
        assertEquals(emptyList<FinishGoal>(), here.shelf.stats.value?.finishGoals)
    }

    @Test fun `with its club's day still there, yours is gone`() = opened { here ->
        service.stats = service.stats.copy(finishGoals = listOf(FinishGoal("a", "book-a", "2027-01-14", club = FinishGoal.Club("k1", "Early Birds"))))
        loses("removeFinishBy")
        assertEquals(Outcome.Saved, here.goals.anyDay("a"))
    }

    @Test fun `a book that left your library meanwhile`() = opened { here ->
        service.books = service.books.filter { it.id != "a" }
        assertEquals(Outcome.Failed(BookActions.GONE), here.goals.finishBy("a", "2027-01-10", remind = true))
        until { here.shelf.row("a") == null }
    }

    @Test fun `a new list, with its books and its goal at once`() = opened { here ->
        assertEquals(Outcome.Saved, here.goals.makeShelf("Prizes", listOf("c", "d"), "2027-03-20"))
        assertEquals(listOf("saveShelfGoal null Prizes c,d 2027-03-20", "stats", "shelves"), asked().sortedBy { listOf("save", "stats", "shelves").indexOfFirst(it::startsWith) })
        assertEquals(listOf("c", "d"), here.mine.all.value?.single { it.name == "Prizes" }?.books)
        assertEquals("2027-03-20", here.shelf.stats.value?.shelfGoals?.single()?.finishBy)
        assertEquals(Outcome.Failed("You already have a shelf with that name."), here.goals.makeShelf("cozy", listOf("c"), null))
    }

    @Test fun `a list whose answer got lost isn't made twice`() = opened { here ->
        loses("saveShelfGoal")
        assertEquals("it's looked for", Outcome.Saved, here.goals.makeShelf("Prizes", listOf("c"), null))
        assertEquals(2, service.mine.size)
        // This time it can't be looked for either.
        service.after = {
            if (it.startsWith("saveShelfGoal")) {
                service.before = { throw lost }
                throw lost
            }
        }
        assertEquals(Outcome.Failed(BookActions.OFFLINE), here.goals.makeShelf("Summer", listOf("c"), null))
        service.before = {}
        service.after = {}
        service.asked.clear()
        assertEquals("the same name again is the same list", Outcome.Saved, here.goals.makeShelf("summer", listOf("d"), "2027-03-20"))
        assertEquals(listOf("d"), service.mine.single { it.name == "Summer" }.books)
        assertEquals(3, service.mine.size)
        assertEquals("2027-03-20", service.stats.shelfGoals.last().finishBy)
        // From here on it's a list you have, like any other.
        assertEquals(Outcome.Failed("You already have a shelf with that name."), here.goals.makeShelf("Summer", listOf("a"), null))
    }

    @Test fun `a list that turns up after it was looked for is still yours`() = opened { here ->
        service.before = { if (it.startsWith("saveShelfGoal")) throw lost }
        assertEquals("it isn't there yet", Outcome.Failed(BookActions.OFFLINE), here.goals.makeShelf("Summer", listOf("c"), null))
        service.before = {}
        service.mine += MyShelf("late", "Summer", null, listOf("c"))
        assertEquals(Outcome.Saved, here.goals.makeShelf("Summer", listOf("d"), null))
        assertEquals(listOf("d"), service.mine.single { it.name == "Summer" }.books)
    }

    @Test fun `a book you picked that's gone keeps the list from being made, and says so`() = opened { here ->
        service.books = service.books.filter { it.id != "d" }
        assertEquals(Outcome.Failed(Goals.BOOK_GONE), here.goals.makeShelf("Prizes", listOf("c", "d"), null))
        assertEquals(1, service.mine.size)
        until { here.shelf.row("d") == null }
        assertEquals(Outcome.Failed(Goals.BOOK_GONE), here.goals.changeShelf("s1", listOf("d"), emptyList(), null))
    }

    @Test fun `a shelf you have takes a goal, and its books stay as they are`() = opened { here ->
        here.goals.useShelf("s1", null)
        assertEquals("saveShelfGoal s1 null null null", asked().first())
        assertEquals(listOf(ShelfGoal("s1")), here.shelf.stats.value?.shelfGoals)
        service.asked.clear()
        here.goals.changeShelf("s1", emptyList(), emptyList(), "2027-03-20")
        assertEquals("no change to its books sends none", "saveShelfGoal s1 null null 2027-03-20", asked().first())
    }

    @Test fun `changing its books starts from the shelf as it is now`() = opened { here ->
        // Put there meanwhile on another device.
        service.mine = listOf(MyShelf("s1", "Cozy", null, listOf("d", "a", "b")))
        assertEquals(Outcome.Saved, here.goals.changeShelf("s1", listOf("c"), listOf("a"), null))
        assertEquals("saveShelfGoal s1 null c,d,b null", asked().single { it.startsWith("save") })
        assertEquals(listOf("c", "d", "b"), here.mine.all.value?.single()?.books)
    }

    @Test fun `a shelf that's gone`() = opened { here ->
        service.mine = emptyList()
        service.before = { if (it.startsWith("saveShelfGoal")) throw BackendError(404, BackendError.GONE, "") }
        assertEquals(Outcome.Failed(MyShelves.GONE), here.goals.useShelf("s1", null))
        until { here.mine.all.value == emptyList<MyShelf>() }
        assertEquals(Outcome.Failed(MyShelves.GONE), here.goals.changeShelf("s1", listOf("c"), emptyList(), null))
        assertEquals(Outcome.Saved, here.goals.dropShelf("s1"))
    }

    @Test fun `reading a little more, and not anymore`() = opened { here ->
        val goal = PaceGoal(PaceUnit.Minutes, 18, 22, "2027-01-31")
        assertEquals(Outcome.Saved, here.goals.readMore(goal))
        assertEquals(goal, here.shelf.stats.value?.paceGoal)
        here.goals.dropPace()
        assertEquals(listOf("savePaceGoal minutes 18 22 2027-01-31", "stats", "removePaceGoal", "stats"), asked())
    }

    @Test fun `it goes on when the page goes away, and a note says when it failed`() = opened { here ->
        val answer = CompletableDeferred<Unit>()
        service.before = {
            if (it.startsWith("setYearGoal")) {
                answer.await()
                throw broken
            }
        }
        val saving = async { here.goals.setYears(listOf(2026 to books)) }
        until { service.asked.isNotEmpty() }
        saving.cancel()
        answer.complete(Unit)
        until { notes.now.value?.text == BookActions.DIDNT_SAVE }
    }
}
