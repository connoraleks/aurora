package live.bookworms.app.data

import java.time.Instant
import kotlinx.coroutines.flow.first
import kotlinx.coroutines.runBlocking
import kotlinx.coroutines.withTimeout
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.JsonArray
import live.bookworms.app.auth.TestKeys
import live.bookworms.rules.FriendBook
import live.bookworms.rules.Person
import live.bookworms.rules.SuggestionReason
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

/** What the app asks and saves about other readers, compared with what the iPhone app sends. */
@RunWith(RobolectricTestRunner::class)
class SupabasePeopleTest {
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

    private fun who(id: String) = """{"id":"$id","username":"${id}_reads","display_name":"${id.replaceFirstChar(Char::uppercase)}","avatar_url":null}"""
    private fun person(id: String) = Person(id, "${id}_reads", id.replaceFirstChar(Char::uppercase))

    @Test fun `friends, who asked you and whom you asked, without anyone a block hides`() = runBlocking {
        val backend = signedIn()
        fun row(id: String, from: String, to: String, status: String, hidden: Boolean = false) =
            """{"id":"$id","requester_id":"$from","addressee_id":"$to","status":"$status","created_at":"2026-12-01T10:00:00+00:00","requester":${if (from != ME && hidden) "null" else who(from)},"addressee":${if (to != ME && hidden) "null" else who(to)}}"""
        service.answer(
            "/rest/v1/friendships",
            listOf(row("f1", ME, "ana", "accepted"), row("f2", "leo", ME, "accepted"), row("f3", "ines", ME, "pending"), row("f4", ME, "tom", "pending"), row("f5", "zed", ME, "pending", hidden = true)).toString(),
        )
        assertEquals(
            Friendships(listOf(Friendship("f1", person("ana")), Friendship("f2", person("leo"))), listOf(Friendship("f3", person("ines"))), listOf(Friendship("f4", person("tom")))),
            backend.friendships(),
        )
        assertEquals("created_at.desc", one("/rest/v1/friendships").param("order")?.substringBefore(".nulls"))
    }

    @Test fun `whom you blocked, which only you are told`() = runBlocking {
        val backend = signedIn()
        service.answer("rpc/my_blocks", """[{"id":"zed","username":"zed_reads","display_name":"Zed","avatar_url":null,"blocked_at":"2026-12-01T10:00:00+00:00"}]""")
        assertEquals(listOf(person("zed")), backend.blockedPeople())
    }

    @Test fun `suggestions, without a reason from a later version`() = runBlocking {
        val backend = signedIn()
        fun row(id: String, reason: String, club: String?, mutual: Int) = """{"id":"$id","username":"${id}_reads","display_name":"${id.replaceFirstChar(Char::uppercase)}","avatar_url":null,"reason":"$reason","club_name":${club?.let { "\"$it\"" }},"mutual_friends":$mutual}"""
        service.answer("rpc/friend_suggestions", listOf(row("ana", "club", "Tidewater", 0), row("leo", "same_street", null, 0), row("tom", "mutual", null, 2)).toString())
        assertEquals(listOf(SuggestedFriend(person("ana"), SuggestionReason.Club, "Tidewater"), SuggestedFriend(person("tom"), SuggestionReason.Mutual, mutual = 2)), backend.suggestedFriends())
        assertEquals(json("""{"p_limit":8}"""), json(one("rpc/friend_suggestions").body))
    }

    @Test fun `finds people by name or username, with nothing in the words that means something to the database`() = runBlocking {
        val backend = signedIn()
        service.answer("/rest/v1/profiles", "[${who("ana")}]")
        assertEquals(listOf(person("ana")), backend.findPeople(""" @Ana, "Reyes")%* """))
        val asked = one("/rest/v1/profiles")
        assertEquals("(username.ilike.ana_reyes%,display_name.ilike.%ana reyes%)", asked.param("or"))
        assertEquals("neq.$ME", asked.param("id"))
        assertEquals("not.is.null", asked.param("onboarded_at"))
        assertEquals("10", asked.param("limit"))
    }

