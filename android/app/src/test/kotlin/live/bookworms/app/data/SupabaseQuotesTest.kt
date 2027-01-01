package live.bookworms.app.data

import java.time.OffsetDateTime
import java.time.ZoneId
import kotlinx.coroutines.flow.first
import kotlinx.coroutines.runBlocking
import kotlinx.coroutines.withTimeout
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.JsonNull
import kotlinx.serialization.json.jsonObject
import kotlinx.serialization.json.jsonPrimitive
import live.bookworms.app.auth.TestKeys
import live.bookworms.rules.Moment
import live.bookworms.rules.PictureLook
import live.bookworms.rules.PictureShape
import live.bookworms.rules.QuotePlace
import live.bookworms.rules.ReportReason
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Assert.fail
import org.junit.Rule
import org.junit.Test
import org.junit.rules.TemporaryFolder
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner

/** What the app asks and saves about quotes, compared with what the iPhone app sends. */
@RunWith(RobolectricTestRunner::class)
class SupabaseQuotesTest {
    @get:Rule val folder = TemporaryFolder()

    private val service = PretendService()
    private val new = NewQuote("Beware.", "The sign over the door.", QuotePlace(12.5, "Chapter 3"), onlyMe = false)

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

    /** What was sent, each time. A single row can go as a list of one. */
    private fun sent(part: String) = service.asked(part).map { asked -> json(asked.body.toByteArray(Charsets.ISO_8859_1).decodeToString()).let { (it as? JsonArray)?.single() ?: it } }

    private fun one(part: String) = service.asked(part).single()

    @Test fun `a book's quotes, and how many wait further on`() = runBlocking {
        val backend = signedIn()
        service.answer(
            "rpc/book_quotes",
            """{"viewer":"reading","locked_count":2,"next_locked_percent":61.4,"quotes":[
                {"id":"q1","user_id":"$ME","username":"sam","display_name":"Sam","avatar_url":null,"book_id":"b1","body":"Beware.","note":"Mine","percent":12.5,"place_label":"Chapter 3","visibility":"private","pinned":true,"source":"manual","created_at":"2026-12-01T00:00:00Z","mine":true,"covered":false},
                {"id":"q2","user_id":"u2","username":"ana","display_name":"Ana","avatar_url":"a.png","book_id":"b1","body":"Careful.","note":null,"percent":3,"place_label":null,"visibility":"shelf","pinned":false,"source":"reader","created_at":"2026-12-01T00:00:00Z","mine":false,"covered":true}]}""",
        )
        assertEquals(
            BookQuotes(
                listOf(
                    SavedQuote("q1", ME, "Beware.", "Mine", 12.5, "Chapter 3", "private", pinned = true, mine = true, username = "sam", displayName = "Sam"),
                    SavedQuote("q2", "u2", "Careful.", percent = 3.0, covered = true, username = "ana", displayName = "Ana", avatarUrl = "a.png"),
                ),
                lockedCount = 2, nextLockedPercent = 61.4,
            ),
            backend.quotes("b1"),
        )
        assertEquals(json("""{"p_book":"b1"}"""), sent("rpc/book_quotes").single())
    }

    @Test fun `a new one says which book it's from`() = runBlocking {
        val backend = signedIn()
        service.answer("POST /rest/v1/quotes", "", 201)
        backend.addQuote("b1", new)
        assertEquals(
            json("""{"book_id":"b1","source":"manual","body":"Beware.","note":"The sign over the door.","percent":12.5,"place_label":"Chapter 3","visibility":"shelf"}"""),
            sent("/rest/v1/quotes").single(),
        )
    }

    @Test fun `a changed one says all of itself, also what's empty now`() = runBlocking {
        val backend = signedIn()
        service.answer("PATCH /rest/v1/quotes", """[{"id":"q1"}]""")
        backend.changeQuote("q1", NewQuote("Beware!", null, QuotePlace(), onlyMe = true))
        assertEquals("eq.q1", one("/rest/v1/quotes").param("id"))
        assertEquals(json("""{"body":"Beware!","note":null,"percent":null,"place_label":null,"visibility":"private"}"""), sent("/rest/v1/quotes").single())
    }

    @Test fun `one that was deleted elsewhere is gone`() = runBlocking {
        val backend = signedIn()
        service.answer("PATCH /rest/v1/quotes", "[]")
        assertEquals(BackendError.GONE, failure { backend.changeQuote("q1", new) }.code)
        assertEquals(BackendError.GONE, failure { backend.pinQuote("q1", true) }.code)
    }

