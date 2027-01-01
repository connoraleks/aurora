package live.bookworms.app.clubs

import java.time.Instant
import java.time.ZoneOffset
import kotlinx.coroutines.CompletableDeferred
import kotlinx.coroutines.runBlocking
import live.bookworms.app.MainNow
import live.bookworms.app.data.BackendError
import live.bookworms.app.data.ClubGoalsBackend
import live.bookworms.rules.ClubRole
import live.bookworms.app.data.FakeBackend
import live.bookworms.app.data.GoalRow
import live.bookworms.app.data.ME
import live.bookworms.app.data.copiesIn
import live.bookworms.app.friends.FriendStore
import live.bookworms.app.library.Notes
import live.bookworms.app.library.Old
import live.bookworms.app.library.Outcome
import live.bookworms.rules.ClubGoal
import live.bookworms.rules.ClubGoal.Kind
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Rule
import org.junit.Test
import org.junit.rules.TemporaryFolder

/** What the page of a club's goal knows, and setting it. */
class ClubGoalModelTest {
    @get:Rule val main = MainNow()
    @get:Rule val folder = TemporaryFolder()

    private val service = FakeBackend().withGoal()
    private val notes = Notes()
    private val copies by lazy { copiesIn(folder.root) }
    private val friends by lazy { main.kept(FriendStore(service, copies, ME, notes) { service.itIs }) }
    private val clubs by lazy { main.kept(ClubStore(service, copies, ME, notes) { service.itIs }) }
    private val club by lazy { main.kept(ClubModel(service, clubs, copies, ME, "tide") { ZoneOffset.UTC }) }
    private fun model(year: Int? = null) = main.kept(ClubGoalModel(service, club, friends, "tide", year, notes) { service.itIs })
    private val lost = BackendError(null, "offline", "")
    private val slow = BackendError(504, "timeout", "")
    private val broken = BackendError(500, "XX000", "no")

    private fun opened(year: Int? = null, at: String = "2026-07-01T12:00:00Z", work: suspend (ClubGoalModel) -> Unit) = runBlocking {
        service.itIs = Instant.parse(at)
        clubs.load()
        val model = model(year).apply { load() }
        service.asked.clear()
        work(model)
    }

    private fun fails(part: String, error: BackendError) { service.before = { if (it.startsWith(part)) throw error } }
    private fun loses(part: String) { service.after = { if (it.startsWith(part)) throw slow } }
    private val ClubGoalModel.goal get() = page.value.row?.goal?.let { "${it.target} ${it.kind.key} in ${it.year}" }
    private val ClubGoalModel.next get() = page.value.next?.let { row -> "${row.year}: ${row.goal?.target}" }
    private fun role(role: ClubRole) {
        service.clubs = service.clubs.map { if (it.id == "tide") it.copy(role = role) else it }
        service.clubPages = service.clubPages.mapValues { (_, club) -> club.copy(role = role) }
    }

    @Test fun `this year's, and who adds to it`() = opened { model ->
        assertEquals("60 books in 2026", model.goal)
        assertNull("it isn't December", model.next)
        assertEquals(listOf("Ana Reyes" to 9, "Leo Park" to 5, "Sam Rivers" to 4), model.page.value.leaders.map { (who, amount) -> who.name to amount })
        assertNull(model.page.value.old)
    }

    @Test fun `the year asked for, when it has one`() {
        service.withGoal(SIXTY, GoalRow(2025, ClubGoal.Goal(Kind.Books, 40, 41, 2025), members = 4))
        opened(2025) { assertEquals("40 books in 2025", it.goal) }
        opened(2024) { assertEquals("60 books in 2026", it.goal) }
    }

    @Test fun `next year's in December, for who can set it or once it's set`() {
        opened(at = "2026-12-20T12:00:00Z") { model ->
            assertEquals("60 books in 2026", model.goal)
            assertEquals("2027: null", model.next)
        }
        role(ClubRole.Member)
        opened(at = "2026-12-20T12:00:00Z") { assertNull(it.next) }
        service.goals = mapOf("tide" to listOf(SIXTY, PAGES))
        opened(at = "2026-12-20T12:00:00Z") { assertEquals("2027: 50000", it.next) }
        // Without one for this year it's about next year's, which then isn't next.
        service.goals = mapOf("tide" to listOf(PAGES))
        opened(at = "2026-12-20T12:00:00Z") { model -> assertEquals("50000 pages in 2027" to null, model.goal to model.next) }
        // A link to a year that's over has no other under it.
        service.goals = mapOf("tide" to listOf(GoalRow(2025, ClubGoal.Goal(Kind.Books, 40, 41, 2025)), SIXTY, PAGES))
        opened(2025, "2026-12-20T12:00:00Z") { model -> assertEquals("40 books in 2025" to null, model.goal to model.next) }
    }

    @Test fun `who you blocked and who left aren't named, at once`() = opened { model ->
        service.blockedIds += "leo"
        friends.load()
        assertEquals(listOf("Ana Reyes", "Sam Rivers"), model.page.value.leaders.map { it.first.name })
        service.clubPages += "tide" to service.clubPages.getValue("tide").let { it.copy(members = it.members.filter { one -> one.userId != "ana" }) }
        club.load()
        assertEquals(listOf("Sam Rivers"), model.page.value.leaders.map { it.first.name })
    }