    @Test fun `asks nothing for one letter`() = runBlocking {
        val backend = signedIn()
        assertEquals(emptyList<Person>(), backend.findPeople(" @a! "))
        assertTrue(service.asked("/rest/v1/profiles").isEmpty())
    }

    @Test fun `who reads now, without anyone or any book you may not see`() = runBlocking {
        val backend = signedIn()
        fun row(user: String?, book: String?, via: String?) =
            """{"started_at":"2026-12-31T11:40:00+00:00","updated_at":"2026-12-31T11:58:00+00:00","via":${via?.let { "\"$it\"" }},"user":${user?.let(::who)},"book":${book?.let { """{"id":"b1","title":"$it","authors":["Jane Austen","Another"],"cover_url":"https://covers.example/e.jpg"}""" }}}"""
        service.answer("/rest/v1/reading_presence", listOf(row("ana", "Emma", null), row("leo", "Emma", "log"), row(null, "Emma", null), row("tom", null, null)).toString())
        val emma = FriendBook("b1", "Emma", "Jane Austen", "https://covers.example/e.jpg")
        assertEquals(
            listOf("ana" to false, "leo" to true).map { (id, log) -> ReadingNow(id, emma, "2026-12-31T11:40:00+00:00", "2026-12-31T11:58:00+00:00", log) },
            backend.readingNow(listOf("ana", "leo", "tom")),
        )
        val asked = one("/rest/v1/reading_presence")
        assertEquals("in.(ana,leo,tom)", asked.param("user_id")?.replace("\"", ""))
        val since = Instant.parse(asked.param("updated_at")!!.removePrefix("gte."))
        assertTrue("$since", java.time.Duration.between(since, Instant.now()).toMinutes() in 14..15)
    }

    @Test fun `the places friends logged`() = runBlocking {
        val backend = signedIn()
        service.answer(
            "/rest/v1/progress_events",
            """[{"id":7,"percent":62.5,"format":"ebook","created_at":"2026-12-31T10:00:00+00:00","user":${who("ana")},"book":{"id":"b1","title":"Emma","authors":[],"cover_url":null},"cheers":[]},
                {"id":6,"percent":20,"format":"ebook","created_at":"2026-12-31T09:00:00+00:00","user":${who("ana")},"book":null,"cheers":[]}]""",
        )
        assertEquals(listOf(FriendLog("ana", FriendBook("b1", "Emma"), 62.5, "2026-12-31T10:00:00+00:00")), backend.friendLogs(listOf("ana")))
        val asked = one("/rest/v1/progress_events")
        assertEquals("300", asked.param("limit"))
        assertEquals("created_at.desc", asked.param("order")?.substringBefore(".nulls"))
    }

    @Test fun `when friends were last around`() = runBlocking {
        val backend = signedIn()
        service.answer("/rest/v1/user_last_active", """[{"user_id":"ana","active_at":"2026-12-31T10:00:00+00:00"}]""")
        assertEquals(mapOf("ana" to "2026-12-31T10:00:00+00:00"), backend.lastActive(listOf("ana", "leo")))
    }

    @Test fun `asks nothing about friends when there are none`() = runBlocking {
        val backend = signedIn()
        assertTrue(backend.readingNow(emptyList()).isEmpty() && backend.friendLogs(emptyList()).isEmpty() && backend.lastActive(emptyList()).isEmpty())
        assertTrue(service.asked("/rest/v1/").isEmpty())
    }

    @Test fun `somebody's page, with what they let you do and the clubs you share`() = runBlocking {
        val backend = signedIn()
        service.answer("/rest/v1/profiles", """[{"id":"ana","username":"ana_reads","display_name":"Ana","avatar_url":null,"bio":"Mostly sea stories.","favorite_genres":["fantasy"]}]""")
        service.answer("rpc/profile_access", """[{"can_see_shelf":false,"accepts_friend_requests":true}]""")
        service.answer(
            "/rest/v1/club_memberships",
            """[{"user_id":"$ME","club":{"id":"c1","name":"Tidewater"}},{"user_id":"ana","club":{"id":"c1","name":"Tidewater"}},{"user_id":"ana","club":{"id":"c2","name":"Night Owls"}},{"user_id":"$ME","club":{"id":"c3","name":"Mine"}}]""",
        )
        assertEquals(Someone(person("ana"), "Mostly sea stories.", seesShelf = false, takesRequests = true, clubs = listOf("Tidewater")), backend.someone("Ana_Reads"))
        assertEquals("eq.ana_reads", one("/rest/v1/profiles").param("username"))
        assertEquals(json("""{"p_user":"ana"}"""), json(one("rpc/profile_access").body))
    }

