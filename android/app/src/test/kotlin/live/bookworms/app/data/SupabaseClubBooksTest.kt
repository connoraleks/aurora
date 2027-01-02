package live.bookworms.app.data

import kotlinx.coroutines.flow.first
import kotlinx.coroutines.runBlocking
import kotlinx.coroutines.withTimeout
import kotlinx.serialization.json.Json
import live.bookworms.app.auth.TestKeys
import live.bookworms.rules.ReadWhen
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Assert.fail
import org.junit.Rule
import org.junit.Test
import org.junit.rules.TemporaryFolder
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner

/** What the app changes about a club's books, compared with what the iPhone app sends. */
@RunWith(RobolectricTestRunner::class)
class SupabaseClubBooksTest {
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

    private fun one(part: String) = service.asked(part).single()
    private fun json(text: String) = Json.parseToJsonElement(text)

    @Test fun `starts one, with a day and without`() = runBlocking {
        val backend = signedIn()
        service.answer("rpc/start_club_book", "", 204)
        backend.startClubBook("cb1", "2027-01-29")
        backend.startClubBook("cb1", null)
        assertEquals(
            listOf("""{"p_club_book":"cb1","p_finish_by":"2027-01-29"}""", """{"p_club_book":"cb1","p_finish_by":null}""").map(::json),
            service.asked("rpc/start_club_book").map { json(it.body) },
        )
        service.answer("rpc/start_club_book", """{"code":"42501","message":"only club admins can start a book"}""", 403)
        assertEquals(ClubCareBackend.NOT_YOURS, failure { backend.startClubBook("cb1", null) }.code)
    }

    @Test fun `marks one finished, and takes one off`() = runBlocking {
        val backend = signedIn()
        service.answer("PATCH /rest/v1/club_books", """[{"id":"cb1"}]""")
        service.answer("DELETE /rest/v1/club_books", """[{"id":"cb2"}]""")
        backend.finishClubBook("c1", "cb1")
        backend.dropClubBook("c1", "cb2")
        val finished = one("PATCH /rest/v1/club_books")
        assertEquals(json("""{"status":"finished"}"""), json(finished.body))
        assertEquals(listOf("eq.cb1", "eq.c1"), listOf(finished.param("id"), finished.param("club_id")))
        val dropped = one("DELETE /rest/v1/club_books")
        assertEquals(listOf("eq.cb2", "eq.c1"), listOf(dropped.param("id"), dropped.param("club_id")))
        assertEquals("only one that waits: somebody may have started it", "eq.upcoming", dropped.param("status"))
        for (way in listOf("PATCH", "DELETE")) service.answer("$way /rest/v1/club_books", "[]")
        assertEquals("no row is a no", ClubCareBackend.NOT_YOURS, failure { backend.finishClubBook("c1", "cb1") }.code)
        assertEquals(ClubCareBackend.NOT_YOURS, failure { backend.dropClubBook("c1", "cb2") }.code)
    }

    @Test fun `adds past books, with when the club read them`() = runBlocking {
        val backend = signedIn()
        service.answer("rpc/add_past_club_books", "2")
        assertEquals("the club had one of them", 2, backend.addPastBooks("c1", listOf(PastBook("b1", ReadWhen(2024, 3)), PastBook("b2", ReadWhen(1998)), PastBook("b3", ReadWhen()))))
        assertEquals(
            json("""{"p_club":"c1","p_books":[{"book_id":"b1","year":2024,"month":3},{"book_id":"b2","year":1998,"month":null},{"book_id":"b3","year":null,"month":null}]}"""),
            json(one("rpc/add_past_club_books").body),
        )
        service.answer("rpc/add_past_club_books", """{"code":"42501","message":"only club admins can add past books"}""", 403)
        assertEquals(ClubCareBackend.NOT_YOURS, failure { backend.addPastBooks("c1", listOf(PastBook("b1", ReadWhen()))) }.code)
    }

    @Test fun `says when it read one it finished, and that nobody remembers`() = runBlocking {
        val backend = signedIn()
        service.answer("PATCH /rest/v1/club_books", """[{"id":"cb1"}]""")
        backend.setReadWhen("c1", "cb1", ReadWhen(2024, 3))
        val asked = one("PATCH /rest/v1/club_books")
        assertEquals(json("""{"read_year":2024,"read_month":3}"""), json(asked.body))
        assertEquals(listOf("eq.cb1", "eq.c1", "eq.finished"), listOf("id", "club_id", "status").map(asked::param))
        backend.setReadWhen("c1", "cb1", ReadWhen())
        assertEquals("left out it would change nothing", json("""{"read_year":null,"read_month":null}"""), json(service.asked("PATCH /rest/v1/club_books").last().body))
        service.answer("PATCH /rest/v1/club_books", "[]")
        assertEquals("no row is a no", ClubCareBackend.NOT_YOURS, failure { backend.setReadWhen("c1", "cb1", ReadWhen(2024)) }.code)
    }

