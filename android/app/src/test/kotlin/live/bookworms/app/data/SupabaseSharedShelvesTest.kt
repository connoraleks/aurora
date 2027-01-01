package live.bookworms.app.data

import java.time.Duration
import java.time.Instant
import kotlinx.coroutines.flow.first
import kotlinx.coroutines.runBlocking
import kotlinx.coroutines.withTimeout
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.jsonObject
import kotlinx.serialization.json.jsonPrimitive
import live.bookworms.app.auth.TestKeys
import live.bookworms.rules.Cheer
import live.bookworms.rules.ReportReason
import live.bookworms.rules.ShelfViewer
import live.bookworms.rules.SharedShelves
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Assert.fail
import org.junit.Rule
import org.junit.Test
import org.junit.rules.TemporaryFolder
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner

/** What the app asks and says about shelves friends share, compared with what the iPhone app sends. */
@RunWith(RobolectricTestRunner::class)
class SupabaseSharedShelvesTest {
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
    private fun one(part: String) = service.asked(part).single()
    private fun told(name: String) = service.asked("POST /rest/v1/rpc/$name").map { json(it.body) }
    private fun answers(name: String, body: String, status: Int = 200) = service.answer("POST /rest/v1/rpc/$name", body, status)
    private fun sent(part: String) = json(one(part).body).let { (it as? JsonArray)?.single() ?: it }
    private fun refuses(part: String, words: String, code: String = "P0001", status: Int = 400) = service.answer(part, """{"code":"$code","message":"$words"}""", status)

    private val ana = """{"id":"ana","username":"ana_reads","display_name":"Ana","avatar_url":null}"""
    private fun shelf(id: String = "s1") = """{"id":"$id","name":"Cozy","owner":$ana,"viewer":"friend","count":1,"books":[{"entry_id":null,"book":{"id":"salt","title":"The Salt Road","authors":["Ines Duarte"],"cover_url":null},"note":"Start here"}]}"""

    @Test fun `a shelf's page, and none for one you can't open`() = runBlocking {
        val backend = signedIn()
        answers("shelf_page", shelf())
        val page = backend.sharedShelf("s1")!!
        assertEquals(listOf("s1", "Cozy", "Ana", ShelfViewer.Friend, "Start here"), listOf(page.id, page.name, page.owner.displayName, page.viewer, page.books.single().note))
        assertEquals(listOf(json("""{"p_shelf":"s1"}""")), told("shelf_page"))
        answers("shelf_page", "null")
        assertNull(backend.sharedShelf("s1"))
    }

    @Test fun `a page this version can't read isn't a shelf that's gone`() = runBlocking {
        val backend = signedIn()
        answers("shelf_page", """{"id":"s1","name":"Cozy","owner":$ana,"viewer":"neighbor"}""")
        assertTrue(failure { backend.sharedShelf("s1") }.isUnsure)
    }

    @Test fun `what friends shared, without the one that can't be read`() = runBlocking {
        val backend = signedIn()
        answers("shelf_feed", "[${shelf("s1")},{\"id\":\"s2\"},${shelf("s3")}]")
        assertEquals(listOf("s1", "s3"), backend.shelfFeed(listOf("ana", "leo")).map { it.id })
        assertEquals(listOf(json("""{"p_users":["ana","leo"],"p_days":14,"p_limit":20}""")), told("shelf_feed"))
        answers("shelf_feed", "[]")
        assertTrue(backend.shelfFeed(listOf("ana")).isEmpty())
        answers("shelf_feed", """[{"id":"s2"}]""")
        assertTrue("none that can be read isn't none", failure { backend.shelfFeed(listOf("ana")) }.isUnsure)
        assertTrue(backend.shelfFeed(emptyList()).isEmpty())
        assertEquals("nothing is asked about nobody", 3, told("shelf_feed").size)
    }

