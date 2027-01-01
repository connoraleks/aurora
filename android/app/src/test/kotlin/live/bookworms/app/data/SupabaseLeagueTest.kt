package live.bookworms.app.data

import java.time.ZoneId
import kotlinx.coroutines.flow.first
import kotlinx.coroutines.runBlocking
import kotlinx.coroutines.withTimeout
import kotlinx.serialization.json.Json
import live.bookworms.app.auth.TestKeys
import live.bookworms.rules.Duel
import live.bookworms.rules.DuelMetric
import live.bookworms.rules.DuelStatus
import live.bookworms.rules.FriendBook
import live.bookworms.rules.LeagueRow
import live.bookworms.rules.Person
import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Assert.fail
import org.junit.Rule
import org.junit.Test
import org.junit.rules.TemporaryFolder
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner

/** What the app asks and says about the league and duels, compared with what the iPhone app sends. */
@RunWith(RobolectricTestRunner::class)
class SupabaseLeagueTest {
    @get:Rule val folder = TemporaryFolder()

    private val service = PretendService()
    private val zone = ZoneId.of("America/New_York")

    private suspend fun signedIn(): SupabaseBackend {
        service.answer("token?grant_type=password", PretendService.session())
        val backend = SupabaseBackend(
            url = "https://made-up.supabase.co", key = "sb_publishable_made_up", folder = folder.root, keys = TestKeys(),
            engine = service.engine, open = {}, languages = { "en-US" }, followsTheApp = false,
        )
        backend.signIn("sam@example.com", "password1")
        withTimeout(5_000) { backend.session.first { it is Session.SignedIn } }
        return backend
    }

    private suspend fun failure(work: suspend () -> Unit): BackendError {
        try {
            work()
        } catch (e: BackendError) {
            return e
        }
        fail("It should have failed")
        error("")
    }

    private fun json(text: String) = Json.parseToJsonElement(text)
    private fun told(name: String) = service.asked("POST /rest/v1/rpc/$name").map { json(it.body) }

    private val ana = Person("ana", "ana_reads", "Ana Reyes")
    private val me = Person(ME, "sam", "Sam Rivers")

    private fun people(vararg all: Person) = service.answer("GET /rest/v1/profiles", all.joinToString(",", "[", "]") { """{"id":"${it.id}","username":"${it.username}","display_name":"${it.displayName}","avatar_url":null}""" })
    private fun week(who: String, points: Int, rank: Int) = """{"week_start":"2027-01-04","user_id":"$who","pages":${points - 50},"finishes":1,"days":5,"points":$points,"rank":$rank,"days_rank":1}"""

    @Test fun `reads the board of a week`() = runBlocking {
        val backend = signedIn()
        service.answer("GET /rest/v1/user_settings", """[{"league_joined_at":"2026-12-01T10:00:00+00:00"}]""")
        service.answer("POST /rest/v1/rpc/friend_league", "[${week("ana", 390, 1)},${week(ME, 90, 2)},${week("nobody", 60, 3)}]")
        people(me, ana)
        assertEquals(
            LeagueBoard(true, listOf(LeaguePlace(LeagueRow("2027-01-04", "ana", 340, 1, 5, 390, 1, 1), ana), LeaguePlace(LeagueRow("2027-01-04", ME, 40, 1, 5, 90, 2, 1), me))),
            backend.league(1, zone),
        )
        assertEquals(listOf(json("""{"p_tz":"America/New_York","p_weeks_ago":1}""")), told("friend_league"))
        assertEquals("""in.(ana,$ME,nobody)""", service.asked("GET /rest/v1/profiles").last().param("id"))
        assertEquals("eq.$ME", service.asked("GET /rest/v1/user_settings").last().param("user_id"))
    }

    @Test fun `who hasn't joined has no board, and nobody is looked up`() = runBlocking {
        val backend = signedIn()
        service.answer("POST /rest/v1/rpc/friend_league", "[]")
        for (row in listOf("[]", """[{"league_joined_at":null}]""")) {
            service.answer("GET /rest/v1/user_settings", row)
            assertEquals(LeagueBoard(false), backend.league(0, zone))
        }
        assertEquals(0, service.asked("GET /rest/v1/profiles").size)
    }

    @Test fun `joins and leaves`() = runBlocking {
        val backend = signedIn()
        service.answer("POST /rest/v1/rpc/set_league_joined", "")
        backend.setLeagueJoined(true)
        backend.setLeagueJoined(false)
        assertEquals(listOf(json("""{"p_joined":true}"""), json("""{"p_joined":false}""")), told("set_league_joined"))
    }

