package live.bookworms.app.data

import kotlinx.coroutines.flow.first
import kotlinx.coroutines.runBlocking
import kotlinx.coroutines.withTimeout
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.jsonArray
import live.bookworms.app.auth.TestKeys
import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Assert.fail
import org.junit.Rule
import org.junit.Test
import org.junit.rules.TemporaryFolder
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner

/** What the app asks and saves about the shelves you make yourself, compared with what the iPhone app sends. */
@RunWith(RobolectricTestRunner::class)
class SupabaseShelvesTest {
    @get:Rule val folder = TemporaryFolder()

    private val service = PretendService()
    private val lenient = Json { ignoreUnknownKeys = true }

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

    /** The one row that was sent. */
    private fun sent(part: String) = json(one(part).body).let { (it as? JsonArray)?.single() ?: it }

    private fun ids(range: IntRange) = range.map { "c$it" }

    @Test fun `your shelves in your order, and their books in yours, the new ones first`() = runBlocking {
        val backend = signedIn()
        service.answer(
            "/rest/v1/collections",
            """[{"id":"s2","name":"Cozy","description":"For rain","visibility":"private","numbered":true,"books":[
                    {"user_book_id":"c1","added_at":"2026-12-01T10:00:00Z","position":2},{"user_book_id":"c2","added_at":"2026-11-01T10:00:00Z","position":1},
                    {"user_book_id":"c3","added_at":"2026-12-02T10:00:00Z","position":0},{"user_book_id":"c4","added_at":"2026-12-03T10:00:00Z","position":0}]},
                {"id":"s1","name":"Loaned","description":null,"books":[]}]""",
        )
        assertEquals(listOf(MyShelf("s2", "Cozy", "For rain", listOf("c4", "c3", "c2", "c1"), "private", numbered = true), MyShelf("s1", "Loaned")), backend.shelves())
        val asked = one("/rest/v1/collections")
        assertEquals("eq.$ME", asked.param("user_id"))
        assertEquals(listOf("position.asc", "created_at.asc"), asked.param("order")!!.split(",").map { it.removeSuffix(".nullslast").removeSuffix(".nullsfirst") })
        assertEquals("id,name,description,books:collection_books(user_book_id,added_at,position),visibility,numbered", asked.param("select")?.replace(" ", ""))
    }

    @Test fun `a new shelf says its id`() = runBlocking {
        val backend = signedIn()
        service.answer("POST /rest/v1/collections", """[{"id":"s9"}]""")
        assertEquals("s9", backend.addShelf("Cozy"))
        assertEquals(json("""{"name":"Cozy"}"""), sent("POST /rest/v1/collections"))
        service.answer("POST /rest/v1/collections", """{"code":"23505","message":"duplicate key"}""", 409)
        assertEquals("23505", failure { backend.addShelf("cozy") }.code)
    }

    @Test fun `a name and what it's for, which may be nothing, and one that's gone says so`() = runBlocking {
        val backend = signedIn()
        service.answer("PATCH /rest/v1/collections", """[{"id":"s1"}]""")
        backend.changeShelf("s1", "Cozy", null)
        assertEquals("eq.s1", one("PATCH /rest/v1/collections").param("id"))
        assertEquals(json("""{"name":"Cozy","description":null}"""), sent("PATCH /rest/v1/collections"))
        service.answer("PATCH /rest/v1/collections", "[]")
        assertEquals(BackendError.GONE, failure { backend.changeShelf("s1", "Cozy", null) }.code)
    }

    @Test fun `who can see it goes alone, and one that's gone says so`() = runBlocking {
        val backend = signedIn()
        service.answer("PATCH /rest/v1/collections", """[{"id":"s1"}]""")
        backend.changeAudience("s1", "private")
        assertEquals("eq.s1", one("PATCH /rest/v1/collections").param("id"))
        assertEquals(json("""{"visibility":"private"}"""), sent("PATCH /rest/v1/collections"))
        service.answer("PATCH /rest/v1/collections", "[]")
        assertEquals(BackendError.GONE, failure { backend.changeAudience("s1", "private") }.code)
    }

