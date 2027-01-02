package live.bookworms.app.data

import java.time.Duration
import java.time.Instant
import kotlinx.coroutines.flow.first
import kotlinx.coroutines.runBlocking
import kotlinx.coroutines.withTimeout
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.JsonArray
import live.bookworms.app.auth.TestKeys
import live.bookworms.rules.Cheer
import live.bookworms.rules.CheeredCopy
import live.bookworms.rules.CheeredLog
import live.bookworms.rules.CheeredShelf
import live.bookworms.rules.CheeredTrophy
import live.bookworms.rules.FriendBook
import live.bookworms.rules.GivenCheer
import live.bookworms.rules.Person
import live.bookworms.rules.Reads
import live.bookworms.rules.ReceivedCheer
import live.bookworms.rules.ReportReason
import live.bookworms.rules.ReviewPart
import live.bookworms.rules.StampTone
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Assert.fail
import org.junit.Rule
import org.junit.Test
import org.junit.rules.TemporaryFolder
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner

/** What the app asks and saves about what friends do, compared with what the iPhone app sends. */
@RunWith(RobolectricTestRunner::class)
class SupabaseActivityTest {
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
    private fun sent(part: String) = json(one(part).body).let { (it as? JsonArray)?.single() ?: it }
    private fun daysAgo(gte: String?) = Duration.between(Instant.parse(gte!!.removePrefix("gte.")), Instant.now()).toMinutes() / 1440.0

    private val at = "2026-12-31T10:00:00+00:00"
    private val emma = FriendBook("b1", "Emma", "Jane Austen", "https://covers.example/e.jpg")
    private val emmaRow = """{"id":"b1","title":"Emma","authors":["Jane Austen","Another"],"cover_url":"https://covers.example/e.jpg"}"""
    private fun who(id: String) = """{"id":"$id","username":"${id}_reads","display_name":"${id.replaceFirstChar(Char::uppercase)}","avatar_url":null}"""
    private fun person(id: String) = Person(id, "${id}_reads", id.replaceFirstChar(Char::uppercase))

    private fun card(id: String = "c1", user: String = who("ana"), book: String = emmaRow, more: String = "") =
        """{"id":"$id","user":$user,"book":$book,"status":"finished","at":"$at"$more}"""

    private val full = """,
        "rating":9,"review":"The picnic!","review_has_spoilers":true,"moods":["funny","tense"],"pace":"slow","finished_on":"2026-12-30","waits":false,"my_percent":41.5,
        "cheers":[{"emoji":"clap","from_user":"leo"}],"reply_count":2,"last_reply":{"author_id":"leo","author_name":"Leo Park","body":"Badly done.","created_at":"$at"}"""
    private val read = ReviewCard(
        "c1", person("ana"), emma, "finished", at, rating = 9, review = "The picnic!", spoilers = true, moods = listOf("funny", "tense"), pace = "slow", finishedOn = "2026-12-30",
        myPercent = 41.5, cheers = listOf(GivenCheer("clap", "leo")), replies = 2, last = LastReply("leo", "Leo Park", "Badly done.", at),
    )

