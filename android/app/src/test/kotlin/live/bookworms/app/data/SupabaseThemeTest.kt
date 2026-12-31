package live.bookworms.app.data

import kotlinx.coroutines.flow.first
import kotlinx.coroutines.runBlocking
import kotlinx.coroutines.withTimeout
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.JsonArray
import live.bookworms.app.auth.TestKeys
import live.bookworms.rules.PageTheme
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Assert.fail
import org.junit.Rule
import org.junit.Test
import org.junit.rules.TemporaryFolder
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner

/** What Theme and colors asks and saves. Unlike the iPhone's, it sends only what you changed, so another phone's choices stay. */
@RunWith(RobolectricTestRunner::class)
class SupabaseThemeTest {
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
        service.answer("POST /rest/v1/profile_pages", "", 201)
        service.answer("POST /rest/v1/user_settings", "", 201)
        return backend
    }

    private fun json(text: String) = Json.parseToJsonElement(text)

    /** The one row that was sent last. */
    private fun sent(table: String) = json(service.asked("POST /rest/v1/$table").last().body).let { (it as? JsonArray)?.single() ?: it }

    private val emma = GlowBook("b2", "Emma", "https://c/2.jpg")

    @Test fun `nobody's theme is the app's own, across the app`() = runBlocking {
        val backend = signedIn()
        service.answer("GET /rest/v1/profile_pages", "[]")
        service.answer("GET /rest/v1/user_settings", "[]")
        service.answer("rpc/profile_space", """{"status":null,"theme_book":null,"top_books":[]}""")
        assertEquals(MyTheme(Worn(PageTheme(), appWide = true, look = Look())), backend.myTheme(ME))
    }

    @Test fun `your theme, with its book, and what your page says`() = runBlocking {
        val backend = signedIn()
        service.answer("GET /rest/v1/profile_pages", """[{"backdrop":"custom","accent":"sky","heading_font":"mono","accent_color":null,"backdrop_color":"#2f6f73","app_wide":false,"card_style":"plain","card_color":null}]""")
        service.answer("GET /rest/v1/user_settings", """[{"theme":"paper","backdrop_style":"calm","backdrop_intensity":60}]""")
        service.answer("rpc/profile_space", """{"status":{"text":"Halfway through Emma","set_at":"2026-12-30T10:00:00Z","pinned":false},"theme_book":{"id":"b2","title":"Emma","cover_url":"https://c/2.jpg","note":"Every winter"},"top_books":[{"id":"b1","title":"One","cover_url":null}]}""")
        val theme = PageTheme("custom", "sky", "mono", backdropColor = "#2f6f73", cards = "plain")
        assertEquals(
            MyTheme(Worn(theme, appWide = false, emma, "Every winter", Look("paper", "calm", 60)), "Halfway through Emma", listOf(GlowBook("b1", "One", null))),
            backend.myTheme(ME),
        )
        assertEquals("""{"p_user":"$ME"}""", service.asked("rpc/profile_space").single().body)
    }

    @Test fun `without Night or Paper it's still your theme, and without your page it's nothing`() = runBlocking {
        val backend = signedIn()
        service.answer("GET /rest/v1/profile_pages", "[]")
        service.answer("GET /rest/v1/user_settings", """{"code":"XX000","message":"no"}""", 500)
        service.answer("rpc/profile_space", """{"status":null,"theme_book":null,"top_books":[]}""")
        assertNull(backend.myTheme(ME).worn.look)
        service.answer("GET /rest/v1/profile_pages", """{"code":"XX000","message":"no"}""", 500)
        try {
            backend.myTheme(ME)
            fail("It should have failed")
        } catch (_: BackendError) {
        }
    }

    @Test fun `only what changed is sent, a choice with its color`() = runBlocking {
        val backend = signedIn()
        val from = Worn(PageTheme("rain", "sky", "sans"))
        val own = from.copy(theme = from.theme.copy(accent = "custom", accentColor = "#5b8def"))
        backend.saveTheme(from, own)
        assertEquals(json("""{"user_id":"$ME","accent":"custom","accent_color":"#5b8def"}"""), sent("profile_pages"))
        val request = service.asked("POST /rest/v1/profile_pages").last()
        assertEquals("user_id", request.param("on_conflict"))
        assertTrue("merge-duplicates" in request.request.headers["Prefer"].orEmpty())
        backend.saveTheme(own, from)
        assertEquals(json("""{"user_id":"$ME","accent":"sky","accent_color":null}"""), sent("profile_pages"))
        backend.saveTheme(from, from.copy(appWide = false, theme = PageTheme("custom", "sky", "mono", backdropColor = "#101010", cards = "custom", cardColor = "#202020")))
        assertEquals(
            json("""{"user_id":"$ME","backdrop":"custom","backdrop_color":"#101010","heading_font":"mono","app_wide":false,"card_style":"custom","card_color":"#202020"}"""),
            sent("profile_pages"),
        )
    }

    @Test fun `a book and what you say about it go together`() = runBlocking {
        val backend = signedIn()
        val from = Worn()
        backend.saveTheme(from, from.copy(book = emma, note = "  I reread it\n every winter "))
        assertEquals(json("""{"user_id":"$ME","theme_book_id":"b2","theme_note":"I reread it every winter"}"""), sent("profile_pages"))
        backend.saveTheme(from, from.copy(book = emma, note = "x".repeat(200)))
        assertEquals(json("""{"user_id":"$ME","theme_book_id":"b2","theme_note":"${"x".repeat(140)}"}"""), sent("profile_pages"))
        backend.saveTheme(from.copy(book = emma, note = "Mine"), from.copy(note = "Mine"))
        assertEquals(json("""{"user_id":"$ME","theme_book_id":null,"theme_note":null}"""), sent("profile_pages"))
        backend.saveTheme(from.copy(book = emma, note = "Mine"), from.copy(book = emma))
        assertEquals(json("""{"user_id":"$ME","theme_book_id":"b2","theme_note":null}"""), sent("profile_pages"))
    }

    @Test fun `Night or Paper and the glow are your settings, each by itself`() = runBlocking {
        val backend = signedIn()
        backend.saveLook(Look(), Look("paper"))
        assertEquals(json("""{"user_id":"$ME","theme":"paper"}"""), sent("user_settings"))
        assertEquals("user_id", service.asked("POST /rest/v1/user_settings").last().param("on_conflict"))
        backend.saveLook(Look(), Look("night", "calm", 60))
        assertEquals(json("""{"user_id":"$ME","backdrop_style":"calm","backdrop_intensity":60}"""), sent("user_settings"))
    }

    @Test fun `nothing changed asks nothing`() = runBlocking {
        val backend = signedIn()
        val same = Worn(book = emma, note = "Mine ")
        backend.saveTheme(same, same.copy(note = "Mine", look = Look("paper")))
        // A line about no book is nobody's.
        backend.saveTheme(Worn(), Worn(note = "Mine"))
        backend.saveLook(Look(), Look())
        assertEquals(0, service.asked("POST /rest/v1/profile_pages").size + service.asked("POST /rest/v1/user_settings").size)
    }
}
