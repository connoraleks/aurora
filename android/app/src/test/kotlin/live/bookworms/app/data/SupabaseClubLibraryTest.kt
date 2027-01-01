package live.bookworms.app.data

import kotlinx.coroutines.flow.first
import kotlinx.coroutines.runBlocking
import kotlinx.coroutines.withTimeout
import kotlinx.serialization.json.Json
import live.bookworms.app.auth.TestKeys
import live.bookworms.rules.ClubLibrary
import live.bookworms.rules.Reads
import live.bookworms.rules.SpaceBook
import org.junit.Assert.assertEquals
import org.junit.Assert.fail
import org.junit.Rule
import org.junit.Test
import org.junit.rules.TemporaryFolder
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner

/** What the app asks and says about a club's library, compared with what the iPhone app sends. */
@RunWith(RobolectricTestRunner::class)
class SupabaseClubLibraryTest {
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

    @Test fun `reads the free books, the newest first`() = runBlocking {
        val backend = signedIn()
        service.answer(
            "GET /rest/v1/club_library_books",
            """[{"book_id":"b1","added_by":"ana","created_at":"2026-12-20T10:00:00+00:00","book":{"id":"b1","title":"Emma","authors":["Jane Austen"],"cover_url":"https://covers.example/emma.jpg","published_year":1815,"standard_ebooks_id":"jane-austen/emma","gutenberg_id":"158","librivox_id":"271"}},
               {"book_id":"b2","added_by":null,"created_at":"2026-12-19T10:00:00+00:00","book":{"id":"b2","title":"Walden","authors":[],"cover_url":null,"published_year":null,"standard_ebooks_id":null,"gutenberg_id":null,"librivox_id":"5"}},
               {"book_id":"b3","added_by":"ana","created_at":"2026-12-18T10:00:00+00:00","book":null}]""",
        )
        assertEquals(
            listOf(
                LibraryBook(SpaceBook("b1", "Emma", listOf("Jane Austen"), "https://covers.example/emma.jpg"), 1815, "jane-austen/emma", "271", "ana", "2026-12-20T10:00:00+00:00"),
                LibraryBook(SpaceBook("b2", "Walden"), null, null, "5", null, "2026-12-19T10:00:00+00:00"),
            ),
            backend.clubLibrary("c1"),
        )
        val asked = service.asked("GET /rest/v1/club_library_books").single()
        assertEquals(listOf(Reads.CLUB_LIBRARY_COLUMNS.filter { it != ' ' }, "eq.c1", "created_at.desc", "200"), listOf("select", "club_id", "order", "limit").map { asked.param(it)?.filter { c -> c != ' ' }?.removeSuffix(".nullslast") })
        // None of its books shows to you: that's an empty library, not a broken one.
        service.answer("GET /rest/v1/club_library_books", """[{"book_id":"b3","added_by":"ana","created_at":"2026-12-18T10:00:00+00:00","book":null}]""")
        assertEquals(emptyList<LibraryBook>(), backend.clubLibrary("c1"))
    }

    @Test fun `counts them`() = runBlocking {
        val backend = signedIn()
        service.answer("GET /rest/v1/club_library_books", """[{"book_id":"b1"},{"book_id":"b2"}]""")
        assertEquals(2, backend.libraryCount("c1"))
        val asked = service.asked("GET /rest/v1/club_library_books").single()
        assertEquals(listOf("book_id", "eq.c1"), listOf("select", "club_id").map(asked::param))
    }

