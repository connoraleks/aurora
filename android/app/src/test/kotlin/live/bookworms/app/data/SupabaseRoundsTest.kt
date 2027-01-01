package live.bookworms.app.data

import kotlinx.coroutines.flow.first
import kotlinx.coroutines.runBlocking
import kotlinx.coroutines.withTimeout
import kotlinx.serialization.json.Json
import live.bookworms.app.auth.TestKeys
import live.bookworms.rules.Person
import live.bookworms.rules.Reads
import live.bookworms.rules.SpaceBook
import live.bookworms.rules.VoteStatus
import live.bookworms.rules.VoteTurn
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Assert.fail
import org.junit.Rule
import org.junit.Test
import org.junit.rules.TemporaryFolder
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner

/** What the app asks and says about a club's vote on its next book, compared with what the iPhone app sends. */
@RunWith(RobolectricTestRunner::class)
class SupabaseRoundsTest {
    @get:Rule val folder = TemporaryFolder()

    private val service = PretendService()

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
    private fun String.bare() = replace(" ", "")

    @Test fun `reads the newest twenty, but for those at a step it doesn't know`() = runBlocking {
        val backend = signedIn()
        service.answer("GET /rest/v1/book_rounds", """[
            {"id":"r2","club_id":"c1","title":"February pick","status":"voting","nominations_per_member":2,"winner_book_id":null,"created_at":"2027-01-01T10:00:00+00:00","closed_at":null},
            {"id":"r9","club_id":"c1","title":"Tied","status":"tied","nominations_per_member":2,"winner_book_id":null,"created_at":"2027-01-01T10:00:00+00:00","closed_at":null},
            {"id":"r1","club_id":"c1","title":"January pick","status":"closed","nominations_per_member":1,"winner_book_id":"b1","created_at":"2026-12-01T10:00:00+00:00","closed_at":"2026-12-09T10:00:00+00:00"}]""")
        assertEquals(listOf(VoteRound("r2", "February pick", VoteStatus.Voting, 2), VoteRound("r1", "January pick", VoteStatus.Closed, 1, "b1", "2026-12-09T10:00:00+00:00")), backend.rounds("c1"))
        val asked = service.asked("GET /rest/v1/book_rounds").single()
        assertEquals(listOf("eq.c1", "20", "created_at.desc.nullslast", Reads.ROUND_COLUMNS.bare()), listOf("club_id", "limit", "order", "select").map(asked::param))
    }

    private val books = """[
        {"id":"n1","book_id":"b1","nominated_by":"ana","from_overlap":false,"pitch":" Short. ","book":{"id":"b1","title":"Emma","authors":["Jane Austen"],"cover_url":"https://covers.example/1.jpg"},"nominator":{"username":"ana","display_name":"Ana Reyes"}},
        {"id":"n2","book_id":"b2","nominated_by":"hidden","from_overlap":true,"pitch":"","book":{"id":"b2","title":"Hild","authors":[],"cover_url":null},"nominator":null}]"""

    @Test fun `while it's open, reads its books, your ballot, and how many voted`() = runBlocking {
        val backend = signedIn()
        service.answer("GET /rest/v1/round_nominations", books)
        service.answer("GET /rest/v1/round_ballots", """[{"ranking":["n2","n1"]}]""")
        service.answer("POST /rest/v1/rpc/round_votes_in", "3")
        val round = VoteRound("r1", "January pick", VoteStatus.Voting, 2)
        assertEquals(
            RoundDetail(round, listOf(
                Nomination("n1", SpaceBook("b1", "Emma", listOf("Jane Austen"), "https://covers.example/1.jpg"), Person("ana", "ana", "Ana Reyes"), "ana", pitch = "Short."),
                Nomination("n2", SpaceBook("b2", "Hild", emptyList()), byId = "hidden", club = true),
            ), listOf("n2", "n1"), votesIn = 3),
            backend.roundDetail(round),
        )
        val asked = service.asked("GET /rest/v1/round_nominations").single()
        assertEquals(listOf("eq.r1", "created_at.asc.nullslast", Reads.NOMINATION_COLUMNS.bare()), listOf("round_id", "order", "select").map(asked::param))
        assertEquals(listOf("eq.r1", "eq.$ME"), listOf("round_id", "user_id").map(service.asked("GET /rest/v1/round_ballots").single()::param))
        assertEquals(json("""{"p_round":"r1"}"""), json(service.asked("POST /rest/v1/rpc/round_votes_in").single().body))
        assertEquals(0, service.asked("POST /rest/v1/rpc/round_results").size)
    }

