package live.bookworms.app.data

import java.time.ZoneId
import kotlinx.coroutines.flow.first
import kotlinx.coroutines.runBlocking
import kotlinx.coroutines.withTimeout
import kotlinx.serialization.json.Json
import live.bookworms.app.auth.TestKeys
import live.bookworms.rules.Moment
import live.bookworms.rules.PictureLook
import live.bookworms.rules.PictureShape
import live.bookworms.rules.ReadingPicture
import live.bookworms.rules.WrapLine
import live.bookworms.rules.WrapMonth
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Assert.fail
import org.junit.Rule
import org.junit.Test
import org.junit.rules.TemporaryFolder
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner

/** What the app asks the website to draw, compared with what the iPhone app sends. */
@RunWith(RobolectricTestRunner::class)
class SupabasePicturesTest {
    @get:Rule val folder = TemporaryFolder()

    private val service = PretendService()
    private val zone = ZoneId.of("America/New_York")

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

    @Test fun `each picture is asked for by what it's of`() = runBlocking {
        val backend = signedIn()
        service.answer("POST /api/v1/share-card", "a picture")
        val asked = listOf(
            Moment.Finished("b1", "Emma") to """{"kind":"finished","bookId":"b1","shape":"square","theme":"night"}""",
            Moment.Streak(5) to """{"kind":"streak","tz":"America/New_York","shape":"square","theme":"night"}""",
            Moment.Year(2026) to """{"kind":"year","year":2026,"shape":"square","theme":"night"}""",
            Moment.YearColor(2026) to """{"kind":"year_color","year":2026,"tz":"America/New_York","shape":"square","theme":"night"}""",
            Moment.Reading(ReadingPicture.TopShelf) to """{"kind":"top_shelf","tz":"America/New_York","shape":"square","theme":"night"}""",
            Moment.Portrait to """{"kind":"portrait","tz":"America/New_York","shape":"square","theme":"night"}""",
            Moment.Match("u2", named = true) to """{"kind":"reading_match","friendId":"u2","named":true,"shape":"square","theme":"night"}""",
            Moment.ClubPick("cb1", "b1", "Tidewater", "Emma") to """{"kind":"club_pick","clubBookId":"cb1","shape":"square","theme":"night"}""",
            Moment.ClubFinish("cb1", "b1", "Tidewater") to """{"kind":"club_finish","clubBookId":"cb1","shape":"square","theme":"night"}""",
            Moment.ClubCard("c1", "Tidewater") to """{"kind":"club_card","clubId":"c1","tz":"America/New_York","shape":"square","theme":"night"}""",
            Moment.ClubShowing("c1", "Tidewater", upNext = false, code = "N7J9Z83NQA") to """{"kind":"club_showing","clubId":"c1","shape":"square","theme":"night"}""",
            Moment.LibraryCard("sam") to """{"kind":"library_card","tz":"America/New_York","named":true,"shape":"square","theme":"night"}""",
            Moment.CheckoutCard("sam", named = false) to """{"kind":"checkout_card","tz":"America/New_York","named":false,"shape":"square","theme":"night"}""",
            Moment.Month("2026-11", "November 2026", listOf("books", "best_day"), covers = false) to
                """{"kind":"month","month":"2026-11","tz":"America/New_York","show":["books","best_day"],"covers":false,"shape":"square","theme":"night"}""",
        )
        for ((moment, _) in asked) assertEquals("a picture", backend.picture(moment, PictureShape.Square, PictureLook.Night, zone).decodeToString())
        val sent = service.asked("/api/v1/share-card")
        assertEquals(asked.map { Json.parseToJsonElement(it.second) }, sent.map { Json.parseToJsonElement(it.body) })
        assertEquals("Bearer access-1", sent.first().bearer)
        backend.picture(Moment.Year(2026), PictureShape.Tall, PictureLook.Paper, zone)
        assertEquals(Json.parseToJsonElement("""{"kind":"year","year":2026,"shape":"tall","theme":"paper"}"""), Json.parseToJsonElement(service.asked("/api/v1/share-card").last().body))
    }

    @Test fun `why there's nothing to draw comes in the website's words`() = runBlocking {
        val backend = signedIn()
        service.answer("/api/v1/share-card", """{"error":"empty","message":"There's no streak to share yet."}""", 422)
        assertEquals("There's no streak to share yet.", failure { backend.picture(Moment.Streak(5), PictureShape.Square, PictureLook.Night, zone) }.forReader)
        service.answer("/api/v1/share-card", """{"error":"bad request"}""", 400)
        assertEquals("one that isn't for you stays one", null, failure { backend.picture(Moment.Streak(5), PictureShape.Square, PictureLook.Night, zone) }.forReader)
        service.offline = true
        assertNull(failure { backend.picture(Moment.Streak(5), PictureShape.Square, PictureLook.Night, zone) }.status)
    }

    @Test fun `the months there are, with the numbers this app knows`() = runBlocking {
        val backend = signedIn()
        service.answer(
            "GET /api/v1/month-wrap",
            """{"months":[{"month":"2026-12","title":"December 2026","stats":[{"stat":"books","name":"Books finished","text":"4 books finished"},{"stat":"naps","name":"Naps","text":"2 naps"}],"hasCovers":true},{"month":"2026-11","title":"November 2026","stats":[]}]}""",
        )
        assertEquals(listOf(WrapMonth("2026-12", "December 2026", listOf(WrapLine("books", "4 books finished")), hasCovers = true), WrapMonth("2026-11", "November 2026")), backend.monthWraps(zone))
        assertEquals("America/New_York", service.asked("month-wrap").single().param("tz"))
    }
}
