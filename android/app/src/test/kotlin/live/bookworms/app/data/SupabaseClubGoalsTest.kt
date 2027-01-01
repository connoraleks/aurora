package live.bookworms.app.data

import kotlinx.coroutines.flow.first
import kotlinx.coroutines.runBlocking
import kotlinx.coroutines.withTimeout
import kotlinx.serialization.json.Json
import live.bookworms.app.auth.TestKeys
import live.bookworms.rules.ClubGoal
import live.bookworms.rules.Quest
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Assert.fail
import org.junit.Rule
import org.junit.Test
import org.junit.rules.TemporaryFolder
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner

/** What the app asks and says about a club's goal and quests, compared with what the iPhone app sends. */
@RunWith(RobolectricTestRunner::class)
class SupabaseClubGoalsTest {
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

    private val sixty = """{"year":2027,"kind":"books","target":60,"progress":18,"members":4,"contributors":2,"my_amount":4,"completed_at":null,"can_edit":true,"leaders":[{"user_id":"ana","amount":14},{"user_id":"$ME","amount":4}]}"""

    @Test fun `reads a club's goal`() = runBlocking {
        val backend = signedIn()
        service.answer("POST /rest/v1/rpc/club_goal", "[$sixty]")
        assertEquals(
            GoalRow(2027, ClubGoal.Goal(ClubGoal.Kind.Books, 60, 18, 2027), 4, 2, 4, canEdit = true, listOf(GoalRow.Added("ana", 14), GoalRow.Added(ME, 4))),
            backend.clubGoal("c1", 2027),
        )
        backend.clubGoal("c1")
        assertEquals(listOf("""{"p_club":"c1","p_year":2027}""", """{"p_club":"c1","p_year":null}""").map(::json), service.asked("POST /rest/v1/rpc/club_goal").map { json(it.body) })
    }

    @Test fun `without a goal there's still the year, and in no club of yours nothing`() = runBlocking {
        val backend = signedIn()
        service.answer("POST /rest/v1/rpc/club_goal", """[{"year":2027,"kind":null,"target":null,"progress":0,"members":0,"contributors":0,"my_amount":null,"completed_at":null,"can_edit":false,"leaders":[]}]""")
        assertEquals(GoalRow(2027), backend.clubGoal("c1"))
        service.answer("POST /rest/v1/rpc/club_goal", "[]")
        assertNull(backend.clubGoal("c1"))
    }

    @Test fun `a goal it can't read isn't no goal`() = runBlocking {
        val backend = signedIn()
        service.answer("POST /rest/v1/rpc/club_goal", "[${sixty.replace("books", "minutes")}]")
        failure { backend.clubGoal("c1") }
        Unit
    }

    @Test fun `sets one and takes it away`() = runBlocking {
        val backend = signedIn()
        service.answer("POST /rest/v1/rpc/set_club_goal", "")
        backend.setClubGoal("c1", 2027, ClubGoal.Kind.Pages, 50_000)
        backend.setClubGoal("c1", 2028, ClubGoal.Kind.Books, null)
        assertEquals(
            listOf("""{"p_club":"c1","p_year":2027,"p_kind":"pages","p_target":50000}""", """{"p_club":"c1","p_year":2028,"p_kind":"books","p_target":null}""").map(::json),
            service.asked("POST /rest/v1/rpc/set_club_goal").map { json(it.body) },
        )
        service.answer("POST /rest/v1/rpc/set_club_goal", """{"code":"42501","message":"only the club's owner or an admin can set its goal"}""", 403)
        assertEquals(ClubCareBackend.NOT_YOURS, failure { backend.setClubGoal("c1", 2027, ClubGoal.Kind.Books, 1) }.code)
    }

    @Test fun `reads its quests, and leaves out a kind it doesn't know`() = runBlocking {
        val backend = signedIn()
        fun quest(id: String, kind: String, month: String?, title: String?, done: String?) = """{"id":"$id","kind":"$kind","month":${month?.let { "\"$it\"" }},"club_book_id":null,"book_title":${title?.let { "\"$it\"" }},"target":900,"progress":1,"participants":4,"starts_at":"2026-12-01T00:00:00+00:00","ends_at":"2027-01-01T00:00:00+00:00","completed_at":${done?.let { "\"$it\"" }},"my_pages":${if (kind == "pages") 27 else null},"helped":false}"""
        service.answer("POST /rest/v1/rpc/club_quests", "[${quest("q1", "pages", "2026-12-01", null, null)},${quest("q2", "minutes", null, null, null)},${quest("q3", "halfway", null, "Emma", "2026-11-20T10:00:00+00:00")}]")
        assertEquals(listOf(Quest("q1", true, "2026-12-01", null, 900, false, progress = 1, readers = 4, mine = 27), Quest("q3", false, null, "Emma", 900, true, progress = 1, readers = 4)), backend.clubQuests("c1"))
        assertEquals(json("""{"p_club":"c1"}"""), json(service.asked("POST /rest/v1/rpc/club_quests").single().body))
    }
}
