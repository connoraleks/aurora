package live.bookworms.app.friends

import java.time.Duration
import java.time.Instant
import java.time.ZoneOffset
import kotlinx.coroutines.CompletableDeferred
import kotlinx.coroutines.async
import kotlinx.coroutines.runBlocking
import live.bookworms.app.MainNow
import live.bookworms.app.data.BackendError
import live.bookworms.app.data.FakeBackend
import live.bookworms.app.data.LeagueBackend
import live.bookworms.app.data.ME
import live.bookworms.app.data.copiesIn
import live.bookworms.app.library.BookActions
import live.bookworms.app.library.Notes
import live.bookworms.app.library.Old
import live.bookworms.app.library.Outcome
import live.bookworms.rules.DuelMetric
import live.bookworms.rules.DuelStatus
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Rule
import org.junit.Test
import org.junit.rules.TemporaryFolder

/** Your week in the league and your duels, as every page has them. */
class LeagueStoreTest {
    @get:Rule val main = MainNow()
    @get:Rule val folder = TemporaryFolder()

    private val service = FakeBackend().withLeague()
    private var time: Instant = NOON
    private val friends by lazy { FriendStore(service, copiesIn(folder.root), ME, Notes()) { time } }
    private val league by lazy { LeagueStore(service, friends, ME, Notes(), { ZoneOffset.UTC }) { time } }
    private val known get() = league.known.value
    private val lost = BackendError(504, "timeout", "")
    private val offline = BackendError(null, "offline", "")
    private val broken = BackendError(500, "XX000", "no")

    private fun refuses(part: String, error: BackendError) { service.before = { if (it.startsWith(part)) throw error } }
    private fun loses(part: String) { service.after = { if (it.startsWith(part)) throw lost } }
    private fun sent(part: String) = service.asked.filter { it.startsWith(part) }
    private fun here(places: List<live.bookworms.app.data.LeaguePlace>?) = places?.map { it.person.id }
    private fun duels() = known.duels?.map { it.duel.id }

    @Test fun `this week and your duels, and last week once it's asked for`() = runBlocking {
        assertEquals(KnownLeague(), known)
        league.load()
        assertEquals(true, known.joined)
        assertEquals(listOf("ana", ME, "leo"), here(known.places))
        assertEquals(listOf("d-asks"), known.invitations(ME).map { it.duel.id })
        assertEquals(listOf("d-race"), known.running(ME).map { it.duel.id })
        assertEquals(listOf("d-won"), known.results.map { it.duel.id })
        assertNull(known.last)
        league.loadLast()
        assertEquals(listOf(ME, "leo", "ana"), here(known.last))
        assertEquals(listOf("league 0", "duels", "league 1"), service.asked.filter { it.startsWith("league") || it == "duels" })
    }

    @Test fun `yours that waits for an answer is among what's running`() = runBlocking {
        service.duels = listOf(service.duel("d", "ana", status = DuelStatus.Pending, mine = null, theirs = null))
        league.load()
        assertEquals(0 to 1, known.invitations(ME).size to known.running(ME).size)
        assertEquals("only one that's on counts", "League · 2nd of 3 this week" to "120 points · Challenge a friend to a duel", known.line(ME)!!.let { it.title to it.detail })
    }

    @Test fun `the line says where you are, once that's known`() = runBlocking {
        refuses("duels", broken)
        assertNull(known.line(ME))
        refuses("", offline)
        league.load()
        assertEquals("there's a way in also when it can't be asked", "League and duels" to "Connect to see the league", known.line(ME)?.let { it.title to it.detail })
        refuses("league", broken)
        league.load(force = true)
        assertEquals("with what is known", "A friend challenged you to a duel" to true, known.line(ME)?.let { it.detail to it.answer })
        service.duels = emptyList()
        league.load(force = true)
        assertEquals("Couldn't load the league" to false, known.line(ME)?.let { it.detail to it.answer })
        service.withLeague()
        refuses("duels", broken)
        league.load(force = true)
        assertEquals("120 points · Challenge a friend to a duel", known.line(ME)?.detail)
        service.before = {}
        league.load(force = true)
        assertEquals(Triple("League · 2nd of 3 this week", "120 points · A friend challenged you to a duel", true), known.line(ME)?.let { Triple(it.title, it.detail, it.answer) })
        service.leagueJoined = false
        league.load(force = true)
        assertEquals("League and duels", known.line(ME)?.title)
    }

