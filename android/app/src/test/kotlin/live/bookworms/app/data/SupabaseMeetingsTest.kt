package live.bookworms.app.data

import java.time.Duration
import java.time.Instant
import kotlinx.coroutines.flow.first
import kotlinx.coroutines.runBlocking
import kotlinx.coroutines.withTimeout
import kotlinx.serialization.json.Json
import live.bookworms.app.auth.TestKeys
import live.bookworms.rules.Coming
import live.bookworms.rules.Person
import live.bookworms.rules.Reads
import live.bookworms.rules.ReportReason
import live.bookworms.rules.SpaceBook
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Assert.fail
import org.junit.Rule
import org.junit.Test
import org.junit.rules.TemporaryFolder
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner

/** What the app asks and says about a club's meetings, compared with what the iPhone app sends. */
@RunWith(RobolectricTestRunner::class)
class SupabaseMeetingsTest {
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

    private val whole = """{"id":"e1","club_id":"c1","club_book_id":"cb1","title":"Chapters 1 to 9","starts_at":"2027-01-07T19:00:00+00:00","ends_at":"2027-01-07T20:30:00+00:00","timezone":"America/New_York","location":"The Anchor","video_url":"https://meet.example/abc","notes":"Bring cake.","updated_at":"2026-12-30T10:00:00+00:00",
        "rsvps":[{"user_id":"ana","response":"going","profile":{"username":"ana","display_name":"Ana Reyes","avatar_url":null}},{"user_id":"blocked","response":"maybe","profile":null},{"user_id":"leo","response":"virtually","profile":null}],"club_book":{"book":{"id":"b1","title":"The Salt Road"}}}"""
    private val bare = """{"id":"e2","club_id":"c1","club_book_id":null,"title":"Book club","starts_at":"2027-02-07T19:00:00+00:00","ends_at":null,"timezone":"UTC","location":null,"video_url":null,"notes":null,"updated_at":"2026-12-30T10:00:00+00:00","rsvps":[],"club_book":null}"""

    @Test fun `reads what's coming`() = runBlocking {
        val backend = signedIn()
        service.answer("GET /rest/v1/meetings", """[$whole,$bare,{"id":"e3","of":"a later version"}]""")
        val (one, two) = backend.comingMeetings("c1").also { assertEquals(2, it.size) }
        assertEquals(
            Meeting(
                "e1", "c1", "Chapters 1 to 9", "2027-01-07T19:00:00+00:00", "2027-01-07T20:30:00+00:00", "America/New_York", "The Anchor", "https://meet.example/abc", "Bring cake.", "cb1", SpaceBook("b1", "The Salt Road"),
                // An answer this version doesn't know is left out, and the meeting stays.
                listOf(Rsvp("ana", Coming.Going, Person("ana", "ana", "Ana Reyes")), Rsvp("blocked", Coming.Maybe)),
            ),
            one,
        )
        assertEquals(Meeting("e2", "c1", "Book club", "2027-02-07T19:00:00+00:00", zone = "UTC"), two)
        val asked = service.asked("GET /rest/v1/meetings").single()
        assertEquals(listOf("eq.c1", Reads.MEETING_COLUMNS.replace(" ", "")), listOf("club_id", "select").map(asked::param))
        assertEquals("starts_at.asc.nullslast", asked.param("order"))
        val from = Instant.parse(asked.param("starts_at")!!.removePrefix("gte."))
        assertTrue("one that began within the last six hours is still on", Duration.between(from, Instant.now()).minusHours(6).abs() < Duration.ofMinutes(1))
    }

    @Test fun `reads the last twenty`() = runBlocking {
        val backend = signedIn()
        service.answer("GET /rest/v1/meetings", "[$whole]")
        assertEquals(listOf("e1"), backend.pastMeetings("c1").map { it.id })
        val asked = service.asked("GET /rest/v1/meetings").single()
        assertEquals(listOf("eq.c1", "20", "starts_at.desc.nullslast"), listOf("club_id", "limit", "order").map(asked::param))
        assertTrue(asked.param("starts_at")!!.startsWith("lt."))
    }

    @Test fun `knows one that's gone from one that couldn't be had`() = runBlocking {
        val backend = signedIn()
        service.answer("GET /rest/v1/meetings", "[$bare]")
        assertEquals("e2", backend.meeting("e2")?.id)
        assertEquals("eq.e2", service.asked("GET /rest/v1/meetings").single().param("id"))
        service.answer("GET /rest/v1/meetings", "[]")
        assertNull(backend.meeting("e2"))
        service.answer("GET /rest/v1/meetings", """{"code":"XX000","message":"no"}""", 500)
        assertEquals("XX000", failure { backend.meeting("e2") }.code)
        service.answer("GET /rest/v1/meetings", """[{"id":"e3"}]""")
        assertEquals("unreadable", failure { backend.meeting("e3") }.code)
    }

