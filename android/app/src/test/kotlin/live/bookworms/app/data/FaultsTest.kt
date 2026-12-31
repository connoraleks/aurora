package live.bookworms.app.data

import java.time.Instant
import kotlinx.coroutines.flow.first
import kotlinx.coroutines.runBlocking
import kotlinx.coroutines.withTimeout
import live.bookworms.app.auth.TestKeys
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNotNull
import org.junit.Rule
import org.junit.Test
import org.junit.rules.TemporaryFolder
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner

/** What's reported when a question goes wrong: its kind and code, and only when something is broken. */
@RunWith(RobolectricTestRunner::class)
class FaultsTest {
    @get:Rule val folder = TemporaryFolder()
    private val service = PretendService()
    private val faults = mutableListOf<Pair<String, String>>()

    private fun backend() = SupabaseBackend(
        url = "https://made-up.supabase.co", key = "sb_publishable_made_up", folder = folder.root, keys = TestKeys(),
        engine = service.engine, open = {}, languages = { "en-US" }, followsTheApp = false, fault = { type, code -> faults += type to code },
    )

    private suspend fun signedIn(session: String = PretendService.session()): SupabaseBackend {
        service.answer("token?grant_type=password", session)
        return backend().also {
            it.signIn("sam@example.com", "password1")
            withTimeout(5_000) { it.session.first { now -> now is Session.SignedIn } }
        }
    }

    private suspend fun fails(work: suspend () -> Unit) = assertNotNull(runCatching { work() }.exceptionOrNull())

    @Test fun `what the database says no to, by its code`() = runBlocking {
        val backend = signedIn()
        service.answer("/rest/v1/user_books", """{"code":"42703","message":"column Beloved does not exist","details":null,"hint":null}""", 400)
        fails { backend.library() }
        assertEquals(listOf("PostgrestError" to "42703"), faults)
    }

    @Test fun `an answer this version can't read`() = runBlocking {
        val backend = signedIn()
        service.answer("/rest/v1/profiles", """{"half":""")
        fails { backend.profile() }
        assertEquals(listOf("unreadable"), faults.map { it.second })
        service.answer("/rest/v1/user_books", """[{"id":7}]""")
        fails { backend.library() }
        assertEquals("rows" to "unreadable", faults.last())
    }

    @Test fun `a picture that couldn't be kept`() = runBlocking {
        val backend = signedIn()
        service.answer("POST /storage/v1/object/avatars", """{"statusCode":"413","error":"Payload too large","message":"Beloved.png is too large"}""", 413)
        fails { backend.setAvatar(OwnPicture("new.png", ByteArray(3))) }
        assertEquals(listOf("413"), faults.map { it.second })
    }

    @Test fun `nothing is broken without a connection, with a wrong password, a name that's taken or the website's own no`() = runBlocking {
        val backend = signedIn()
        service.answer("PATCH /rest/v1/profiles", """{"code":"23505","message":"duplicate key"}""", 409)
        fails { backend.saveProfile(ProfileChanges(username = "ana")) }
        service.answer("/api/v1/me/export", """{"error":"Too many files today. Try again tomorrow."}""", 429)
        fails { backend.myData() }
        service.answer("token?grant_type=password", """{"code":400,"error_code":"invalid_credentials","msg":"Invalid login credentials"}""", 400)
        fails { backend.signIn("sam@example.com", "nope") }
        service.offline = true
        fails { backend.library() }
        assertEquals(emptyList<Any>(), faults)
    }

    @Test fun `since when somebody has been here`() = runBlocking {
        val joined = PretendService.session().replace("\"aud\"", "\"created_at\":\"2026-12-01T10:00:00.5Z\",\"aud\"")
        assertEquals(Instant.parse("2026-12-01T10:00:00.5Z"), (signedIn(joined).session.value as Session.SignedIn).since)
    }
}
