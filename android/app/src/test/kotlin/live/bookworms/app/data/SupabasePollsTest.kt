package live.bookworms.app.data

import java.time.Duration
import java.time.Instant
import kotlinx.coroutines.flow.first
import kotlinx.coroutines.runBlocking
import kotlinx.coroutines.withTimeout
import kotlinx.serialization.json.Json
import live.bookworms.app.auth.TestKeys
import live.bookworms.rules.Person
import live.bookworms.rules.Reads
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Assert.fail
import org.junit.Rule
import org.junit.Test
import org.junit.rules.TemporaryFolder
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner

/** What the app asks and says about a club's polls, compared with what the iPhone app sends. */
@RunWith(RobolectricTestRunner::class)
class SupabasePollsTest {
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

    private val whole = """{"id":"p1","question":"When?","allow_multiple":false,"closes_at":null,"closed_at":null,"created_by":"ana","created_at":"2026-12-30T10:00:00+00:00","creator":{"username":"ana","display_name":"Ana Reyes"},
        "options":[{"id":"o2","label":"Tuesday","position":1},{"id":"o1","label":"Monday","position":0}],"votes":[{"option_id":"o2","user_id":"$ME"},{"option_id":"o2","user_id":"leo"}]}"""
    private val bare = """{"id":"p2","question":"Snacks?","allow_multiple":true,"closes_at":"2026-12-31T10:00:00+00:00","closed_at":"2026-12-31T09:00:00+00:00","created_by":null,"created_at":"2026-12-29T10:00:00+00:00","creator":null,"options":[{"id":"o3","label":"Cake","position":0}],"votes":[]}"""

    @Test fun `reads the newest thirty`() = runBlocking {
        val backend = signedIn()
        service.answer("GET /rest/v1/polls", """[$whole,$bare,{"id":"p3","of":"a later version"}]""")
        assertEquals(
            listOf(
                Poll("p1", "When?", false, listOf(PollOption("o1", "Monday"), PollOption("o2", "Tuesday")), listOf(PollVote("o2", ME), PollVote("o2", "leo")), Person("ana", "ana", "Ana Reyes"), "ana"),
                Poll("p2", "Snacks?", true, listOf(PollOption("o3", "Cake")), closesAt = "2026-12-31T10:00:00+00:00", closedAt = "2026-12-31T09:00:00+00:00"),
            ),
            backend.polls("c1"),
        )
        val asked = service.asked("GET /rest/v1/polls").single()
        assertEquals(listOf("eq.c1", "30", "created_at.desc.nullslast", Reads.POLL_COLUMNS.replace(" ", "")), listOf("club_id", "limit", "order", "select").map(asked::param))
    }

    @Test fun `counts the open ones`() = runBlocking {
        val backend = signedIn()
        val later = Instant.now().plus(Duration.ofHours(1))
        val before = Instant.now().minus(Duration.ofHours(1))
        service.answer("GET /rest/v1/polls", """[{"closes_at":null},{"closes_at":"$later"},{"closes_at":"$before"}]""")
        assertEquals(2, backend.openPolls("c1"))
        val asked = service.asked("GET /rest/v1/polls").single()
        assertEquals(listOf("eq.c1", "is.null"), listOf("club_id", "closed_at").map(asked::param))
        service.answer("GET /rest/v1/polls", "[]")
        assertEquals(0, backend.openPolls("c1"))
    }

    @Test fun `asks the club`() = runBlocking {
        val backend = signedIn()
        service.answer("POST /rest/v1/rpc/create_poll", "\"p9\"")
        backend.createPoll("c1", "When?", listOf("Monday", "Tuesday"), true)
        assertEquals(json("""{"p_club":"c1","p_question":"When?","p_options":["Monday","Tuesday"],"p_allow_multiple":true}"""), json(service.asked("POST /rest/v1/rpc/create_poll").single().body))
    }

