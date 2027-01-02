package live.bookworms.app.data

import kotlinx.coroutines.flow.first
import kotlinx.coroutines.runBlocking
import kotlinx.coroutines.withTimeout
import kotlinx.serialization.json.Json
import live.bookworms.app.auth.TestKeys
import live.bookworms.rules.ChatBook
import live.bookworms.rules.ChatFrom
import live.bookworms.rules.ReportReason
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Assert.fail
import org.junit.Rule
import org.junit.Test
import org.junit.rules.TemporaryFolder
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner

/** What the app asks and tells about messages, compared with what the iPhone app sends. */
@RunWith(RobolectricTestRunner::class)
class SupabaseChatTest {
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

    /** What was asked of a function of the database, once. */
    private fun asked(name: String) = json(service.asked("rpc/$name").single().body)

    private val withAna = """{"id":"c-1","kind":"friends","at":"2026-12-31T10:00:00+00:00","muted":false,"unread":1,"writing":"yes","last":null,"club":null,"friend":{"id":"ana","username":"ana_reads","display_name":"Ana Reyes","avatar_url":null}}"""

    @Test fun `your chats, and one that can't be read leaves the others`() = runBlocking {
        val backend = signedIn()
        service.answer("rpc/my_conversations", """[$withAna,{"id":"c-2","kind":"seance"}]""")
        assertEquals(listOf("Ana Reyes"), backend.conversations(30).map { it.name })
        assertEquals(json("""{"p_before":null,"p_limit":30,"p_search":null}"""), asked("my_conversations"))
        service.asked.clear()
        backend.conversations(60, before = "2026-12-31T10:00:00+00:00", words = "  ana ")
        assertEquals(json("""{"p_before":"2026-12-31T10:00:00+00:00","p_limit":60,"p_search":"ana"}"""), asked("my_conversations"))
    }

    @Test fun `chats of which none can be read aren't none`() = runBlocking {
        val backend = signedIn()
        service.answer("rpc/my_conversations", """[{"id":"c-2","kind":"seance"}]""")
        try {
            backend.conversations(30)
            fail("it read none as an empty list")
        } catch (e: BackendError) {
            assertEquals("unreadable", e.code)
        }
    }

    @Test fun `one that's open to you, one that isn't, and a club's`() = runBlocking {
        val backend = signedIn()
        service.answer("rpc/conversation", withAna)
        assertEquals(1, backend.conversation("c-1")?.unread)
        assertEquals(json("""{"p_conversation":"c-1"}"""), asked("conversation"))
        service.answer("rpc/conversation", "null")
        assertNull(backend.conversation("c-1"))
        service.answer("rpc/club_chat", "null")
        assertNull(backend.clubChat("tide"))
        assertEquals(json("""{"p_club":"tide"}"""), asked("club_chat"))
    }

    @Test fun `its messages by pages`() = runBlocking {
        val backend = signedIn()
        service.answer("rpc/chat_messages", """{"messages":[{"id":"m-2","kind":"text","state":"open","created_at":"2026-12-31T10:00:00+00:00","body":"Hello"}],"next":{"before":"2026-12-31T10:00:00+00:00","before_id":"m-2"}}""")
        val page = backend.messages("c-1")
        assertEquals("Hello" to ChatFrom("2026-12-31T10:00:00+00:00", "m-2"), page.messages.single().body to page.next)
        assertEquals(json("""{"p_conversation":"c-1","p_before":null,"p_before_id":null,"p_limit":50}"""), asked("chat_messages"))
        service.asked.clear()
        backend.messages("c-1", page.next)
        assertEquals(json("""{"p_conversation":"c-1","p_before":"2026-12-31T10:00:00+00:00","p_before_id":"m-2","p_limit":50}"""), asked("chat_messages"))
    }

