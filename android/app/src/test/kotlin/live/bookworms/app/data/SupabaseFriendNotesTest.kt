package live.bookworms.app.data

import java.time.Instant
import kotlinx.coroutines.flow.first
import kotlinx.coroutines.runBlocking
import kotlinx.coroutines.withTimeout
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.JsonArray
import live.bookworms.app.auth.TestKeys
import live.bookworms.rules.NoteKind
import live.bookworms.rules.Person
import live.bookworms.rules.Reads
import live.bookworms.rules.ReportReason
import live.bookworms.rules.SpaceBook
import org.junit.Assert.assertEquals
import org.junit.Assert.fail
import org.junit.Rule
import org.junit.Test
import org.junit.rules.TemporaryFolder
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner

/** What the app asks and says about recommendations and notes at a spot, compared with what the iPhone app sends. */
@RunWith(RobolectricTestRunner::class)
class SupabaseFriendNotesTest {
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
    private fun told(name: String) = service.asked("POST /rest/v1/rpc/$name").map { json(it.body) }

    private val ana = Person("ana", "ana_reads", "Ana Reyes")
    private val me = Person(ME, "sam", "Sam Rivers")
    private val road = SpaceBook("salt", "The Salt Road", listOf("Ines Duarte", "Tom Okafor"), "https://covers.example/salt.jpg")

    private fun person(who: Person?) = who?.let { """{"id":"${it.id}","username":"${it.username}","display_name":"${it.displayName}","avatar_url":null}""" } ?: "null"
    private val book = """{"id":"salt","title":"The Salt Road","authors":["Ines Duarte","Tom Okafor"],"cover_url":"https://covers.example/salt.jpg"}"""
    private fun note(id: String, kind: String = "recommend", percent: String = "null", words: String? = "So you.", reached: String? = null, outcome: String? = null, author: Person? = ana, recipient: Person? = me, book: String = this.book) =
        """{"id":"$id","kind":"$kind","percent":$percent,"body":${words?.let { "\"$it\"" }},"created_at":"2026-12-30T10:00:00+00:00","reached_at":${reached?.let { "\"$it\"" }},"outcome":${outcome?.let { "\"$it\"" }},"author":${person(author)},"recipient":${person(recipient)},"book":$book}"""

    private val waiting = """{"id":"w","created_at":"2026-12-30T10:00:00+00:00","percent":62.50,"book_id":"salt","book_title":"The Salt Road","book_authors":["Ines Duarte","Tom Okafor"],"book_cover_url":"https://covers.example/salt.jpg","author_id":"ana","author_username":"ana_reads","author_display_name":"Ana Reyes","author_avatar_url":null}"""

    private val at = "2026-12-30T10:00:00+00:00"

    @Test fun `reads what friends sent you`() = runBlocking {
        val backend = signedIn()
        service.answer("kind=eq.recommend", "[${note("r")},${note("old", kind = "poke")},${note("gone", author = null, words = null)}]")
        service.answer("kind=eq.spot", "[${note("s", "spot", "45.00", "Wow.", reached = "2026-12-31T08:00:00+00:00")}]")
        service.answer("POST /rest/v1/rpc/waiting_notes", "[$waiting]")
        assertEquals(
            NotesForYou(
                listOf(FriendNote("r", NoteKind.Recommend, null, "So you.", at, null, false, ana, me, road), FriendNote("gone", NoteKind.Recommend, null, null, at, null, false, null, me, road)),
                listOf(FriendNote("s", NoteKind.Spot, 45.0, "Wow.", at, "2026-12-31T08:00:00+00:00", false, ana, me, road)),
                listOf(WaitingNote("w", at, 62.5, road, ana)),
            ),
            backend.notesForYou(Instant.parse("2026-12-17T12:00:00Z")),
        )
        val (recommended, reached) = service.asked("GET /rest/v1/friend_notes").sortedBy { it.param("kind") }
        for (asked in listOf(recommended, reached)) {
            assertEquals(Reads.FRIEND_NOTE_COLUMNS.filterNot { it.isWhitespace() }, asked.param("select")!!.filterNot { it.isWhitespace() })
            assertEquals("eq.$ME", asked.param("recipient_id"))
        }
        assertEquals(listOf("is.null", "created_at.desc", "30"), listOf("outcome", "order", "limit").map { recommended.param(it)?.removeSuffix(".nullslast") })
        assertEquals(listOf("gte.2026-12-17T12:00:00Z", "reached_at.desc", "20"), listOf("reached_at", "order", "limit").map { reached.param(it)?.removeSuffix(".nullslast") })
        assertEquals(listOf(json("""{"p_book":null}""")), told("waiting_notes"))
    }