    @Test fun `one of the two that can't be asked leaves the other`() = runBlocking {
        refuses("duels", broken)
        league.load()
        assertEquals(Triple(3, null, Old.Failed), Triple(known.places?.size, known.duels, known.duelsOld))
        assertNull(known.old)
        refuses("league", offline)
        league.load(force = true)
        assertEquals(Triple(3, 3, Old.Offline), Triple(known.places?.size, known.duels?.size, known.old))
        assertNull(known.duelsOld)
        service.before = {}
        league.load()
        assertEquals("not a moment later, but at once", null, known.old)
    }

    @Test fun `who just asked isn't asked again, unless it has to be`() = runBlocking {
        league.load()
        league.load()
        assertEquals(1, sent("league 0").size)
        time += FriendStore.GAP
        league.load()
        league.load(force = true)
        assertEquals(3, sent("league 0").size)
        league.loadLast()
        league.loadLast()
        assertEquals(1, sent("league 1").size)
    }

    @Test fun `who you block is off all of it at once, and who you unfriend off the board`() = runBlocking {
        friends.load()
        league.load()
        league.loadLast()
        service.before = { if (it.startsWith("block") || it.startsWith("end")) CompletableDeferred<Unit>().await() }
        main.launch { friends.block(service.somebody("ana")) }
        assertEquals(listOf(ME, "leo"), here(known.places))
        assertEquals(listOf(ME, "leo"), here(known.last))
        assertEquals(listOf("d-race"), duels())
        assertEquals("the line counts who shows", "League · 2nd of 2 this week", known.line(ME)?.title)
        main.launch { friends.end(service.somebody("leo")) }
        assertEquals(listOf(ME), here(known.places))
        assertEquals("a duel goes on", listOf("d-race"), duels())
    }

    /** Your friends can be older than the board: the database has the last word on who's on it. */
    @Test fun `somebody you've yet to hear is a friend stays`() = runBlocking {
        service.friendIds = listOf("ana")
        friends.load()
        service.friendIds = listOf("ana", "leo")
        league.load()
        assertEquals(listOf("ana", ME, "leo"), here(known.places))
    }

    @Test fun `open from Sunday into Monday, last week is the one that just ended`() = runBlocking {
        league.load()
        league.loadLast()
        service.leagues = mapOf(0 to listOf(service.week(ME, 0, 1, start = "2027-01-04")), 1 to service.leagues.getValue(0))
        league.load(force = true)
        assertEquals("2027-01-04" to "2026-12-28", known.places?.first()?.row?.weekStart to known.last?.first()?.row?.weekStart)
    }

    @Test fun `last week that can't be asked says so, and not that there's nobody`() = runBlocking {
        refuses("league 1", offline)
        league.load()
        league.loadLast()
        assertEquals(Triple(null, Old.Offline, null), Triple(known.last, known.lastOld, known.old))
        service.before = {}
        league.loadLast()
        assertEquals(3 to null, known.last?.size to known.lastOld)
    }