    private fun duel(id: String, challenger: String = ME, opponent: String = "ana", metric: String = "pages", status: String = "active", book: String? = null, scores: String = """"challenger_score":120,"opponent_score":62.5""") =
        """{"id":"$id","challenger_id":"$challenger","opponent_id":"$opponent","metric":"$metric","book_id":${book?.let { "\"$it\"" }},"length_days":${if (metric == "finish") "null" else "7"},"status":"$status","created_at":"2027-01-04T10:00:00+00:00","starts_at":"2027-01-04T10:00:00+00:00","ends_at":"2027-01-11T10:00:00+00:00","finished_at":null,$scores,"winner_id":null}"""

    @Test fun `reads your duels, each with who it's against`() = runBlocking {
        val backend = signedIn()
        service.answer("POST /rest/v1/rpc/my_duels", "[${duel("d1")},${duel("d2", "ana", ME, "finish", "pending", "b1", """"challenger_score":null,"opponent_score":null""")},${duel("d3", "nobody", ME)},${duel("d4", metric = "chapters")},${duel("d5", status = "paused")},${duel("d6", "ana", ME, "finish", book = "gone")}]")
        people(me, ana)
        service.answer("GET /rest/v1/books", """[{"id":"b1","title":"The Salt Road","authors":["Ines Duarte"],"cover_url":null}]""")
        val ends = "2027-01-11T10:00:00+00:00"
        assertEquals(
            listOf(
                DuelWith(Duel("d1", ME, "ana", DuelMetric.Pages, null, 7, DuelStatus.Active, ends, 120.0, 62.5, null), ana),
                DuelWith(Duel("d2", "ana", ME, DuelMetric.Finish, "b1", null, DuelStatus.Pending, ends, null, null, null), ana, FriendBook("b1", "The Salt Road", "Ines Duarte")),
                DuelWith(Duel("d6", "ana", ME, DuelMetric.Finish, "gone", null, DuelStatus.Active, ends, 120.0, 62.5, null), ana),
            ),
            backend.duels(),
        )
        assertEquals("in.(b1,gone)", service.asked("GET /rest/v1/books").last().param("id"))
        assertEquals("in.(ana,nobody)", service.asked("GET /rest/v1/profiles").last().param("id"))
    }

    @Test fun `without duels nothing else is asked, and without a race no book`() = runBlocking {
        val backend = signedIn()
        service.answer("POST /rest/v1/rpc/my_duels", "[]")
        assertEquals(emptyList<DuelWith>(), backend.duels())
        assertEquals(0, service.asked("GET /rest/v1/profiles").size)
        service.answer("POST /rest/v1/rpc/my_duels", "[${duel("d1")}]")
        people(ana)
        assertEquals(1, backend.duels().size)
        assertEquals(0, service.asked("GET /rest/v1/books").size)
    }

    @Test fun `challenges, answers and calls off`() = runBlocking {
        val backend = signedIn()
        service.answer("POST /rest/v1/rpc/create_duel", "\"d9\"")
        for (name in listOf("respond_duel", "cancel_duel")) service.answer("POST /rest/v1/rpc/$name", "")
        backend.createDuel("ana", DuelMetric.Days, 14, null, zone)
        backend.createDuel("ana", DuelMetric.Finish, null, "b1", zone)
        assertEquals(
            listOf("""{"p_opponent":"ana","p_metric":"days","p_length_days":14,"p_book":null,"p_tz":"America/New_York"}""", """{"p_opponent":"ana","p_metric":"finish","p_length_days":null,"p_book":"b1","p_tz":"America/New_York"}""").map(::json),
            told("create_duel"),
        )
        backend.answerDuel("d1", true, zone)
        backend.answerDuel("d2", false, zone)
        assertEquals(listOf("""{"p_duel":"d1","p_accept":true,"p_tz":"America/New_York"}""", """{"p_duel":"d2","p_accept":false,"p_tz":"America/New_York"}""").map(::json), told("respond_duel"))
        backend.cancelDuel("d1")
        assertEquals(listOf(json("""{"p_duel":"d1"}""")), told("cancel_duel"))
    }

    @Test fun `a no keeps the database's own words`() = runBlocking {
        val backend = signedIn()
        service.answer("POST /rest/v1/rpc/create_duel", """{"code":"22023","message":"you already have a duel going with them"}""", status = 400)
        val error = failure { backend.createDuel("ana", DuelMetric.Pages, 7, null, zone) }
        assertEquals(LeagueBackend.NOT_THAT to "you already have a duel going with them", error.code to error.message)
        assertTrue(!error.isUnsure)
    }
}