    @Test fun `nobody by that name`() = runBlocking {
        val backend = signedIn()
        service.answer("/rest/v1/profiles", "[]")
        assertNull(backend.someone("nobody"))
        assertTrue(service.asked("rpc/").isEmpty())
    }

    @Test fun `adding somebody asks them, and accepts when they asked already`() = runBlocking {
        val backend = signedIn()
        service.answer("PATCH /rest/v1/friendships", "[]")
        service.answer("POST /rest/v1/friendships", "")
        assertTrue(backend.addFriend("ana"))
        val looked = one("PATCH /rest/v1/friendships")
        assertEquals(listOf("eq.ana", "eq.$ME", "eq.pending"), listOf("requester_id", "addressee_id", "status").map(looked::param))
        assertEquals(json("""{"status":"accepted"}"""), sent("PATCH /rest/v1/friendships"))
        assertEquals(json("""{"addressee_id":"ana"}"""), sent("POST /rest/v1/friendships"))

        service.answer("PATCH /rest/v1/friendships", """[{"id":"f1"}]""")
        assertFalse(backend.addFriend("leo"))
        assertEquals(1, service.asked("POST /rest/v1/friendships").size)
    }

    @Test fun `when you both ask at once you're friends, and asking twice is asking once`() = runBlocking {
        val backend = signedIn()
        service.answer("PATCH /rest/v1/friendships", "[]")
        service.answer("POST /rest/v1/friendships", """{"code":"23505","message":"duplicate key"}""", 409)
        assertFalse(backend.addFriend("ana"))
        // Theirs may have come in between.
        assertEquals(2, service.asked("PATCH /rest/v1/friendships").size)
    }

    @Test fun `somebody who takes no requests says so`() = runBlocking {
        val backend = signedIn()
        service.answer("PATCH /rest/v1/friendships", "[]")
        service.answer("POST /rest/v1/friendships", """{"code":"42501","message":"new row violates row-level security policy"}""", 403)
        assertEquals("42501", failure { backend.addFriend("ana") }.code)
    }

    @Test fun `a request that was taken back can't be accepted`() = runBlocking {
        val backend = signedIn()
        service.answer("PATCH /rest/v1/friendships", """[{"id":"f1"}]""")
        backend.acceptFriend("f1")
        assertEquals("eq.f1", one("PATCH /rest/v1/friendships").param("id"))
        service.answer("PATCH /rest/v1/friendships", "[]")
        assertEquals(BackendError.GONE, failure { backend.acceptFriend("f1") }.code)
    }

    @Test fun `ending a friendship, blocking and unblocking, also a second time`() = runBlocking {
        val backend = signedIn()
        service.answer("DELETE /rest/v1/friendships", "")
        backend.endFriendship("f1")
        assertEquals("eq.f1", one("DELETE /rest/v1/friendships").param("id"))
        service.answer("POST /rest/v1/blocks", "")
        backend.block("ana")
        assertEquals(json("""{"blocked_id":"ana"}"""), sent("POST /rest/v1/blocks"))
        service.answer("POST /rest/v1/blocks", """{"code":"23505","message":"duplicate key"}""", 409)
        backend.block("ana")
        service.answer("DELETE /rest/v1/blocks", "")
        backend.unblock("ana")
        assertEquals("eq.ana", one("DELETE /rest/v1/blocks").param("blocked_id"))
    }

    @Test fun `says that you're here by asking for what's new, as the iPhone app does`() = runBlocking {
        val backend = signedIn()
        service.answer("rpc/notification_badges", """{"unread":0,"messages":0,"friends":0,"clubs":0}""")
        backend.active()
        assertEquals(1, service.asked("rpc/notification_badges").size)
    }
}