    @Test fun `sharing one, and why it can't be`() = runBlocking {
        val backend = signedIn()
        val at = "PATCH /rest/v1/collections"
        service.answer(at, """[{"id":"s1"}]""")
        backend.shareShelf("s1")
        assertEquals("eq.s1", one(at).param("id"))
        val row = sent(at).jsonObject
        assertEquals(setOf("shared_at"), row.keys)
        assertTrue(Duration.between(Instant.parse(row.getValue("shared_at").jsonPrimitive.content), Instant.now()).seconds in -1..60)
        service.answer(at, "[]")
        assertEquals(BackendError.GONE, failure { backend.shareShelf("s1") }.code)
        refuses(at, "shelf_empty")
        assertEquals("Put a book on the shelf first. A private book doesn't count.", failure { backend.shareShelf("s1") }.forReader)
        refuses(at, "shelf_private")
        assertEquals("A shelf only you can see can't be shared. Change who can see it first.", failure { backend.shareShelf("s1") }.forReader)
    }

    @Test fun `numbers go alone, and one that's gone says so`() = runBlocking {
        val backend = signedIn()
        val at = "PATCH /rest/v1/collections"
        service.answer(at, """[{"id":"s1"}]""")
        backend.numberShelf("s1", true)
        assertEquals("eq.s1", one(at).param("id"))
        assertEquals(json("""{"numbered":true}"""), sent(at))
        backend.numberShelf("s1", false)
        assertEquals(json("""{"numbered":false}"""), json(service.asked(at).last().body))
        service.answer(at, "[]")
        assertEquals(BackendError.GONE, failure { backend.numberShelf("s1", false) }.code)
    }

    @Test fun `a note on a book, and none`() = runBlocking {
        val backend = signedIn()
        val at = "PATCH /rest/v1/collection_books"
        service.answer(at, """[{"user_book_id":"c1"}]""")
        backend.noteOnShelf("s1", "c1", "The one everyone means.")
        assertEquals("eq.s1" to "eq.c1", one(at).run { param("collection_id") to param("user_book_id") })
        assertEquals(json("""{"note":"The one everyone means."}"""), sent(at))
        backend.noteOnShelf("s1", "c1", null)
        assertEquals(json("""{"note":null}"""), json(service.asked(at).last().body))
        service.answer(at, "[]")
        assertEquals(BackendError.GONE, failure { backend.noteOnShelf("s1", "c1", "Late") }.code)
    }

    @Test fun `a reply, and why it isn't taken`() = runBlocking {
        val backend = signedIn()
        val at = "POST /rest/v1/shelf_replies"
        service.answer(at, "", 201)
        backend.answerShelf("s1", "  No Goblin Emperor?\n")
        assertEquals(json("""{"collection_id":"s1","body":"No Goblin Emperor?"}"""), sent(at))
        refuses(at, "shelf_reply_rate_limit")
        assertEquals("You've written a lot of replies today. Try again tomorrow.", failure { backend.answerShelf("s1", "Hi") }.forReader)
        refuses(at, "shelf not found", "42501", 403)
        assertEquals("That shelf isn't there anymore.", failure { backend.answerShelf("s1", "Hi") }.forReader)
    }

    @Test fun `a reply taken down, which has to be one of yours or under your shelf`() = runBlocking {
        val backend = signedIn()
        val at = "DELETE /rest/v1/shelf_replies"
        service.answer(at, """[{"id":"r1"}]""")
        backend.removeShelfReply("r1")
        assertEquals("eq.r1", one(at).param("id"))
        service.answer(at, "[]")
        assertEquals(BackendError.GONE, failure { backend.removeShelfReply("r1") }.code)
    }

    @Test fun `a suggestion with a reason or without, and its refusal by name`() = runBlocking {
        val backend = signedIn()
        val at = "POST /rest/v1/shelf_suggestions"
        service.answer(at, "", 201)
        backend.suggestForShelf("s1", "salt", "It's the coziest.")
        assertEquals(json("""{"collection_id":"s1","book_id":"salt","note":"It's the coziest."}"""), sent(at))
        backend.suggestForShelf("s1", "salt", null)
        assertEquals(json("""{"collection_id":"s1","book_id":"salt","note":null}"""), json(service.asked(at).last().body).let { (it as? JsonArray)?.single() ?: it })
        refuses(at, """duplicate key value violates unique constraint \"${SharedShelves.SUGGESTED_ALREADY}\"""", "23505", 409)
        assertEquals("You've suggested that one already. Ana decides whether it goes on.", SharedShelves.suggestionError(failure { backend.suggestForShelf("s1", "salt", null) }.message, "Ana"))
    }