    @Test fun `joining shows who's there, and leaving empties it, once it's saved`() = runBlocking {
        service.leagueJoined = false
        league.load()
        assertEquals(false to emptyList<String>(), known.joined to here(known.places))
        refuses("joinLeague", broken)
        assertEquals(Outcome.Failed(BookActions.DIDNT_SAVE), league.join(true))
        assertEquals(false, known.joined)
        service.before = {}
        assertEquals(Outcome.Saved, league.join(true))
        assertEquals(true to 3, known.joined to known.places?.size)
        league.loadLast()
        refuses("league", offline)
        assertEquals(Outcome.Saved, league.join(false))
        assertEquals("also when nothing can be asked after it", Triple(false, emptyList<String>(), null), Triple(known.joined, here(known.places), known.last))
        service.before = {}
        league.join(true)
        league.loadLast()
        assertEquals("back in a moment later", 3, known.last?.size)
    }

    @Test fun `joining whose answer is lost is looked up`() = runBlocking {
        service.leagueJoined = false
        loses("joinLeague")
        assertEquals(Outcome.Saved, league.join(true))
        assertEquals(true, known.joined)
        refuses("joinLeague", lost)
        assertEquals(Outcome.Failed(BookActions.DIDNT_SAVE), league.join(false))
        assertEquals(true, known.joined)
    }

    // Challenging

    private suspend fun challenge(who: String = "ana", metric: DuelMetric = DuelMetric.Pages, days: Int? = 7, book: String? = null) = league.challenge(who, metric, days, book)

    @Test fun `a challenge is among what's running once it's sent`() = runBlocking {
        service.duels = emptyList()
        assertEquals(Outcome.Saved, challenge())
        assertEquals(listOf("createDuel ana Pages 7 null"), sent("createDuel"))
        assertEquals(listOf("ana"), known.running(ME).map { it.other.id })
    }

    @Test fun `one whose answer is lost is looked for before it's said to have failed`() = runBlocking {
        service.duels = emptyList()
        loses("createDuel")
        assertEquals(Outcome.Saved, challenge())
        service.duels = emptyList()
        refuses("createDuel", lost)
        assertEquals(Outcome.Failed("Couldn't send the challenge. Try again."), challenge())
        refuses("", offline)
        assertEquals(Outcome.Failed(BookActions.OFFLINE), challenge())
    }

    @Test fun `tried again after one that got there unseen, it's sent, and only once`() = runBlocking {
        service.duels = emptyList()
        league.load()
        service.after = { if (it.startsWith("createDuel")) { service.before = { throw offline }; throw lost } }
        assertEquals(Outcome.Failed("Couldn't send the challenge. Try again."), challenge())
        service.before = {}
        service.after = {}
        assertEquals(Outcome.Saved, challenge())
        assertEquals(1, service.duels.size)
    }

    @Test fun `a no is never taken for one that was sent, whatever is there already`() = runBlocking {
        service.duels = listOf(service.duel("d", "ana", status = DuelStatus.Active))
        assertEquals("before the duels were ever asked", Outcome.Failed("You already have a duel going with them."), challenge())
        service.duels = emptyList()
        league.load(force = true)
        service.duels = listOf(service.duel("d", "ana", status = DuelStatus.Active))
        assertEquals("started on another phone since", Outcome.Failed("You already have a duel going with them."), challenge())
    }

    @Test fun `an answer that got lost isn't one that was there before`() = runBlocking {
        service.duels = listOf(service.duel("d", "ana", status = DuelStatus.Active))
        refuses("createDuel", lost)
        assertEquals(Outcome.Failed("Couldn't send the challenge. Try again."), challenge())
        service.before = {}
        assertEquals("nor the time after", Outcome.Failed("You already have a duel going with them."), challenge())
    }

    @Test fun `a no says why`() = runBlocking {
        league.load()
        assertEquals(Outcome.Failed("You already have a duel going with them."), challenge("leo"))
        service.duels = listOf(service.duel("d", "ana", status = DuelStatus.Pending, mine = null, theirs = null))
        league.load(force = true)
        assertEquals("the one that's there is from before", Outcome.Failed("You already have a duel going with them."), challenge())
        service.friendIds = emptyList()
        assertEquals(Outcome.Failed("You can only challenge a friend."), challenge())
        refuses("createDuel", BackendError(400, LeagueBackend.NOT_THAT, "x".repeat(200)))
        assertEquals(Outcome.Failed("That duel can't be started."), challenge())
    }