    @Test fun `asks for the members' copies, and for none when there's nobody or nothing`() = runBlocking {
        val backend = signedIn()
        service.answer("GET /rest/v1/user_books", """[{"user_id":"ana","book_id":"b1","status":"finished","progress_percent":100,"rating":9},{"user_id":"$ME","book_id":"b1","status":"reading","progress_percent":42.5,"rating":null}]""")
        assertEquals(
            listOf(ClubLibrary.Copy("ana", "b1", "finished", 100.0, 9), ClubLibrary.Copy(ME, "b1", "reading", 42.5, null)),
            backend.libraryCopies(listOf("b1", "b2"), listOf("ana", ME)),
        )
        val asked = service.asked("GET /rest/v1/user_books").single()
        assertEquals(listOf(Reads.CLUB_LIBRARY_COPY_COLUMNS.filter { it != ' ' }, "in.(b1,b2)", "in.(ana,$ME)", "1000"), listOf("select", "book_id", "user_id", "limit").map { asked.param(it)?.filter { c -> c != ' ' && c != '"' } })
        assertEquals(emptyList<ClubLibrary.Copy>(), backend.libraryCopies(emptyList(), listOf("ana")) + backend.libraryCopies(listOf("b1"), emptyList()))
        assertEquals(1, service.asked("GET /rest/v1/user_books").size)
    }

    @Test fun `finds free books, and sends one back as it came`() = runBlocking {
        val backend = signedIn()
        val candidate = """{"title":"Emma","workKey":"/works/OL1W","later":{"a":[1,null]}}"""
        service.answer(
            "GET /api/v1/books/free",
            """{"results":[{"bookId":null,"title":"Emma","authors":["Jane Austen"],"coverUrl":null,"publishedYear":1815,"ebook":true,"audiobook":false,"inLibrary":false,"candidate":$candidate},
               {"bookId":"b2","title":"Walden","authors":["Henry David Thoreau"],"coverUrl":"https://covers.example/w.jpg","publishedYear":1854,"ebook":false,"audiobook":true,"inLibrary":true,"candidate":null}]}""",
        )
        service.answer("POST /api/v1/clubs/c1/library", """{"bookId":"b1"}""")
        val (emma, walden) = backend.freeBooks("c1", "em & ma")
        assertEquals(FreeBook("b2", "Walden", listOf("Henry David Thoreau"), "https://covers.example/w.jpg", 1854, ebook = false, audiobook = true, inLibrary = true, candidate = null), walden)
        assertEquals(ClubLibrary.Editions(ebook = true, audiobook = false), emma.editions)
        assertEquals("b2" to "Emma|Jane Austen|1815", walden.key to emma.key)
        val asked = service.asked("GET /api/v1/books/free").single()
        assertEquals("c1" to "em & ma", asked.param("club") to asked.param("q"))

        backend.addToLibrary("c1", emma)
        backend.addToLibrary("c1", walden)
        assertEquals(listOf(json("""{"candidate":$candidate}"""), json("""{"bookId":"b2"}""")), service.asked("POST /api/v1/clubs/c1/library").map { json(it.body) })
    }

    @Test fun `hands on why one can't be added`() = runBlocking {
        val backend = signedIn()
        val walden = FreeBook("b2", "Walden", ebook = true)
        service.answer("POST /api/v1/clubs/c1/library", """{"error":"The club library is full. Remove a book to add another.","code":"full"}""", 422)
        failure { backend.addToLibrary("c1", walden) }.let { assertEquals("The club library is full. Remove a book to add another." to false, it.forReader to it.isUnsure) }
        service.answer("GET /api/v1/books/free", """{"error":"search_unavailable"}""", 503)
        assertEquals(null, failure { backend.freeBooks("c1", "emma") }.forReader)
    }

    @Test fun `takes one off, and says when it didn't`() = runBlocking {
        val backend = signedIn()
        service.answer("DELETE /rest/v1/club_library_books", """[{"book_id":"b1"}]""")
        backend.removeFromLibrary("c1", "b1")
        val asked = service.asked("DELETE /rest/v1/club_library_books").single()
        assertEquals(listOf("eq.c1", "eq.b1"), listOf("club_id", "book_id").map(asked::param))
        service.answer("DELETE /rest/v1/club_library_books", "[]")
        assertEquals(ClubCareBackend.NOT_YOURS, failure { backend.removeFromLibrary("c1", "b1") }.code)
    }
}