    @Test fun `once it's closed, reads the count, and before voting neither`() = runBlocking {
        val backend = signedIn()
        service.answer("GET /rest/v1/round_nominations", books)
        service.answer("GET /rest/v1/round_ballots", "[]")
        service.answer("POST /rest/v1/rpc/round_results", """[{"nomination_id":"n2","book_id":"b2","points":5,"first_place":2,"ballots":3,"lowest_place":2},{"nomination_id":"n1","book_id":"b1","points":4,"first_place":1,"ballots":3,"lowest_place":2}]""")
        val detail = backend.roundDetail(VoteRound("r1", "January pick", VoteStatus.Closed, 2, "b2"))
        assertEquals(listOf(RoundResult("n2", 5, 2, 3, 2), RoundResult("n1", 4, 1, 3, 2)) to emptyList<String>(), detail.results to detail.ballot)
        backend.roundDetail(VoteRound("r1", "January pick", VoteStatus.Nominating, 2))
        assertEquals(1 to 0, service.asked("POST /rest/v1/rpc/round_results").size to service.asked("POST /rest/v1/rpc/round_votes_in").size)
    }

    @Test fun `asks what the open one wants of you`() = runBlocking {
        val backend = signedIn()
        suspend fun turn(answer: String): VoteTurn? {
            service.answer("GET /rest/v1/book_rounds", answer)
            return backend.roundTurn("c1")
        }
        assertNull(turn("[]"))
        assertEquals(VoteTurn(voting = true, done = false), turn("""[{"status":"voting","ballots":[],"nominations":[{"from_overlap":false}]}]"""))
        assertEquals(VoteTurn(voting = true, done = true), turn("""[{"status":"voting","ballots":[{"user_id":"$ME"}],"nominations":[]}]"""))
        assertEquals(VoteTurn(voting = false, done = false), turn("""[{"status":"nominating","ballots":[],"nominations":[{"from_overlap":true}]}]"""))
        assertEquals(VoteTurn(voting = false, done = true), turn("""[{"status":"nominating","ballots":[],"nominations":[{"from_overlap":true},{"from_overlap":false}]}]"""))
        assertNull(turn("""[{"status":"tied","ballots":[],"nominations":[]}]"""))
        val asked = service.asked("GET /rest/v1/book_rounds").first()
        assertEquals(listOf("eq.c1", "neq.closed", "eq.$ME", "1", Reads.ROUND_TURN_COLUMNS.bare()), listOf("club_id", "status", "nominations.nominated_by", "limit", "select").map(asked::param))
    }

    @Test fun `asks what was picked last, and where books can be put forward`() = runBlocking {
        val backend = signedIn()
        service.answer("GET /rest/v1/book_rounds", """[{"winner_book_id":"b2","nominations":[{"id":"n1"},{"id":"n2"}]}]""")
        assertEquals(LastPick("b2", 2), backend.lastPick("c1"))
        val asked = service.asked("GET /rest/v1/book_rounds").single()
        assertEquals(listOf("eq.c1", "eq.closed", "created_at.desc.nullslast", "1"), listOf("club_id", "status", "order", "limit").map(asked::param))
        service.answer("GET /rest/v1/book_rounds", """[{"winner_book_id":null,"nominations":[]}]""")
        assertNull(backend.lastPick("c1"))
        service.answer("GET /rest/v1/book_rounds", """[{"id":"r1","club_id":"c1","title":"January pick","club":{"name":"Tidewater"}}]""")
        assertEquals(listOf(OpenRound("r1", "c1", "Tidewater", "January pick")), backend.openRounds())
        assertEquals("eq.nominating", service.asked("GET /rest/v1/book_rounds").last().param("status"))
    }

