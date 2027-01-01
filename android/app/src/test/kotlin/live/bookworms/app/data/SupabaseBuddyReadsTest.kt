package live.bookworms.app.data

import kotlinx.coroutines.flow.first
import kotlinx.coroutines.runBlocking
import kotlinx.coroutines.withTimeout
import kotlinx.serialization.json.Json
import live.bookworms.app.auth.TestKeys
import live.bookworms.rules.BuddyMember
import live.bookworms.rules.BuddyRead
import live.bookworms.rules.BuddyRole
import live.bookworms.rules.BuddyWeek
import live.bookworms.rules.Person
import live.bookworms.rules.SpaceBook
import org.junit.Assert.assertEquals
import org.junit.Assert.fail
import org.junit.Rule
import org.junit.Test
import org.junit.rules.TemporaryFolder
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner

/** What the app asks and says about buddy reads, compared with what the iPhone app sends. */
@RunWith(RobolectricTestRunner::class)
class SupabaseBuddyReadsTest {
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
    private fun answers(name: String, body: String, status: Int = 200) = service.answer("POST /rest/v1/rpc/$name", body, status)

    private fun member(id: String, status: String = "joined", role: String = "\"reader\"", percent: String = "null", rated: Boolean = false, rating: String = "null") =
        """{"id":"$id","username":"${id}_reads","display_name":"${id.replaceFirstChar { it.uppercase() }}","avatar_url":null,"status":"$status","role":$role,"percent":$percent,"rated":$rated,"rating":$rating}"""

    private fun read(id: String = "r", status: String = "joined", members: List<String> = listOf(member("me")), weeks: String = "[]", starts: String = "null", ends: String = "null", role: String = "host", invitedBy: String = "null", ended: Boolean = false, book: String = """{"id":"salt","title":"The Salt Road","authors":["Ines Duarte"],"cover_url":"https://covers.example/salt.jpg"}""") =
        """{"id":"$id","created_at":"2026-12-30T10:00:00+00:00","ended":$ended,"starts_on":$starts,"ends_on":$ends,"my_status":"$status","my_role":"$role","invited_by":$invitedBy,"book":$book,"weeks":$weeks,"members":${members.joinToString(",", "[", "]")}}"""

    private fun person(id: String) = Person(id, "${id}_reads", id.replaceFirstChar { it.uppercase() })
    private val road = SpaceBook("salt", "The Salt Road", listOf("Ines Duarte"), "https://covers.example/salt.jpg")
    private val joined = BuddyRead("r", false, null, null, true, BuddyRole.Host, null, road, emptyList(), listOf(BuddyMember(person("me"), true, BuddyRole.Reader, null, false, null)))

    @Test fun `reads one, with who's in it and its weeks`() = runBlocking {
        val backend = signedIn()
        val members = listOf(member("me", role = "\"host\"", percent = "41.00"), member("ana", role = "\"cohost\"", percent = "100", rated = true, rating = "9"), member("leo", "invited"))
        val weeks = """[{"idx":0,"label":"Chapters 1–5","to_percent":26.32,"starts_on":"2026-12-21","ends_on":"2026-12-27"}]"""
        answers("buddy_read", read(members = members, weeks = weeks, starts = "\"2026-12-21\"", ends = "\"2027-01-17T00:00:00\""))
        assertEquals(
            joined.copy(
                starts = "2026-12-21", ends = "2027-01-17", weeks = listOf(BuddyWeek("Chapters 1–5", 26.32, "2026-12-21", "2026-12-27")),
                members = listOf(
                    BuddyMember(person("me"), true, BuddyRole.Host, 41.0, false, null), BuddyMember(person("ana"), true, BuddyRole.CoHost, 100.0, true, 9),
                    BuddyMember(person("leo"), false, BuddyRole.Reader, null, false, null),
                ),
            ),
            backend.buddyRead("r"),
        )
        assertEquals(listOf(json("""{"p_id":"r"}""")), told("buddy_read"))
    }

    @Test fun `one that isn't open to you is none`() = runBlocking {
        val backend = signedIn()
        answers("buddy_read", "null")
        assertEquals(null, backend.buddyRead("r"))
        answers("buddy_read", read(status = "left"))
        assertEquals(null, backend.buddyRead("r"))
        // One this version can't read is another matter.
        answers("buddy_read", read(book = "null"))
        failure { backend.buddyRead("r") }
        answers("buddy_read", """{"code":"XX000","message":"no"}""", 500)
        assertEquals("XX000", failure { backend.buddyRead("r") }.code)
    }