    @Test fun `only the shelf goes`() = runBlocking {
        val backend = signedIn()
        service.answer("DELETE /rest/v1/collections", "")
        backend.removeShelf("s1")
        assertEquals("eq.s1", one("DELETE /rest/v1/collections").param("id"))
    }

    @Test fun `books go on all at once, and it says which weren't there yet`() = runBlocking {
        val backend = signedIn()
        service.answer("POST /rest/v1/collection_books", """[{"user_book_id":"c2"}]""", 201)
        assertEquals(listOf("c2"), backend.putOnShelf("s1", ids(1..250)))
        val asked = one("POST /rest/v1/collection_books")
        assertEquals("collection_id,user_book_id", asked.param("on_conflict"))
        assertEquals(250, json(asked.body).jsonArray.size)
        assertEquals(json("""{"collection_id":"s1","user_book_id":"c1"}"""), json(asked.body).jsonArray[0])
        assertTrue(asked.request.headers["Prefer"]!!.contains("resolution=ignore-duplicates"))
        assertEquals(emptyList<String>(), backend.putOnShelf("s1", emptyList()))
        assertEquals("nothing to ask", 1, service.asked("POST /rest/v1/collection_books").size)
    }

    @Test fun `none go on a shelf that isn't there`() = runBlocking {
        val backend = signedIn()
        for ((code, status) in listOf("23503" to 409, "42501" to 403)) {
            service.answer("POST /rest/v1/collection_books", """{"code":"$code","message":"no such shelf"}""", status)
            assertEquals(BackendError.GONE, failure { backend.putOnShelf("s1", listOf("c1")) }.code)
        }
    }

    @Test fun `books come off, 200 at a time`() = runBlocking {
        val backend = signedIn()
        service.answer("DELETE /rest/v1/collection_books", """[{"user_book_id":"c2","note":"So warm.","suggested_by":"leo","position":3,"added_at":"2026-12-01T10:00:00Z"},{"user_book_id":"c3","note":null,"suggested_by":null,"position":0,"added_at":"2026-12-02T10:00:00Z"}]""")
        val places = backend.takeOffShelf("s1", ids(1..250))
        assertEquals(listOf(ShelfPlace("c2", "So warm.", "leo", 3, "2026-12-01T10:00:00Z"), ShelfPlace("c3", addedAt = "2026-12-02T10:00:00Z")), places.take(2))
        val asked = service.asked("DELETE /rest/v1/collection_books")
        assertEquals(listOf("eq.s1", "eq.s1"), asked.map { it.param("collection_id") })
        assertEquals(listOf(200, 50), asked.map { it.param("user_book_id")!!.split(",").size })
    }

    @Test fun `what came off goes back where it stood, with its note`() = runBlocking {
        val backend = signedIn()
        service.answer("POST /rest/v1/collection_books", """[{"user_book_id":"c2"}]""", 201)
        assertEquals(listOf("c2"), backend.putBackOnShelf("s1", listOf(ShelfPlace("c2", "So warm.", "leo", 3, "2026-12-01T10:00:00Z"))))
        val asked = one("POST /rest/v1/collection_books")
        assertEquals("collection_id,user_book_id", asked.param("on_conflict"))
        assertEquals(json("""[{"collection_id":"s1","user_book_id":"c2","note":"So warm.","suggested_by":"leo","position":3,"added_at":"2026-12-01T10:00:00Z"}]"""), json(asked.body))
        assertTrue(asked.request.headers["Prefer"]!!.contains("resolution=ignore-duplicates"))
    }

    @Test fun `the shelves' order`() = runBlocking {
        val backend = signedIn()
        service.answer("rpc/reorder_collections", "")
        backend.orderShelves(listOf("s2", "s1"))
        assertEquals(json("""{"p_ids":["s2","s1"]}"""), json(one("rpc/reorder_collections").body))
    }

    @Test fun `the order of the books on one`() = runBlocking {
        val backend = signedIn()
        service.answer("rpc/reorder_collection_books", "")
        backend.orderBooks("s1", listOf("c2", "c1"))
        assertEquals(json("""{"p_collection":"s1","p_entries":["c2","c1"]}"""), json(one("rpc/reorder_collection_books").body))
    }
}