    @Test fun `the chat with a friend`() = runBlocking {
        val backend = signedIn()
        service.answer("rpc/open_conversation", "\"c-9\"")
        assertEquals("c-9", backend.chatWith("ana"))
        assertEquals(json("""{"p_friend":"ana"}"""), asked("open_conversation"))
        service.answer("rpc/open_conversation", """{"code":"42501","message":"you can only message friends"}""", 403)
        try {
            backend.chatWith("ana")
            fail("it started one")
        } catch (e: BackendError) {
            assertEquals("42501", e.code)
        }
    }

    @Test fun `a message goes out as it's written, under its own id`() = runBlocking {
        val backend = signedIn()
        service.answer("rpc/send_message", "\"m-1\"")
        backend.sendMessage("c-1", "mine", "Hello", null, null)
        assertEquals(json("""{"p_conversation":"c-1","p_body":"Hello","p_client_id":"mine","p_reply_to":null,"p_book":null}"""), asked("send_message"))
        service.asked.clear()
        backend.sendMessage("c-1", "mine", "Hello", "m-0", "salt")
        assertEquals(json("""{"p_conversation":"c-1","p_body":"Hello","p_client_id":"mine","p_reply_to":"m-0","p_book":"salt"}"""), asked("send_message"))
    }

    @Test fun `what you can do with one`() = runBlocking {
        val backend = signedIn()
        for (name in listOf("edit_message", "delete_message", "cover_message", "uncover_message", "reveal_message", "react_to_message", "hide_message", "read_conversation", "mute_conversation")) service.answer("rpc/$name", "", 204)
        backend.editMessage("m-1", "Hi")
        backend.deleteMessage("m-1")
        backend.coverMessage("m-1", "salt")
        backend.uncoverMessage("m-1")
        backend.revealMessage("m-1")
        backend.reactToMessage("m-1", "love", false)
        backend.hideMessage("m-1", true)
        backend.readConversation("c-1")
        backend.muteConversation("c-1", true)
        assertEquals(json("""{"p_message":"m-1","p_body":"Hi"}"""), asked("edit_message"))
        for (name in listOf("delete_message", "uncover_message", "reveal_message")) assertEquals(name, json("""{"p_message":"m-1"}"""), json(service.asked("rpc/$name").first().body))
        assertEquals(json("""{"p_message":"m-1","p_book":"salt"}"""), json(service.asked("rpc/cover_message").single().body))
        assertEquals(json("""{"p_message":"m-1","p_kind":"love","p_on":false}"""), asked("react_to_message"))
        assertEquals(json("""{"p_message":"m-1","p_hidden":true}"""), asked("hide_message"))
        assertEquals(json("""{"p_conversation":"c-1"}"""), asked("read_conversation"))
        assertEquals(json("""{"p_conversation":"c-1","p_muted":true}"""), asked("mute_conversation"))
    }

    @Test fun `a report, and the books shared in it`() = runBlocking {
        val backend = signedIn()
        service.answer("rest/v1/reports", "", 201)
        backend.reportMessage("m-1", ReportReason.entries.first(), "Look")
        val report = json(service.asked("rest/v1/reports").single().body).toString()
        assertEquals(report, true, "\"message\"" in report && "\"m-1\"" in report && "\"Look\"" in report)
        service.answer("rest/v1/books", """[{"id":"salt","title":"The Salt Road","authors":["Ines Duarte"],"cover_url":null}]""")
        assertEquals(listOf(ChatBook("salt", "The Salt Road", listOf("Ines Duarte"))), backend.chatBooks(listOf("salt", "gone")))
        val books = service.asked("rest/v1/books").single()
        assertEquals("in.(salt,gone)", books.param("id")?.replace("\"", ""))
        assertEquals("id,title,authors,cover_url:shown_cover", books.param("select")?.replace(" ", ""))
        service.asked.clear()
        assertEquals(emptyList<ChatBook>(), backend.chatBooks(emptyList()))
        assertEquals("nothing to ask for", 0, service.asked.size)
    }

    @Test fun `nobody's chats are listened to before somebody is signed in`() = runBlocking {
        val door = SupabaseDoor("https://made-up.supabase.co", "sb_publishable_made_up", folder.newFolder(), TestKeys(), service.engine, followsTheApp = false) { _, _ -> }
        assertNull(door.line())
    }
}