    @Test fun `what friends finished, rated or reviewed`() = runBlocking {
        val backend = signedIn()
        service.answer("rpc/review_feed", "[${card(more = full)},${card("c2", more = ""","waits":true,"rating":null,"review":null,"moods":[],"pace":null,"finished_on":null,"my_percent":null,"cheers":[],"reply_count":0,"last_reply":null""")},${card("c3", user = "null")},${card("c4", book = "null")}]")
        assertEquals(listOf(read, ReviewCard("c2", person("ana"), emma, "finished", at, waits = true)), backend.reviewFeed(listOf("ana", "leo")))
        assertEquals(json("""{"p_users":["ana","leo"],"p_days":14,"p_limit":20}"""), json(one("rpc/review_feed").body))
    }

    @Test fun `the quotes friends share`() = runBlocking {
        val backend = signedIn()
        service.answer("/rest/v1/quotes", """[{"id":"q1","created_at":"$at","user":${who("ana")},"book":$emmaRow},{"id":"q2","created_at":"$at","user":null,"book":$emmaRow},{"id":"q3","created_at":"$at","user":${who("ana")},"book":null}]""")
        assertEquals(listOf(QuoteSave("q1", at, person("ana"), emma)), backend.quoteSaves(listOf("ana")))
        val asked = one("/rest/v1/quotes")
        assertEquals(Reads.FRIEND_QUOTE_COLUMNS.replace(" ", ""), asked.param("select")?.replace(" ", ""))
        assertEquals("in.(ana)", asked.param("user_id")?.replace("\"", ""))
        assertEquals("eq.shelf", asked.param("visibility"))
        assertEquals("200", asked.param("limit"))
        assertEquals("created_at.desc", asked.param("order")?.substringBefore(".nulls"))
        assertEquals(14.0, daysAgo(asked.param("created_at")), 0.01)
    }

    @Test fun `asks nothing about nobody`() = runBlocking {
        val backend = signedIn()
        assertTrue(backend.reviewFeed(emptyList()).isEmpty() && backend.quoteSaves(emptyList()).isEmpty() && backend.trophyFeed(emptyList()).isEmpty())
        assertTrue(service.asked("/rest/v1/").isEmpty())
    }

    @Test fun `the cheers you got, without those for something that's gone`() = runBlocking {
        val backend = signedIn()
        fun cheer(emoji: String = "fire", from: String = who("ana"), what: String) = """{"id":1,"emoji":"$emoji","created_at":"$at","from":$from,"event":null,"achievement":null,"copy":null,"shelf":null}""".replace(""""${what.substringBefore(":").trim('"')}":null""", what)
        service.answer(
            "/rest/v1/cheers",
            listOf(
                cheer(what = """"event":{"id":7,"percent":62.5,"book":$emmaRow}"""),
                cheer(what = """"copy":{"id":"c1","rating":9,"review":"","book":$emmaRow}"""),
                cheer(what = """"copy":{"id":"c2","rating":null,"review":null,"book":null}"""),
                cheer(what = """"achievement":{"id":5,"key":"critic","level":2}"""),
                cheer(what = """"shelf":{"id":"s1","name":"Favorites"}"""),
                // On a shelf that was deleted or taken back.
                cheer(what = """"shelf":null"""),
                cheer(from = "null", what = """"event":{"id":7,"percent":62.5,"book":$emmaRow}"""),
                cheer(emoji = "whale", what = """"event":{"id":7,"percent":62.5,"book":$emmaRow}"""),
            ).toString(),
        )
        assertEquals(
            listOf(
                ReceivedCheer(person("ana"), Cheer.Fire, at, log = CheeredLog(7, 62.5, emma)),
                ReceivedCheer(person("ana"), Cheer.Fire, at, copy = CheeredCopy("c1", ReviewPart.Rating, emma)),
                ReceivedCheer(person("ana"), Cheer.Fire, at, copy = CheeredCopy("c2", ReviewPart.Finish, null)),
                ReceivedCheer(person("ana"), Cheer.Fire, at, trophy = CheeredTrophy(5, "critic")),
                ReceivedCheer(person("ana"), Cheer.Fire, at, shelf = CheeredShelf("s1", "Favorites")),
            ),
            backend.cheersReceived(days = 30, limit = 60),
        )
        val asked = one("/rest/v1/cheers")
        assertEquals("eq.$ME", asked.param("to_user"))
        assertEquals("60", asked.param("limit"))
        assertEquals("created_at.desc", asked.param("order")?.substringBefore(".nulls"))
        assertEquals(30.0, daysAgo(asked.param("created_at")), 0.01)
    }

    @Test fun `when you put your cheers away, and putting them away`() = runBlocking {
        val backend = signedIn()
        service.answer("/rest/v1/user_settings", """[{"cheers_cleared_at":"$at"}]""")
        service.answer("rpc/clear_my_cheers", "", 204)
        assertEquals(at, backend.cheersCleared())
        assertEquals("eq.$ME", one("/rest/v1/user_settings").param("user_id"))
        service.answer("/rest/v1/user_settings", "[]")
        assertNull(backend.cheersCleared())
        backend.clearCheers()
        assertEquals(1, service.asked("rpc/clear_my_cheers").size)
    }

    @Test fun `a cheer on a log, twice at most, and taking back only yours`() = runBlocking {
        val backend = signedIn()
        service.answer("POST /rest/v1/cheers", """{"code":"23505","message":"duplicate key value"}""", 409)
        service.answer("DELETE /rest/v1/cheers", "", 204)
        backend.cheer(Cheered.Log(7), Cheer.Clap, give = true)
        assertEquals(json("""{"progress_event_id":7,"emoji":"clap"}"""), sent("POST /rest/v1/cheers"))
        backend.cheer(Cheered.Log(7), Cheer.Clap, give = false)
        val back = one("DELETE /rest/v1/cheers")
        assertEquals(listOf("eq.7", "eq.clap", "eq.$ME"), listOf("progress_event_id", "emoji", "from_user").map(back::param))
    }

    @Test fun `what friends earned, by whom you may see`() = runBlocking {
        val backend = signedIn()
        fun row(id: Int, user: String, more: String) = """{"id":$id,"user_id":"$user","earned_at":"$at",$more}"""
        service.answer("rpc/achievement_feed", listOf(
            row(1, "ana", """"key":"critic","level":2,"level_count":4,"yearly":false,"cheers":[{"emoji":"clap","from_user":"leo"}]"""),
            row(2, "leo", """"key":"goal_getter","level":2026,"level_count":1,"yearly":true,"cheers":null"""),
            row(3, "gone", """"key":"critic","level":1,"level_count":4,"yearly":false,"cheers":[]"""),
        ).toString())
        service.answer("/rest/v1/profiles", "[${who("leo")},${who("ana")}]")
        val feed = backend.trophyFeed(listOf("ana", "leo", "gone"))
        assertEquals(listOf(EarnedTrophy(1, person("ana"), "critic", 2, 4, false, at, listOf(GivenCheer("clap", "leo"))), EarnedTrophy(2, person("leo"), "goal_getter", 2026, 1, true, at)), feed)
        assertEquals(listOf("Critic, Level 2" to StampTone.Silver, "Goal getter 2026" to StampTone.Gold), feed.map { it.title to it.tone })
        assertEquals(json("""{"p_users":["ana","leo","gone"],"p_days":14,"p_limit":20}"""), json(one("rpc/achievement_feed").body))
        assertEquals("in.(ana,leo,gone)", one("/rest/v1/profiles").param("id")?.replace("\"", ""))
    }

    @Test fun `no achievements ask nobody's name`() = runBlocking {
        val backend = signedIn()
        service.answer("rpc/achievement_feed", "[]")
        assertTrue(backend.trophyFeed(listOf("ana")).isEmpty())
        assertTrue(service.asked("/rest/v1/profiles").isEmpty())
    }

    @Test fun `a cheer on an achievement, and taking it back`() = runBlocking {
        val backend = signedIn()
        service.answer("POST /rest/v1/cheers", "", 201)
        service.answer("DELETE /rest/v1/cheers", "", 204)
        backend.cheer(Cheered.Trophy(5), Cheer.Fire, give = true)
        assertEquals(json("""{"user_achievement_id":5,"emoji":"fire"}"""), sent("POST /rest/v1/cheers"))
        backend.cheer(Cheered.Trophy(5), Cheer.Fire, give = false)
        val back = one("DELETE /rest/v1/cheers")
        assertEquals(listOf("eq.5", "eq.fire", "eq.$ME"), listOf("user_achievement_id", "emoji", "from_user").map(back::param))
    }

    @Test fun `a cheer on a review, which may sit on its finish`() = runBlocking {
        val backend = signedIn()
        service.answer("POST /rest/v1/cheers", "", 201)
        service.answer("rpc/uncheer_review", "", 204)
        backend.cheer(Cheered.Review("c1"), Cheer.Party, give = true)
        assertEquals(json("""{"user_book_id":"c1","emoji":"party"}"""), sent("POST /rest/v1/cheers"))
        backend.cheer(Cheered.Review("c1"), Cheer.Party, give = false)
        assertEquals(json("""{"p_user_book":"c1","p_emoji":"party"}"""), json(one("rpc/uncheer_review").body))
        assertTrue(service.asked("DELETE /rest/v1/cheers").isEmpty())
    }

    @Test fun `a cheer you may not give`() = runBlocking {
        val backend = signedIn()
        service.answer("POST /rest/v1/cheers", """{"code":"42501","message":"new row violates row-level security policy"}""", 403)
        assertEquals("42501", failure { backend.cheer(Cheered.Log(7), Cheer.Clap, give = true) }.code)
    }

    @Test fun `a review and every reply under it`() = runBlocking {
        val backend = signedIn()
        service.answer("rpc/review_thread", """{"review":${card(more = full)},"replies":[{"id":"r1","author":${who("leo")},"body":"Badly done.","created_at":"$at"},{"id":"r2","author":null,"body":"?","created_at":"$at"}]}""")
        assertEquals(ReviewThread(read, listOf(Reply("r1", person("leo"), "Badly done.", at))), backend.review("c1"))
        assertEquals(json("""{"p_user_book":"c1"}"""), json(one("rpc/review_thread").body))
        service.answer("rpc/review_thread", "null")
        assertNull(backend.review("c1"))
    }

    @Test fun `an answer that isn't a review is trouble, and not a review that's gone`() = runBlocking {
        val backend = signedIn()
        service.answer("rpc/review_thread", """{"review":{"id":"c1"},"replies":[]}""")
        assertEquals("unreadable", failure { backend.review("c1") }.code)
    }

    @Test fun `answering, and what the database says against it`() = runBlocking {
        val backend = signedIn()
        service.answer("POST /rest/v1/review_replies", "", 201)
        backend.answer("c1", "  Badly done.\n")
        assertEquals(json("""{"user_book_id":"c1","body":"Badly done."}"""), sent("POST /rest/v1/review_replies"))
        service.answer("POST /rest/v1/review_replies", """{"code":"P0001","message":"review_reply_rate_limit"}""", 400)
        assertEquals("You've written a lot of replies today. Try again tomorrow.", failure { backend.answer("c1", "Again") }.forReader)
        service.answer("POST /rest/v1/review_replies", """{"code":"23503","message":"review not found"}""", 409)
        assertEquals("That review isn't there anymore.", failure { backend.answer("c1", "Again") }.forReader)
    }

    @Test fun `taking a reply down, and one that isn't yours to take down`() = runBlocking {
        val backend = signedIn()
        service.answer("DELETE /rest/v1/review_replies", """[{"id":"r1"}]""")
        backend.removeReply("r1")
        assertEquals("eq.r1", one("DELETE /rest/v1/review_replies").param("id"))
        service.answer("DELETE /rest/v1/review_replies", "[]")
        assertEquals(BackendError.GONE, failure { backend.removeReply("r2") }.code)
    }

    @Test fun `reporting a reply`() = runBlocking {
        val backend = signedIn()
        service.answer("/rest/v1/reports", "", 201)
        backend.reportReply("r1", ReportReason.entries.first(), " Mean. ")
        assertEquals(json("""{"subject_type":"review_reply","subject_id":"r1","reason":"${ReportReason.entries.first().key}","details":"Mean."}"""), sent("/rest/v1/reports"))
    }
}
