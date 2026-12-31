package live.bookworms.app.data

import kotlinx.coroutines.flow.first
import kotlinx.coroutines.runBlocking
import kotlinx.coroutines.withTimeout
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.JsonArray
import live.bookworms.app.auth.TestKeys
import live.bookworms.rules.Bookplate
import live.bookworms.rules.Favorites
import live.bookworms.rules.GroupBy
import live.bookworms.rules.PagePanels
import live.bookworms.rules.Panel
import live.bookworms.rules.PlateFrame
import live.bookworms.rules.PlateInk
import live.bookworms.rules.PlateMotif
import live.bookworms.rules.ProfileBookcase
import live.bookworms.rules.Prompt
import live.bookworms.rules.PromptAnswer
import live.bookworms.rules.Reads
import live.bookworms.rules.SpaceBook
import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Assert.fail
import org.junit.Rule
import org.junit.Test
import org.junit.rules.TemporaryFolder
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner

/** What Customize your page asks and saves. */
@RunWith(RobolectricTestRunner::class)
class SupabaseMyPageTest {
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
        service.answer("rpc/set_top_books", "", 204)
        service.answer("POST /rest/v1/user_settings", "", 201)
        return backend
    }

    private fun json(text: String) = Json.parseToJsonElement(text)

    /** The one row that was sent last. */
    private fun sent(table: String) = json(service.asked("POST /rest/v1/$table").last().body).let { (it as? JsonArray)?.single() ?: it }

    private fun page(row: String, top: String = "[]", genres: String = """[{"favorite_genres":[]}]""") {
        service.answer("GET /rest/v1/profile_pages", row)
        service.answer("GET /rest/v1/top_books", top)
        service.answer("GET /rest/v1/profiles", genres)
    }

    @Test fun `your page as you wrote it, from three questions`() = runBlocking {
        val backend = signedIn()
        page(
            """[{"status_text":"Rereading Emma","status_set_at":"2026-12-01T10:00:00Z","status_pinned":false,"panel_order":["quotes","nonsense"],"panels_hidden":["guestbook"],"favorite_authors":["Jane Austen"],"favorite_series":["Dune"],
               "prompts":[{"key":"${Prompt.entries[1].key}","answer":"Emma"},{"key":"from the future","answer":"?"}],"featured_review_id":"r1","featured_collection_id":"c1"}]""",
            """[{"position":1,"book":{"id":"b1","title":"One","authors":["A"],"cover_url":"https://c/1.jpg"}},{"position":2,"book":null},{"position":3,"book":{"id":"b2","title":"Two","authors":[],"cover_url":null}}]""",
            """[{"favorite_genres":["Fantasy"],"display_name":"Sam Reed","bookplate":{"frame":"seal","ink":"plum","motif":"owl","initials":"SR"}}]""",
        )
        assertEquals(
            MyPage(
                "Rereading Emma", "2026-12-01T10:00:00Z", pinned = false, listOf(SpaceBook("b1", "One", listOf("A"), "https://c/1.jpg"), SpaceBook("b2", "Two")), Favorites(listOf("Jane Austen"), listOf("Dune")), listOf("Fantasy"),
                listOf(PromptAnswer(Prompt.entries[1], "Emma")), "r1", "c1", PagePanels.of(listOf("quotes"), listOf("guestbook")), Bookplate(PlateFrame.Seal, PlateInk.Plum, null, "SR"), "Sam Reed",
            ),
            backend.myPage(),
        )
        val asked = service.asked("GET /rest/v1/profile_pages").single()
        assertEquals("eq.$ME", asked.param("user_id"))
        assertEquals(Reads.MY_PAGE_COLUMNS.replace(" ", ""), asked.param("select")?.replace(" ", ""))
        service.asked("GET /rest/v1/top_books").single().let {
            assertEquals("eq.$ME", it.param("user_id"))
            assertTrue(it.param("order").orEmpty().startsWith("position.asc"))
        }
        assertEquals("eq.$ME", service.asked("GET /rest/v1/profiles").single().param("id"))
    }

    @Test fun `without a row it's the usual page, and a question that fails is no page`() = runBlocking {
        val backend = signedIn()
        page("[]")
        assertEquals(MyPage(), backend.myPage())
        for (part in listOf("profile_pages", "top_books", "profiles")) {
            page("[]")
            service.answer("GET /rest/v1/$part", """{"code":"XX000","message":"no"}""", 500)
            try {
                backend.myPage()
                fail("It should have failed: $part")
            } catch (_: BackendError) {
            }
        }
    }

    @Test fun `only what changed is sent, what belongs together together`() = runBlocking {
        val backend = signedIn()
        val from = MyPage("Rereading Emma", pinned = true, reviewId = "r1", shelfId = "c1")
        suspend fun sends(to: MyPage, row: String) {
            backend.savePage(from, to)
            assertEquals(json("""{"user_id":"$ME",$row}"""), sent("profile_pages"))
        }
        sends(from.copy(status = "", pinned = false), """"status_text":null,"status_pinned":false""")
        sends(from.copy(pinned = false), """"status_text":"Rereading Emma","status_pinned":false""")
        sends(from.copy(panels = from.panels.showing(Panel.Quotes, false)), """"panel_order":[],"panels_hidden":["quotes"]""")
        sends(from.copy(favorites = Favorites(listOf("Jane Austen"))), """"favorite_authors":["Jane Austen"]""")
        sends(from.copy(answers = listOf(PromptAnswer(Prompt.entries[0], "Emma"))), """"prompts":[{"key":"${Prompt.entries[0].key}","answer":"Emma"}]""")
        sends(from.copy(reviewId = null), """"featured_review_id":null""")
        sends(from.copy(shelfId = "c2"), """"featured_collection_id":"c2"""")
        val request = service.asked("POST /rest/v1/profile_pages").last()
        assertEquals("user_id", request.param("on_conflict"))
        assertTrue("merge-duplicates" in request.request.headers["Prefer"].orEmpty())
    }

    @Test fun `a bookplate goes on your profile, and comes off it`() = runBlocking {
        val backend = signedIn()
        service.answer("PATCH /rest/v1/profiles", "", 204)
        backend.saveBookplate(Bookplate(PlateFrame.Seal, PlateInk.Plum, PlateMotif.Cat))
        backend.saveBookplate(null)
        val (made, off) = service.asked("PATCH /rest/v1/profiles")
        assertEquals(json("""{"bookplate":{"frame":"seal","ink":"plum","motif":"cat"}}"""), json(made.body))
        assertEquals("eq.$ME", made.param("id"))
        assertEquals("""{"bookplate":null}""", off.body)
    }

    @Test fun `the Top 8 is sent whole`() = runBlocking {
        val backend = signedIn()
        backend.saveTop(listOf("b2", "b1"))
        assertEquals(json("""{"p_books":["b2","b1"]}"""), json(service.asked("rpc/set_top_books").single().body))
    }

    @Test fun `how others see your bookcase, and what changed of it`() = runBlocking {
        val backend = signedIn()
        service.answer("rpc/profile_bookcase", """[{"arrange":"author","stack_series":true,"show_dates":false,"pinned":["author-jane austen"],"shelf":"oak"}]""")
        val mine = ProfileBookcase(GroupBy.Author, stackSeries = true, showDates = false, listOf("author-jane austen"))
        assertEquals(mine, backend.pageBookcase())
        assertEquals("""{"p_user":"$ME"}""", service.asked("rpc/profile_bookcase").single().body)
        service.answer("rpc/profile_bookcase", "[]")
        assertEquals(ProfileBookcase(), backend.pageBookcase())
        backend.savePageBookcase(mine, mine.copy(pinned = emptyList()))
        assertEquals(json("""{"user_id":"$ME","bookcase_pinned":[]}"""), sent("user_settings"))
        backend.savePageBookcase(mine, mine.copy(arrange = GroupBy.Status, showDates = true, stackSeries = false))
        assertEquals(json("""{"user_id":"$ME","bookcase_arrange":"status","bookcase_stack_series":false,"bookcase_show_dates":true}"""), sent("user_settings"))
    }

    @Test fun `nothing changed asks nothing`() = runBlocking {
        val backend = signedIn()
        backend.savePage(MyPage(), MyPage(genres = listOf("Fantasy"), top = listOf(SpaceBook("b1", "One"))))
        backend.savePageBookcase(ProfileBookcase(), ProfileBookcase())
        assertEquals(0, service.asked("POST /rest/v1/profile_pages").size + service.asked("POST /rest/v1/user_settings").size)
    }
}
