package live.bookworms.app.data

import kotlinx.coroutines.flow.first
import kotlinx.coroutines.runBlocking
import kotlinx.coroutines.withTimeout
import kotlinx.serialization.json.Json
import live.bookworms.app.auth.TestKeys
import live.bookworms.rules.Badges
import live.bookworms.rules.Seen
import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Rule
import org.junit.Test
import org.junit.rules.TemporaryFolder
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner

/** What the app asks about what's new for you, and how it says you've read it, compared with what the iPhone app sends. */
@RunWith(RobolectricTestRunner::class)
class SupabaseNotificationsTest {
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

    private fun json(text: String) = Json.parseToJsonElement(text)
    private fun sent(path: String) = service.asked(path).map { json(it.body) }

    @Test fun `the newest first, without messages, and one that can't be read leaves the others`() = runBlocking {
        val backend = signedIn()
        service.answer(
            "/rest/v1/notifications",
            """[{"id":"a","kind":"poll","club_id":"tide","subject_id":"p","data":{"club_name":"Tidewater"},"created_at":"2026-12-31T10:00:00+00:00","updated_at":"2026-12-31T11:00:00+00:00","read_at":null},
                {"id":"b","kind":"message","club_id":null,"subject_id":"c","data":{},"created_at":"2026-12-31T10:00:00+00:00","updated_at":"2026-12-31T10:00:00+00:00","read_at":null},
                {"id":"c"},
                {"id":"d","kind":"cheer","club_id":null,"subject_id":null,"data":null,"created_at":"2026-12-30T10:00:00+00:00","updated_at":"2026-12-30T10:00:00+00:00","read_at":"2026-12-30T11:00:00+00:00"}]""",
        )
        val rows = backend.notifications(60)
        assertEquals(listOf("a", "d"), rows.map { it.id })
        assertEquals(listOf(true, false), rows.map { it.isUnread })
        assertEquals("tide", rows.first().clubId)
        val asked = service.asked("/rest/v1/notifications").single()
        assertEquals("60", asked.param("limit"))
        assertTrue(asked.param("order").orEmpty().startsWith("updated_at.desc"))
        assertEquals("id,kind,club_id,subject_id,data,created_at,updated_at,read_at", asked.param("select")?.replace(" ", ""))
    }

    @Test fun `how much is new`() = runBlocking {
        val backend = signedIn()
        service.answer("rpc/notification_badges", """{"unread":3,"messages":2,"friends":1,"clubs":{"tide":2}}""")
        assertEquals(Badges(3, 1, mapOf("tide" to 2), 2), backend.badges())
    }

    @Test fun `that you read some, all, or what a page shows`() = runBlocking {
        val backend = signedIn()
        service.answer("rpc/mark_notifications_read", "4")
        service.answer("rpc/mark_notifications_read_for", "3")
        assertEquals(4, backend.markRead(listOf("a", "b")))
        backend.markRead(null)
        assertEquals(3, backend.markSeen(Seen.Club("tide")))
        backend.markSeen(Seen.Discussion("cb"))
        backend.markSeen(Seen.Friends)
        val all = sent("rpc/mark_notifications_read")
        assertEquals(listOf("""{"p_ids":["a","b"]}""", """{"p_ids":null}""", """{"p_club":"tide"}""", """{"p_club_book":"cb"}""", """{"p_friends":true}""").map(::json), all)
    }

    @Test fun `this phone on the list for alerts, and off it`() = runBlocking {
        val backend = signedIn()
        service.answer("rpc/register_push_device", "")
        service.answer("rpc/unregister_push_device", "")
        backend.registerPhone("pretend_phone-0123", "0.1 (1)")
        backend.unregisterPhone("pretend_phone-0123")
        assertEquals(listOf(json("""{"p_token":"pretend_phone-0123","p_app_version":"0.1 (1)","p_platform":"android"}""")), sent("rpc/register_push_device"))
        assertEquals(listOf(json("""{"p_token":"pretend_phone-0123"}""")), sent("rpc/unregister_push_device"))
    }
}