    @Test fun `asks what the club could vote on`() = runBlocking {
        val backend = signedIn()
        service.answer("POST /rest/v1/rpc/club_vote_books", """[{"match_key":"k","book_id":"b1","title":"Emma","authors":["Jane Austen"],"cover_url":null,"wanted_by":["ana","$ME"],"in_club":false,"nominated":false}]""")
        assertEquals(listOf(Wish("k", SpaceBook("b1", "Emma", listOf("Jane Austen")), listOf("ana", ME))), backend.voteBooks("c1"))
    }

    @Test fun `starts one, moves it on, back, and takes it away`() = runBlocking {
        val backend = signedIn()
        service.answer("POST /rest/v1/rpc/start_round", "\"r1\"")
        service.answer("POST /rest/v1/rpc/advance_round", "\"voting\"")
        service.answer("POST /rest/v1/rpc/reopen_nominations", "")
        service.answer("POST /rest/v1/rpc/nominate_wishlist_overlaps", "3")
        service.answer("DELETE /rest/v1/book_rounds", """[{"id":"r1"}]""")
        backend.startRound("c1", "January", 3, listOf("b1", "b2"))
        backend.advanceRound("r1", VoteStatus.Nominating)
        backend.reopenNominations("r1")
        backend.nominateTop("c1", 5)
        backend.cancelRound("r1")
        fun sent(name: String) = json(service.asked("POST /rest/v1/rpc/$name").single().body)
        assertEquals(json("""{"p_club":"c1","p_title":"January","p_per_member":3,"p_books":["b1","b2"]}"""), sent("start_round"))
        assertEquals(json("""{"p_round":"r1","p_from":"nominating"}"""), sent("advance_round"))
        assertEquals(json("""{"p_round":"r1"}"""), sent("reopen_nominations"))
        assertEquals(json("""{"p_club":"c1","p_count":5}"""), sent("nominate_wishlist_overlaps"))
        assertEquals("eq.r1" to "neq.closed", service.asked("DELETE /rest/v1/book_rounds").single().let { it.param("id") to it.param("status") })
        service.answer("DELETE /rest/v1/book_rounds", "[]")
        assertEquals(ClubCareBackend.NOT_YOURS, failure { backend.cancelRound("r1") }.code)
        service.answer("POST /rest/v1/rpc/advance_round", """{"code":"22023","message":"nobody has voted yet"}""", 400)
        assertEquals("22023" to "nobody has voted yet", failure { backend.advanceRound("r1", VoteStatus.Voting) }.let { it.code to it.message })
    }

    @Test fun `puts a book forward, takes it back, and votes`() = runBlocking {
        val backend = signedIn()
        service.answer("POST /rest/v1/round_nominations", "", 201)
        service.answer("DELETE /rest/v1/round_nominations", """[{"id":"n1"}]""")
        service.answer("POST /rest/v1/round_ballots", "", 201)
        backend.nominate("r1", "b1", "Short")
        backend.nominate("r1", "b2", null)
        backend.withdraw("n1")
        backend.castBallot("r1", listOf("n2", "n1"))
        assertEquals(
            listOf("""[{"round_id":"r1","book_id":"b1","pitch":"Short"}]""", """[{"round_id":"r1","book_id":"b2","pitch":null}]""").map(::json),
            service.asked("POST /rest/v1/round_nominations").map { json(it.body) },
        )
        assertEquals("eq.n1", service.asked("DELETE /rest/v1/round_nominations").single().param("id"))
        val vote = service.asked("POST /rest/v1/round_ballots").single()
        assertEquals(json("""[{"round_id":"r1","ranking":["n2","n1"]}]""") to "round_id,user_id", json(vote.body) to vote.param("on_conflict"))
        service.answer("DELETE /rest/v1/round_nominations", "[]")
        assertEquals(ClubCareBackend.NOT_YOURS, failure { backend.withdraw("n1") }.code)
    }
}