    @Test fun `the database's limits come in words`() = runBlocking {
        val backend = signedIn()
        service.answer("POST /rest/v1/quotes", """{"code":"23514","message":"A book can have 100 quotes at most.","details":null,"hint":null}""", 400)
        assertEquals("A book can have 100 quotes at most.", failure { backend.addQuote("b1", new) }.forReader)
        service.answer("POST /rest/v1/quotes", """{"code":"23514","message":"new row violates check constraint \"quotes_body_length\"","details":null,"hint":null}""", 400)
        assertEquals("That quote couldn't be saved. Check its length and where it is in the book.", failure { backend.addQuote("b1", new) }.forReader)
        service.answer("PATCH /rest/v1/quotes", """{"code":"23514","message":"Three quotes can be pinned. Unpin one first.","details":null,"hint":null}""", 400)
        assertEquals("Three quotes can be pinned. Unpin one first.", failure { backend.pinQuote("q1", true) }.forReader)
        service.answer("POST /rest/v1/quotes", """{"code":"42501","message":"permission denied","details":null,"hint":null}""", 403)
        assertNull(failure { backend.addQuote("b1", new) }.forReader)
    }

    @Test fun `it's pinned as of now, and taken down with nothing`() = runBlocking {
        val backend = signedIn()
        service.answer("PATCH /rest/v1/quotes", """[{"id":"q1"}]""")
        backend.pinQuote("q1", true)
        backend.pinQuote("q1", false)
        val (up, down) = sent("/rest/v1/quotes").map { it.jsonObject }
        assertEquals(setOf("pinned_at"), up.keys)
        OffsetDateTime.parse(up.getValue("pinned_at").jsonPrimitive.content)
        assertEquals(JsonNull, down.getValue("pinned_at"))
    }

    @Test fun `one is deleted by its id`() = runBlocking {
        val backend = signedIn()
        service.answer("DELETE /rest/v1/quotes", "", 204)
        backend.deleteQuote("q1")
        assertEquals("eq.q1", one("/rest/v1/quotes").param("id"))
    }

    @Test fun `a report names the quote, and a second one is fine`() = runBlocking {
        val backend = signedIn()
        service.answer("/rest/v1/reports", "", 201)
        backend.reportQuote("q2", ReportReason.entries.first(), "  Not from the book ")
        assertEquals(json("""{"subject_type":"quote","subject_id":"q2","reason":"${ReportReason.entries.first().key}","details":"Not from the book"}"""), sent("/rest/v1/reports").single())
        service.answer("/rest/v1/reports", """{"code":"23505","message":"duplicate","details":null,"hint":null}""", 409)
        backend.reportQuote("q2", ReportReason.entries.first(), null)
    }

    @Test fun `your clubs with the book`() = runBlocking {
        val backend = signedIn()
        service.answer("/rest/v1/club_books", """[{"id":"cb1","status":"finished","club":{"id":"c1","name":"Night Owls"}},{"id":"cb2","status":"current","club":{"id":"c2","name":"Leaves"}}]""")
        assertEquals(listOf(ClubRead("cb1", "Night Owls", "finished", "c1"), ClubRead("cb2", "Leaves", "current", "c2")), backend.clubsReading("b1"))
        assertEquals("eq.b1", one("/rest/v1/club_books").param("book_id"))
    }

    @Test fun `a post stands at its place in the discussion`() = runBlocking {
        val backend = signedIn()
        service.answer("/rest/v1/comments", "", 201)
        backend.postQuote("cb1", "“Beware.”", 12.5, "Chapter 3")
        backend.postQuote("cb1", "“Beware.”", 0.0, null)
        assertEquals(
            listOf(
                json("""{"club_book_id":"cb1","parent_id":null,"body":"“Beware.”","anchor_percent":12.5,"anchor_label":"Chapter 3"}"""),
                json("""{"club_book_id":"cb1","parent_id":null,"body":"“Beware.”","anchor_percent":0.0,"anchor_label":null}"""),
            ),
            sent("/rest/v1/comments"),
        )
    }

    @Test fun `whether you posted it is looked up at its place`() = runBlocking {
        val backend = signedIn()
        service.answer("/rest/v1/comments", """[{"body":"“Beware.”"}]""")
        assertTrue(backend.hasPosted("cb1", "“Beware.”", 12.5))
        assertFalse(backend.hasPosted("cb1", "“Beware!”", 12.5))
        val asked = service.asked("/rest/v1/comments").first()
        assertEquals(listOf("eq.cb1", "eq.$ME", "eq.12.5"), listOf("club_book_id", "author_id", "anchor_percent").map(asked::param))
    }

    @Test fun `its picture is drawn from the words themselves`() = runBlocking {
        val backend = signedIn()
        service.answer("POST /api/v1/quote-card", "a picture")
        val zone = ZoneId.of("America/New_York")
        assertEquals("a picture", backend.picture(Moment.Quote("Beware.", "Emma", "Jane Austen", "c.png", "b1"), PictureShape.Tall, PictureLook.Paper, zone).decodeToString())
        backend.picture(Moment.Quote("Beware.", "Emma", null, null, "b1"), PictureShape.Square, PictureLook.Night, zone)
        assertEquals(
            listOf(
                json("""{"body":"Beware.","title":"Emma","author":"Jane Austen","coverUrl":"c.png","shape":"tall","theme":"paper"}"""),
                json("""{"body":"Beware.","title":"Emma","author":null,"coverUrl":null,"shape":"square","theme":"night"}"""),
            ),
            sent("/api/v1/quote-card"),
        )
    }
}