    @Test fun `looks when clubs meet about a book`() = runBlocking {
        val backend = signedIn()
        assertEquals(emptyList<BookMeeting>(), backend.meetingsAbout(emptyList()))
        service.answer("GET /rest/v1/meetings", """[{"id":"e1","club_id":"c1","club_book_id":"cb1","title":"x","starts_at":"2027-01-07T19:00:00+00:00","club_book":{"book_id":"b1"}}]""")
        assertEquals(listOf(BookMeeting("e1", "cb1", "2027-01-07T19:00:00+00:00")), backend.meetingsAbout(listOf("cb1", "cb2")))
        val asked = service.asked("GET /rest/v1/meetings").single()
        assertEquals(listOf("in.(cb1,cb2)", "10", "starts_at.asc.nullslast", Reads.NEXT_MEETING_COLUMNS.replace(" ", "")), listOf("club_book_id", "limit", "order", "select").map { asked.param(it)?.replace("\"", "") })
        assertTrue("none that has begun", asked.param("starts_at")!!.startsWith("gt."))
    }

    @Test fun `says whether you come, and takes it back`() = runBlocking {
        val backend = signedIn()
        service.answer("POST /rest/v1/meeting_rsvps", "", 201)
        service.answer("DELETE /rest/v1/meeting_rsvps", "", 204)
        backend.answerMeeting("e1", Coming.No)
        backend.answerMeeting("e1", null)
        val said = service.asked("POST /rest/v1/meeting_rsvps").single()
        assertEquals(json("""[{"meeting_id":"e1","user_id":"$ME","response":"not_going"}]"""), json(said.body))
        assertEquals("meeting_id,user_id", said.param("on_conflict"))
        assertTrue("another answer takes its place", said.request.headers["Prefer"].orEmpty().contains("resolution=merge-duplicates"))
        val back = service.asked("DELETE /rest/v1/meeting_rsvps").single()
        assertEquals(listOf("eq.e1", "eq.$ME"), listOf("meeting_id", "user_id").map(back::param))
        service.answer("POST /rest/v1/meeting_rsvps", """{"code":"42501","message":"no"}""", 403)
        assertEquals(ClubCareBackend.NOT_YOURS, failure { backend.answerMeeting("e1", Coming.Going) }.code)
    }

    private val plan = MeetingPlan("Chapters 1 to 9", Instant.parse("2027-01-07T19:00:00Z"), Instant.parse("2027-01-07T20:30:00Z"), "America/New_York", "The Anchor", "https://meet.example/abc", "Bring cake.", "cb1")
    private val empty = MeetingPlan("Book club", Instant.parse("2027-02-07T19:00:00Z"), Instant.parse("2027-02-07T20:00:00Z"), "UTC")

    @Test fun `schedules one and changes it`() = runBlocking {
        val backend = signedIn()
        service.answer("POST /rest/v1/meetings", "", 201)
        service.answer("PATCH /rest/v1/meetings", """[{"id":"e1"}]""")
        backend.scheduleMeeting("c1", plan)
        backend.changeMeeting("c1", "e1", empty)
        val said = """{"club_id":"c1","title":"Chapters 1 to 9","starts_at":"2027-01-07T19:00:00Z","ends_at":"2027-01-07T20:30:00Z","timezone":"America/New_York","location":"The Anchor","video_url":"https://meet.example/abc","notes":"Bring cake.","club_book_id":"cb1"}"""
        assertEquals(json("[$said]"), json(service.asked("POST /rest/v1/meetings").single().body))
        val changed = service.asked("PATCH /rest/v1/meetings").single()
        assertEquals("what was emptied is said too, or it would stay", json("""{"title":"Book club","starts_at":"2027-02-07T19:00:00Z","ends_at":"2027-02-07T20:00:00Z","timezone":"UTC","location":null,"video_url":null,"notes":null,"club_book_id":null}"""), json(changed.body))
        assertEquals(listOf("eq.e1", "eq.c1"), listOf("id", "club_id").map(changed::param))
        service.answer("PATCH /rest/v1/meetings", "[]")
        assertEquals("no row is a no", ClubCareBackend.NOT_YOURS, failure { backend.changeMeeting("c1", "e1", plan) }.code)
    }

    @Test fun `calls one off, and reports one`() = runBlocking {
        val backend = signedIn()
        service.answer("DELETE /rest/v1/meetings", """[{"id":"e1"}]""")
        service.answer("POST /rest/v1/reports", "", 201)
        backend.callOffMeeting("c1", "e1")
        assertEquals(listOf("eq.e1", "eq.c1"), listOf("id", "club_id").map(service.asked("DELETE /rest/v1/meetings").single()::param))
        backend.reportMeeting("e1", ReportReason.Spam, " An ad. ")
        assertEquals(json("""[{"subject_type":"meeting","subject_id":"e1","reason":"spam","details":"An ad."}]"""), json(service.asked("POST /rest/v1/reports").single().body))
        service.answer("DELETE /rest/v1/meetings", "[]")
        assertEquals(ClubCareBackend.NOT_YOURS, failure { backend.callOffMeeting("c1", "e1") }.code)
    }

    @Test fun `knows when a meeting is as it was planned`() {
        val meeting = Meeting("e1", "c1", plan.title, "2027-01-07T19:00:00+00:00", "2027-01-07T20:30:00+00:00", plan.zone, plan.place, plan.video, plan.notes, plan.clubBookId, SpaceBook("b1", "The Salt Road"))
        assertTrue(meeting.isAs(plan))
        for (other in listOf(plan.copy(title = "x"), plan.copy(at = plan.at.plusSeconds(60)), plan.copy(ends = plan.ends.plusSeconds(60)), plan.copy(zone = "UTC"), plan.copy(place = null), plan.copy(video = null), plan.copy(notes = "x"), plan.copy(clubBookId = null)))
            assertEquals("$other", false, meeting.isAs(other))
    }
}