    @Test fun `what can't be asked stays as it was`() {
        service.withGoal(SIXTY, PAGES)
        opened(at = "2026-12-20T12:00:00Z") { model ->
            fails("clubGoal tide 2027", broken)
            model.load()
            assertEquals("next year's is beside it", "2027: 50000" to null, model.next to model.page.value.old)
            fails("clubGoal tide now", lost)
            model.load()
            assertEquals("60 books in 2026" to Old.Offline, model.goal to model.page.value.old)
            fails("clubGoal tide now", broken)
            model.load()
            assertEquals(Old.Failed, model.page.value.old)
            service.before = {}
            model.load()
            assertNull(model.page.value.old)
        }
    }

    @Test fun `the year asked for that couldn't be isn't passed off as another`() = opened(2025) { model ->
        val fresh = model(2024)
        fails("clubGoal tide 2024", broken)
        fresh.load()
        assertEquals(null to Old.Failed, fresh.goal to fresh.page.value.old)
        assertEquals("60 books in 2026", model.goal)
    }

    @Test fun `an older answer doesn't take a newer one's place`() = opened { model ->
        val wait = CompletableDeferred<Unit>()
        service.after = { if (it == "clubGoal tide now") wait.await() }
        main.launch { model.load() }
        service.after = {}
        assertEquals(Outcome.Saved, model.set(2026, Kind.Books, 70))
        wait.complete(Unit)
        assertEquals("70 books in 2026", model.goal)
    }

    @Test fun `sets, changes and takes one away`() = opened { model ->
        assertEquals(Outcome.Saved, model.set(2026, Kind.Books, 70))
        assertEquals("70 books in 2026", model.goal)
        assertEquals(Outcome.Saved, model.set(2026, Kind.Pages, 9_000))
        assertEquals("9000 pages in 2026", model.goal)
        assertEquals(Outcome.Saved, model.set(2026, Kind.Pages, null))
        assertNull(model.goal)
        assertEquals(emptyList<Any>(), model.page.value.leaders)
    }

    @Test fun `it's so also when nobody can say how far it is now`() {
        service.withGoal(SIXTY, PAGES)
        opened(at = "2026-12-20T12:00:00Z") { model ->
            fails("clubGoal", lost)
            assertEquals(Outcome.Saved, model.set(2026, Kind.Books, 70))
            assertEquals("70 books in 2026" to 18, model.goal to model.page.value.row?.goal?.progress)
            assertEquals(3, model.page.value.leaders.size)
            assertEquals(Outcome.Saved, model.set(2026, Kind.Pages, 9_000))
            assertEquals("another kind counts anew", 0 to 0, model.page.value.row?.goal?.progress to model.page.value.leaders.size)
            assertEquals(Outcome.Saved, model.set(2027, Kind.Books, 24))
            assertEquals("2027: 24", model.next)
            assertEquals(Outcome.Saved, model.set(2027, Kind.Books, null))
            assertEquals("2027: null", model.next)
        }
    }

    @Test fun `a lost answer is looked up`() = opened { model ->
        loses("setClubGoal")
        assertEquals(Outcome.Saved, model.set(2026, Kind.Books, 70))
        assertEquals(Outcome.Saved, model.set(2026, Kind.Books, null))
        service.after = {}
        fails("setClubGoal", slow)
        assertEquals("it isn't there", Outcome.Failed("Couldn't save the goal. Try again."), model.set(2026, Kind.Books, 80))
        service.goals = mapOf("tide" to listOf(SIXTY))
        assertEquals("it's still there", Outcome.Failed("Couldn't remove the goal. Try again."), model.set(2026, Kind.Books, null))
        assertEquals("60 books in 2026", model.goal)
        fails("", lost)
        assertEquals(Outcome.Failed("You're offline. Check your connection and try again."), model.set(2026, Kind.Books, 80))
    }

    @Test fun `says what the database won't have`() = opened { model ->
        role(ClubRole.Member)
        assertEquals(Outcome.Failed("Only the club's owner or an admin can set its goal."), model.set(2026, Kind.Books, 70))
        assertEquals("the button goes too", false, model.page.value.row?.canEdit)
        fails("setClubGoal", BackendError(400, ClubGoalsBackend.NOT_THAT, "a goal can be set for this year or next"))
        assertEquals(Outcome.Failed("That goal can't be saved."), model.set(2026, Kind.Books, 70))
    }

    @Test fun `one change at a time`() = opened { model ->
        val wait = CompletableDeferred<Unit>()
        service.before = { if (it.startsWith("setClubGoal")) wait.await() }
        var first: Outcome? = null
        main.launch { first = model.set(2026, Kind.Books, 70) }
        assertEquals(Outcome.Busy, model.set(2026, Kind.Books, 80))
        wait.complete(Unit)
        assertEquals(Outcome.Saved, first)
        assertEquals(listOf("setClubGoal tide 2026 books 70"), service.asked.filter { it.startsWith("set") })
    }

    @Test fun `nothing of it stays once you're out of the club`() = opened { model ->
        service.clubs = service.clubs.filter { it.id != "tide" }
        assertEquals("which is said already", Outcome.Busy, model.set(2026, Kind.Books, 70))
        assertEquals(KnownGoal(), model.page.value)
    }

    @Test fun `a club you aren't in has none`() = opened { model ->
        service.clubs = service.clubs.filter { it.id != "tide" }
        model.load()
        assertEquals(KnownGoal(), model.page.value)
        assertEquals(true, club.page.value.gone)
    }
}