    @Test fun `picks its favorite, and takes one off that it finished`() = runBlocking {
        val backend = signedIn()
        service.answer("rpc/set_club_favorite", "", 204)
        backend.setFavorite("cb1", true)
        backend.setFavorite("cb1", false)
        assertEquals(listOf("""{"p_club_book":"cb1","p_on":true}""", """{"p_club_book":"cb1","p_on":false}""").map(::json), service.asked("rpc/set_club_favorite").map { json(it.body) })
        service.answer("DELETE /rest/v1/club_books", """[{"id":"cb1"}]""")
        backend.removeFinished("c1", "cb1")
        val asked = one("DELETE /rest/v1/club_books")
        assertEquals("only one it finished", listOf("eq.cb1", "eq.c1", "eq.finished"), listOf("id", "club_id", "status").map(asked::param))
        service.answer("DELETE /rest/v1/club_books", "[]")
        assertEquals(ClubCareBackend.NOT_YOURS, failure { backend.removeFinished("c1", "cb1") }.code)
    }

    @Test fun `picks the one it reads now`() = runBlocking {
        val backend = signedIn()
        service.answer("PATCH /rest/v1/club_books", "[]")
        service.answer("POST /rest/v1/club_books", "", 201)
        backend.chooseClubBook("c1", "b9", now = true)
        val (ended, put) = service.asked("/rest/v1/club_books")
        assertEquals("nothing to end is fine", json("""{"status":"finished"}"""), json(ended.body))
        assertEquals(listOf("eq.c1", "eq.current", "neq.b9"), listOf("club_id", "status", "book_id").map(ended::param))
        assertEquals(json("""[{"club_id":"c1","book_id":"b9","status":"current"}]"""), json(put.body))
        assertEquals("club_id,book_id", put.param("on_conflict"))
        service.answer("POST /rest/v1/club_books", """{"code":"42501","message":"new row violates row-level security policy"}""", 403)
        assertEquals(ClubCareBackend.NOT_YOURS, failure { backend.chooseClubBook("c1", "b9", now = true) }.code)
    }

    @Test fun `puts one up next, and never takes what it reads off its place`() = runBlocking {
        val backend = signedIn()
        service.answer("PATCH /rest/v1/club_books", "[]")
        service.answer("POST /rest/v1/club_books", "[]", 201)
        backend.chooseClubBook("c1", "b9", now = false)
        val (put, back) = service.asked("/rest/v1/club_books")
        assertEquals(json("""[{"club_id":"c1","book_id":"b9","status":"upcoming"}]"""), json(put.body))
        assertTrue("one that's there stays as it is", put.request.headers["Prefer"].orEmpty().contains("resolution=ignore-duplicates"))
        assertEquals("but one it has finished is read again", json("""{"status":"upcoming"}"""), json(back.body))
        assertEquals(listOf("eq.c1", "eq.finished", "eq.b9"), listOf("club_id", "status", "book_id").map(back::param))
    }

    @Test fun `the day it's to be finished by`() = runBlocking {
        val backend = signedIn()
        service.answer("PATCH /rest/v1/club_books", """[{"id":"cb1"}]""")
        backend.setClubFinishDay("cb1", "2027-01-29")
        backend.setClubFinishDay("cb1", null)
        assertEquals(listOf("""{"finish_by":"2027-01-29"}""", """{"finish_by":null}""").map(::json), service.asked("PATCH /rest/v1/club_books").map { json(it.body) })
        assertEquals("eq.cb1", service.asked("PATCH /rest/v1/club_books").first().param("id"))
        service.answer("PATCH /rest/v1/club_books", "[]")
        assertEquals(ClubCareBackend.NOT_YOURS, failure { backend.setClubFinishDay("cb1", null) }.code)
        service.answer("GET /rest/v1/club_books", """[{"finish_by":"2027-01-29"}]""")
        assertEquals("2027-01-29", backend.clubFinishDay("cb1"))
        assertEquals("finish_by" to "eq.cb1", one("GET /rest/v1/club_books").let { it.param("select") to it.param("id") })
        for (none in listOf("""[{"finish_by":null}]""", "[]")) {
            service.answer("GET /rest/v1/club_books", none)
            assertNull(backend.clubFinishDay("cb1"))
        }
    }
}