    // Answering and calling off

    @Test fun `accepting starts it, and not now takes it away`() = runBlocking {
        league.load()
        assertEquals(Outcome.Saved, league.answer("d-asks", true))
        assertEquals(listOf("d-asks", "d-race"), known.running(ME).map { it.duel.id })
        service.duels = listOf(service.duel("d-asks", "ana", DuelMetric.Days, DuelStatus.Pending, null, null, byThem = true))
        league.load(force = true)
        service.after = { if (it.startsWith("answerDuel")) service.before = { throw offline } }
        assertEquals(Outcome.Saved, league.answer("d-asks", false))
        assertEquals("also when nothing can be asked after it", emptyList<String>(), duels())
    }

    @Test fun `accepted without an answer about the rest, it's on`() = runBlocking {
        league.load()
        service.after = { if (it.startsWith("answerDuel")) service.before = { throw offline } }
        assertEquals(Outcome.Saved, league.answer("d-asks", true))
        val duel = known.running(ME).single { it.duel.id == "d-asks" }.duel
        assertEquals(DuelStatus.Active to "${NOON + Duration.ofDays(14)}", duel.status to duel.endsAt)
        assertEquals("Level · 14 days left", duel.side(ME, "Ana", NOON).line)
    }

    @Test fun `an answer that got lost is looked up`() = runBlocking {
        loses("answerDuel")
        league.load()
        assertEquals(Outcome.Saved, league.answer("d-asks", true))
        service.duels = listOf(service.duel("d-asks", "ana", status = DuelStatus.Pending, mine = null, theirs = null, byThem = true))
        assertEquals(Outcome.Saved, league.answer("d-asks", false))
        service.duels = listOf(service.duel("d-asks", "ana", status = DuelStatus.Pending, mine = null, theirs = null, byThem = true))
        refuses("answerDuel", lost)
        assertEquals(Outcome.Failed(BookActions.DIDNT_SAVE), league.answer("d-asks", false))
        assertEquals(listOf("d-asks"), duels())
    }

    @Test fun `what the other one settled meanwhile is as it is now`() = runBlocking {
        league.load()
        service.duels = service.duels.filter { it.duel.id == "d-won" }
        assertEquals(Outcome.Failed("That invitation is no longer open."), league.answer("d-asks", true))
        assertEquals(listOf("d-won"), duels())
        service.duels = listOf(service.duel("d-race", "leo", DuelMetric.Finish, DuelStatus.Finished, 62.0, 100.0, winner = "leo"))
        assertEquals(Outcome.Failed("That duel can't be called off."), league.cancel("d-race"))
        assertEquals(listOf("d-race"), known.results.map { it.duel.id })
    }

    @Test fun `calling off takes it away, and one that's gone already is gone`() = runBlocking {
        league.load()
        assertEquals(Outcome.Saved, league.cancel("d-race"))
        assertEquals(listOf("d-asks", "d-won"), duels())
        assertEquals("they were first", Outcome.Saved, league.cancel("d-race"))
    }

    @Test fun `one at a time`() = runBlocking {
        league.load()
        val answer = CompletableDeferred<Unit>()
        service.before = { if (it.startsWith("answerDuel")) answer.await() }
        val first = async(start = kotlinx.coroutines.CoroutineStart.UNDISPATCHED) { league.answer("d-asks", true) }
        assertEquals(Outcome.Busy, league.answer("d-asks", true))
        assertEquals(Outcome.Busy, league.cancel("d-race"))
        answer.complete(Unit)
        assertEquals(Outcome.Saved, first.await())
        assertEquals(1, sent("answerDuel").size)
        assertTrue(sent("cancelDuel").isEmpty())
    }
}