    @Test fun `reads all there is about one book`() = runBlocking {
        val backend = signedIn()
        service.answer("GET /rest/v1/friend_notes", "[${note("r", outcome = "added")},${note("no", outcome = "dismissed")}]")
        service.answer("POST /rest/v1/rpc/sent_friend_notes", "[${note("mine", "spot", "100", author = me, recipient = ana)}]")
        service.answer("POST /rest/v1/rpc/waiting_notes", "[$waiting]")
        assertEquals(
            BookNotes(
                listOf(FriendNote("r", NoteKind.Recommend, null, "So you.", at, null, true, ana, me, road)),
                listOf(FriendNote("mine", NoteKind.Spot, 100.0, "So you.", at, null, false, me, ana, road)),
                listOf(WaitingNote("w", at, 62.5, road, ana)),
            ),
            backend.bookNotes("salt"),
        )
        val asked = service.asked("GET /rest/v1/friend_notes").single()
        assertEquals(listOf("eq.salt", "eq.$ME", "created_at.desc", "100"), listOf("book_id", "recipient_id", "order", "limit").map { asked.param(it)?.removeSuffix(".nullslast") })
        assertEquals(listOf(json("""{"p_book":"salt"}""")), told("sent_friend_notes"))
        assertEquals(listOf(json("""{"p_book":"salt"}""")), told("waiting_notes"))
        assertEquals(listOf("mine"), backend.sentNotes("salt").map { it.id })
    }

    @Test fun `one part that can't be asked isn't an empty one`() = runBlocking {
        val backend = signedIn()
        service.answer("GET /rest/v1/friend_notes", "[]")
        service.answer("POST /rest/v1/rpc/sent_friend_notes", "[]")
        service.answer("POST /rest/v1/rpc/waiting_notes", """{"code":"XX000","message":"no"}""", 500)
        assertEquals("XX000", failure { backend.bookNotes("salt") }.code)
        assertEquals("XX000", failure { backend.notesForYou(Instant.EPOCH) }.code)
    }

    @Test fun `a book without its row leaves the note`() = runBlocking {
        val backend = signedIn()
        service.answer("POST /rest/v1/rpc/sent_friend_notes", "[${note("mine", author = me, recipient = ana, book = "null")}]")
        assertEquals(null, backend.sentNotes("salt").single().book)
    }

    @Test fun `sends one to a friend`() = runBlocking {
        val backend = signedIn()
        service.answer("POST /rest/v1/friend_notes", "", 201)
        backend.sendFriendNote("ana", "salt", NoteKind.Recommend, null, "  This is so you.  ")
        backend.sendFriendNote("ana", "salt", NoteKind.Recommend, null, "   ")
        backend.sendFriendNote("leo", "salt", NoteKind.Spot, 45, "Wow.")
        assertEquals(
            listOf(
                """{"recipient_id":"ana","book_id":"salt","kind":"recommend","percent":null,"body":"This is so you."}""",
                """{"recipient_id":"ana","book_id":"salt","kind":"recommend","percent":null,"body":null}""",
                """{"recipient_id":"leo","book_id":"salt","kind":"spot","percent":45,"body":"Wow."}""",
            ).map(::json),
            service.asked("POST /rest/v1/friend_notes").map { json(it.body).let { one -> (one as? JsonArray)?.single() ?: one } },
        )
    }

    @Test fun `a no comes in words for the reader`() = runBlocking {
        val backend = signedIn()
        suspend fun no(code: String, words: String, status: Int) = service.answer("POST /rest/v1/friend_notes", """{"code":"$code","message":"$words"}""", status).let { failure { backend.sendFriendNote("ana", "salt", NoteKind.Recommend, null, null) } }.let { it.code to it.forReader }
        assertEquals(FriendNotesBackend.TOO_MANY to "You've sent a lot today. Try again tomorrow.", no("P0001", "friend_note_rate_limit", 400))
        assertEquals(FriendNotesBackend.SENT_ALREADY to "You've already recommended this book to them.", no("23505", "duplicate key value violates unique constraint friend_notes_one_recommendation", 409))
        assertEquals("42501" to "You can only send this to a friend.", no("42501", "new row violates row-level security policy for table friend_notes", 403))
    }

    @Test fun `takes one away, puts one away and reports one`() = runBlocking {
        val backend = signedIn()
        service.answer("POST /rest/v1/rpc/delete_friend_note", "true")
        backend.deleteFriendNote("n")
        assertEquals(listOf(json("""{"p_note":"n"}""")), told("delete_friend_note"))
        service.answer("POST /rest/v1/rpc/delete_friend_note", "false")
        assertEquals(BackendError.GONE, failure { backend.deleteFriendNote("n") }.code)

        service.answer("POST /rest/v1/rpc/dismiss_recommendation", "", 204)
        backend.dismissRecommendation("r")
        assertEquals(listOf(json("""{"p_note":"r"}""")), told("dismiss_recommendation"))

        service.answer("POST /rest/v1/reports", "", 201)
        backend.reportFriendNote("n", ReportReason.Spoilers, null)
        val report = json(service.asked("POST /rest/v1/reports").single().body).toString()
        assertEquals(listOf(true, true), listOf("\"friend_note\"" in report, "\"n\"" in report))
    }
}