    @Test fun `a suggestion taken back, unless it's answered`() = runBlocking {
        val backend = signedIn()
        val at = "DELETE /rest/v1/shelf_suggestions"
        service.answer(at, """[{"id":"g1"}]""")
        backend.takeBackSuggestion("g1")
        assertEquals("eq.g1", one(at).param("id"))
        service.answer(at, "[]")
        assertEquals(BackendError.GONE, failure { backend.takeBackSuggestion("g1") }.code)
    }

    @Test fun `answering a suggestion`() = runBlocking {
        val backend = signedIn()
        answers("decide_shelf_suggestion", "", 204)
        backend.decideSuggestion("g1", true)
        backend.decideSuggestion("g2", false)
        assertEquals(listOf(json("""{"p_suggestion":"g1","p_add":true}"""), json("""{"p_suggestion":"g2","p_add":false}""")), told("decide_shelf_suggestion"))
        answers("decide_shelf_suggestion", """{"code":"42501","message":"suggestion not found"}""", 403)
        assertEquals(BackendError.GONE, failure { backend.decideSuggestion("g1", true) }.code)
    }

    @Test fun `what you don't have goes on your list, and it says how many`() = runBlocking {
        val backend = signedIn()
        answers("add_shelf_to_list", "4")
        assertEquals(4, backend.addShelfToList("s1"))
        assertEquals(listOf(json("""{"p_shelf":"s1"}""")), told("add_shelf_to_list"))
        answers("add_shelf_to_list", "null")
        assertTrue(failure { backend.addShelfToList("s1") }.isUnsure)
    }

    @Test fun `a copy of your own, by its id, and why there's none`() = runBlocking {
        val backend = signedIn()
        answers("save_shelf_copy", "\"s9\"")
        assertEquals("s9", backend.copyShelf("s1"))
        assertEquals(listOf(json("""{"p_shelf":"s1"}""")), told("save_shelf_copy"))
        answers("save_shelf_copy", "null")
        assertTrue(failure { backend.copyShelf("s1") }.isUnsure)
        answers("save_shelf_copy", """{"code":"P0001","message":"shelf_copy_name"}""", 400)
        assertEquals("Rename one of your copies of this shelf first.", failure { backend.copyShelf("s1") }.forReader)
        answers("save_shelf_copy", """{"code":"42501","message":"shelf not found"}""", 403)
        assertEquals("That shelf isn't there anymore.", failure { backend.copyShelf("s1") }.forReader)
    }

    @Test fun `a cheer on a shelf, twice at most, and taking back only yours`() = runBlocking {
        val backend = signedIn()
        refuses("POST /rest/v1/cheers", "duplicate key value", "23505", 409)
        service.answer("DELETE /rest/v1/cheers", "", 204)
        backend.cheer(Cheered.Shelf("s1"), Cheer.Clap, give = true)
        assertEquals(json("""{"collection_id":"s1","emoji":"clap"}"""), sent("POST /rest/v1/cheers"))
        backend.cheer(Cheered.Shelf("s1"), Cheer.Clap, give = false)
        assertEquals(listOf("eq.s1", "eq.clap", "eq.$ME"), one("DELETE /rest/v1/cheers").run { listOf(param("collection_id"), param("emoji"), param("from_user")) })
    }

    @Test fun `a shelf or a reply is reported`() = runBlocking {
        val backend = signedIn()
        service.answer("POST /rest/v1/reports", "", 201)
        backend.reportShelf("s1", ReportReason.Spam, null)
        backend.reportShelfReply("r1", ReportReason.Other, " Rude ")
        assertEquals(
            listOf(json("""{"subject_type":"shelf","subject_id":"s1","reason":"spam","details":null}"""), json("""{"subject_type":"shelf_reply","subject_id":"r1","reason":"other","details":"Rude"}""")),
            service.asked("POST /rest/v1/reports").map { json(it.body).let { row -> (row as? JsonArray)?.single() ?: row } },
        )
    }
}
