package live.bookworms.app.data

import kotlinx.coroutines.flow.first
import kotlinx.coroutines.runBlocking
import kotlinx.coroutines.withTimeout
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.JsonArray
import live.bookworms.app.auth.TestKeys
import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Assert.fail
import org.junit.Rule
import org.junit.Test
import org.junit.rules.TemporaryFolder
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner

/** What the app asks and saves about your stacks, compared with what the iPhone app sends. */
@RunWith(RobolectricTestRunner::class)
class SupabaseStacksTest {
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

    @Test fun `your stacks' names as they're saved, and as the website has them now`() = runBlocking {
        val backend = signedIn()
        service.answer("/rest/v1/book_stacks", """[{"id":"t1","name":"Dune"},{"id":"t2","name":"Stack"}]""")
        assertEquals(mapOf("t1" to "Dune", "t2" to "Stack"), backend.stackNames())
        val asked = one("/rest/v1/book_stacks")
        assertEquals("eq.$ME", asked.param("user_id"))
        assertEquals("id,name", asked.param("select")?.replace(" ", ""))
        service.answer("/api/v1/stacks", """{"names":{"t1":"Dune","t2":"The Expanse"}}""")
        assertEquals(mapOf("t1" to "Dune", "t2" to "The Expanse"), backend.automaticStackNames())
    }

    @Test fun `a book's stack and its place there come with it`() = runBlocking {
        val backend = signedIn()
        service.answer("/rest/v1/user_books", """[{"id":"c1","status":"finished","updated_at":"2026-12-01T10:00:00Z","stack_id":"t1","stack_position":2,"book":{"id":"b1","title":"Dune"}}]""")
        val row = backend.library().single()
        assertEquals("t1" to 2, row.stackId to row.stackPlace)
        assertEquals("t1" to 2, row.shelfBook().run { stackId to stackPlace })
        assertTrue(service.asked("/rest/v1/user_books").first().param("select")!!.contains("stack_id"))
    }

    @Test fun `books go into a new stack by its name, or into one that's there`() = runBlocking {
        val backend = signedIn()
        service.answer("rpc/stack_books", "\"t9\"")
        assertEquals("t9", backend.stackBooks(listOf("c1", "c2"), "Dune", null))
        assertEquals(json("""{"p_entries":["c1","c2"],"p_name":"Dune","p_stack":null}"""), json(one("rpc/stack_books").body))
        service.answer("rpc/stack_books", """{"code":"42501","message":"not your stack"}""", 403)
        assertEquals(BackendError.GONE, failure { backend.stackBooks(listOf("c1"), null, "t1") }.code)
        assertEquals(json("""{"p_entries":["c1"],"p_name":null,"p_stack":"t1"}"""), json(service.asked("rpc/stack_books").last().body))
    }

    @Test fun `books come out, 200 at a time, and say they're in no stack`() = runBlocking {
        val backend = signedIn()
        service.answer("PATCH /rest/v1/user_books", "")
        backend.unstack(ids(1..250))
        val asked = service.asked("PATCH /rest/v1/user_books")
        assertEquals(listOf(200, 50), asked.map { it.param("id")!!.split(",").size })
        assertEquals(json("""{"stack_id":null}"""), json(asked[0].body))
    }

    @Test fun `a name of yours sticks, an automatic one follows its books, and one that's gone says so`() = runBlocking {
        val backend = signedIn()
        service.answer("PATCH /rest/v1/book_stacks", """[{"id":"t1"}]""")
        backend.renameStack("t1", "Beach reads")
        assertEquals("eq.t1", one("PATCH /rest/v1/book_stacks").param("id"))
        assertEquals(json("""{"name":"Beach reads","auto_name":false}"""), sent("PATCH /rest/v1/book_stacks"))
        backend.renameStack("t1", "Dune", automatic = true)
        assertEquals(json("""{"name":"Dune","auto_name":true}"""), json(service.asked("PATCH /rest/v1/book_stacks").last().body))
        service.answer("PATCH /rest/v1/book_stacks", "[]")
        assertEquals(BackendError.GONE, failure { backend.renameStack("t1", "Dune") }.code)
    }

    @Test fun `only the stack goes, and its order is yours`() = runBlocking {
        val backend = signedIn()
        service.answer("DELETE /rest/v1/book_stacks", "")
        backend.removeStack("t1")
        assertEquals("eq.t1", one("DELETE /rest/v1/book_stacks").param("id"))
        service.answer("rpc/reorder_stack", "")
        backend.orderStack("t1", listOf("c2", "c1"))
        assertEquals(json("""{"p_stack":"t1","p_entries":["c2","c1"]}"""), json(one("rpc/reorder_stack").body))
    }
}