    @Test fun `votes for one, and takes it back`() = runBlocking {
        val backend = signedIn()
        service.answer("POST /rest/v1/poll_votes", "", 201)
        service.answer("DELETE /rest/v1/poll_votes", """[{"option_id":"o1"}]""")
        backend.pickOne("p1", "o1")
        backend.pickOne("p1", null)
        assertEquals(json("""[{"option_id":"o1"}]"""), json(service.asked("POST /rest/v1/poll_votes").single().body))
        val back = service.asked("DELETE /rest/v1/poll_votes").single()
        assertEquals(listOf("eq.p1", "eq.$ME", null), listOf("poll_id", "user_id", "option_id").map(back::param))
        service.answer("DELETE /rest/v1/poll_votes", "[]")
        assertEquals("the poll may have closed", ClubCareBackend.NOT_YOURS, failure { backend.pickOne("p1", null) }.code)
    }

    @Test fun `votes for any, where one that's there is no harm`() = runBlocking {
        val backend = signedIn()
        service.answer("POST /rest/v1/poll_votes", """{"code":"23505","message":"duplicate"}""", 409)
        service.answer("DELETE /rest/v1/poll_votes", """[{"option_id":"o3"}]""")
        backend.pickAny("o3", true)
        backend.pickAny("o3", false)
        val back = service.asked("DELETE /rest/v1/poll_votes").single()
        assertEquals(listOf(null, "eq.$ME", "eq.o3"), listOf("poll_id", "user_id", "option_id").map(back::param))
        service.answer("POST /rest/v1/poll_votes", """{"code":"23503","message":"unknown option"}""", 409)
        assertEquals(PollsBackend.NO_SUCH_OPTION, failure { backend.pickAny("o3", true) }.code)
        service.answer("DELETE /rest/v1/poll_votes", "[]")
        assertEquals(ClubCareBackend.NOT_YOURS, failure { backend.pickAny("o3", false) }.code)
    }

    @Test fun `closes one and deletes one`() = runBlocking {
        val backend = signedIn()
        service.answer("PATCH /rest/v1/polls", """[{"id":"p1"}]""")
        service.answer("DELETE /rest/v1/polls", """[{"id":"p1"}]""")
        backend.closePoll("p1")
        backend.deletePoll("p1")
        val closed = service.asked("PATCH /rest/v1/polls").single()
        assertEquals("eq.p1", closed.param("id"))
        assertTrue("""^\{"closed_at":"20[^"]+Z"\}$""".toRegex().matches(closed.body))
        assertEquals("eq.p1", service.asked("DELETE /rest/v1/polls").single().param("id"))
        service.answer("PATCH /rest/v1/polls", "[]")
        service.answer("DELETE /rest/v1/polls", "[]")
        assertEquals(List(2) { ClubCareBackend.NOT_YOURS }, listOf(failure { backend.closePoll("p1") }.code, failure { backend.deletePoll("p1") }.code))
    }

    @Test fun `counts people and not votes, and knows when it's over`() {
        val now = Instant.parse("2027-01-01T12:00:00Z")
        val poll = Poll("p", "Snacks?", true, listOf(PollOption("a", "Cake"), PollOption("b", "Nuts")), listOf(PollVote("a", "ana"), PollVote("b", "ana"), PollVote("a", "leo")))
        assertEquals(listOf(2, 2, 1), listOf(poll.voters, poll.count("a"), poll.count("b")))
        assertEquals(setOf("a", "b") to emptySet<String>(), poll.picksOf("ana") to poll.picksOf(ME))
        assertTrue(poll.isOpen(now) && poll.copy(closesAt = "2027-01-01T12:00:01+00:00").isOpen(now))
        assertFalse(poll.copy(closesAt = "2027-01-01T12:00:00+00:00").isOpen(now))
        assertFalse(poll.copy(closedAt = "2027-01-02T12:00:00+00:00").isOpen(now))
    }
}