    @Test fun `reads all you're in or asked into`() = runBlocking {
        val backend = signedIn()
        answers("my_buddy_reads", "[${read("i", "invited", role = "reader", invitedBy = "\"Ana\"")},${read("broken", book = "null")},${read(ended = true)}]")
        assertEquals(listOf(joined.copy(id = "i", joined = false, role = BuddyRole.Reader, invitedBy = "Ana"), joined.copy(ended = true)), backend.buddyReads())
        answers("my_buddy_reads", "[]")
        assertEquals(emptyList<BuddyRead>(), backend.buddyReads())
    }

    @Test fun `what it can't read of one is left out alone`() = runBlocking {
        val backend = signedIn()
        answers("buddy_read", read(role = "captain", members = listOf(member("me"), member("gone", "removed"), member("kim", role = "null"), """{"id":"x"}"""), weeks = """[{"label":"Half"},{"label":"All","to_percent":100,"starts_on":"2026-12-21","ends_on":"2026-12-27"}]"""))
        val read = backend.buddyRead("r")!!
        assertEquals(BuddyRole.Reader, read.role)
        assertEquals(listOf("me", "kim"), read.members.map { it.person.id })
        assertEquals(listOf("All"), read.weeks.map { it.label })
    }

    @Test fun `starts one`() = runBlocking {
        val backend = signedIn()
        answers("start_buddy_read", "\"new\"")
        assertEquals("new", backend.startBuddyRead("salt", listOf("ana", "leo"), "2026-12-31", "2027-01-27"))
        backend.startBuddyRead("salt", listOf("ana"), null, null)
        assertEquals(
            listOf("""{"p_book":"salt","p_friends":["ana","leo"],"p_starts_on":"2026-12-31","p_ends_on":"2027-01-27"}""", """{"p_book":"salt","p_friends":["ana"],"p_starts_on":null,"p_ends_on":null}""").map(::json),
            told("start_buddy_read"),
        )
    }

    @Test fun `changes one`() = runBlocking {
        val backend = signedIn()
        for (name in listOf("invite_to_buddy_read", "answer_buddy_read", "leave_buddy_read", "set_buddy_read_schedule", "set_buddy_cohost", "remove_from_buddy_read")) answers(name, "", 204)
        backend.inviteToBuddyRead("r", listOf("ana"))
        backend.answerBuddyRead("r", true)
        backend.answerBuddyRead("r", false)
        backend.leaveBuddyRead("r")
        backend.setBuddySchedule("r", "2026-12-21", "2026-12-27", listOf(BuddyWeek("  All of it ", 100.0, "2026-12-21", "2026-12-27")))
        backend.setBuddySchedule("r", null, null, emptyList())
        backend.setBuddyCohost("r", "ana", true)
        backend.removeFromBuddyRead("r", "ana")
        assertEquals(listOf(json("""{"p_id":"r","p_friends":["ana"]}""")), told("invite_to_buddy_read"))
        assertEquals(listOf(json("""{"p_id":"r","p_join":true}"""), json("""{"p_id":"r","p_join":false}""")), told("answer_buddy_read"))
        assertEquals(listOf(json("""{"p_id":"r"}""")), told("leave_buddy_read"))
        assertEquals(
            listOf(
                json("""{"p_id":"r","p_starts_on":"2026-12-21","p_ends_on":"2026-12-27","p_weeks":[{"label":"All of it","to_percent":100.0,"starts_on":"2026-12-21","ends_on":"2026-12-27"}]}"""),
                json("""{"p_id":"r","p_starts_on":null,"p_ends_on":null,"p_weeks":[]}"""),
            ),
            told("set_buddy_read_schedule"),
        )
        assertEquals(listOf(json("""{"p_id":"r","p_user":"ana","p_cohost":true}""")), told("set_buddy_cohost"))
        assertEquals(listOf(json("""{"p_id":"r","p_user":"ana"}""")), told("remove_from_buddy_read"))
    }

    @Test fun `a no comes in words for the reader`() = runBlocking {
        val backend = signedIn()
        suspend fun no(name: String, code: String, words: String, ask: suspend () -> Unit) = answers(name, """{"code":"$code","message":"$words"}""", if (code == "42501") 403 else 400).let { failure(ask) }.let { it.code to it.forReader }
        assertEquals("P0001" to "You can be in ten buddy reads at once. Leave one first.", no("start_buddy_read", "P0001", "buddy_read_limit") { backend.startBuddyRead("salt", listOf("ana"), null, null) })
        assertEquals("42501" to "You can only invite friends.", no("invite_to_buddy_read", "42501", "not_friends") { backend.inviteToBuddyRead("r", listOf("ana")) })
        assertEquals("42501" to "That buddy read isn't open to you anymore.", no("answer_buddy_read", "42501", "no invitation") { backend.answerBuddyRead("r", true) })
        assertEquals("42501" to "That buddy read isn't open to you anymore.", no("leave_buddy_read", "42501", "not in that buddy read") { backend.leaveBuddyRead("r") })
        assertEquals("P0001" to "That schedule doesn't fit the dates. Split it again.", no("set_buddy_read_schedule", "P0001", "buddy_schedule_invalid") { backend.setBuddySchedule("r", null, null, emptyList()) })
        assertEquals("42501" to "Only the hosts can change that.", no("set_buddy_cohost", "42501", "not_host") { backend.setBuddyCohost("r", "ana", true) })
        assertEquals("42501" to "Only the hosts can change that.", no("remove_from_buddy_read", "42501", "not_host") { backend.removeFromBuddyRead("r", "ana") })
        assertEquals("XX000" to "That didn't go through. Try again.", no("leave_buddy_read", "XX000", "broken") { backend.leaveBuddyRead("r") })
    }

    @Test fun `how long a book is`() = runBlocking {
        val backend = signedIn()
        service.answer("GET /rest/v1/books", """[{"page_count":320}]""")
        assertEquals(320, backend.bookPages("salt"))
        assertEquals("eq.salt", service.asked("GET /rest/v1/books").last().param("id"))
        for (none in listOf("""[{"page_count":null}]""", """[{"page_count":0}]""", "[]")) {
            service.answer("GET /rest/v1/books", none)
            assertEquals(null, backend.bookPages("salt"))
        }
    }
}
