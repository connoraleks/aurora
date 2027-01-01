package live.bookworms.app.data

import kotlinx.coroutines.flow.first
import kotlinx.coroutines.runBlocking
import kotlinx.coroutines.withTimeout
import kotlinx.serialization.json.Json
import live.bookworms.app.auth.TestKeys
import live.bookworms.rules.SpaceBook
import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Assert.fail
import org.junit.Rule
import org.junit.Test
import org.junit.rules.TemporaryFolder
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner

/** What the app asks and says about a club's wishlists, compared with what the iPhone app sends. */
@RunWith(RobolectricTestRunner::class)
class SupabaseWishlistsTest {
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

    @Test fun `reads who brought a list`() = runBlocking {
        val backend = signedIn()
        service.answer("GET /rest/v1/club_wishlists", """[{"user_id":"ana","collection_id":null},{"user_id":"$ME","collection_id":"s1"}]""")
        assertEquals(listOf(BroughtList("ana"), BroughtList(ME, "s1")), backend.broughtLists("c1"))
        assertEquals("eq.c1", service.asked("GET /rest/v1/club_wishlists").single().param("club_id"))
    }

    @Test fun `reads what they have in common`() = runBlocking {
        val backend = signedIn()
        service.answer("rpc/club_wishlist_overlap", """[{"match_key":"w:OL1W","book_id":"b1","title":"The Tidal Clock","authors":["Ines Duarte"],"cover_url":null,"wanted_by":["ana","$ME"],"wanted_count":2,"in_club":false,"nominated":true},{"later":"version"}]""")
        assertEquals(listOf(Wish("w:OL1W", SpaceBook("b1", "The Tidal Clock", listOf("Ines Duarte")), listOf("ana", ME), inClub = false, nominated = true)), backend.wishesInCommon("c1"))
        assertEquals(json("""{"p_club":"c1","p_limit":50}"""), json(service.asked("rpc/club_wishlist_overlap").single().body))
    }

    @Test fun `asks the website what suits you`() = runBlocking {
        val backend = signedIn()
        service.answer(
            "/api/v1/clubs/c1/wishlists",
            """{"rows":[{"id":"member","title":"Ana wants to read","note":"And 2 already in your library","items":[{"key":"w:OL1W","bookId":"b1","candidate":{"title":"Piranesi","authors":["Susanna Clarke"]},"reason":"","people":[],"rating":null,"pages":272,"moods":[],"genres":[],"social":"Leo wants it too"}]}],"note":null,"privacy":"The club sees what's on it."}""",
        )
        val page = backend.othersWishes("c1")
        assertEquals(listOf("Ana wants to read") to listOf("b1"), page.rows.map { it.title } to page.rows.single().items.map { it.bookId })
        assertEquals(null to "The club sees what's on it.", page.note to page.privacy)
        service.answer("/api/v1/clubs/c1/wishlists", """{"rows":[],"note":"Nothing new to you."}""")
        assertEquals(OthersWishes(note = "Nothing new to you."), backend.othersWishes("c1"))
    }

    @Test fun `brings a list, another one, and none`() = runBlocking {
        val backend = signedIn()
        service.answer("POST /rest/v1/club_wishlists", "", 201)
        service.answer("DELETE /rest/v1/club_wishlists", "", 204)
        backend.bringList("c1", "s1")
        backend.bringList("c1", null)
        backend.stopBringing("c1")
        val (shelf, want) = service.asked("POST /rest/v1/club_wishlists")
        assertEquals(json("""[{"club_id":"c1","user_id":"$ME","collection_id":"s1"}]"""), json(shelf.body))
        assertEquals("said, or the shelf would stay", json("""[{"club_id":"c1","user_id":"$ME","collection_id":null}]"""), json(want.body))
        assertEquals("club_id,user_id", want.param("on_conflict"))
        assertTrue(want.request.headers["Prefer"].orEmpty().contains("resolution=merge-duplicates"))
        val back = service.asked("DELETE /rest/v1/club_wishlists").single()
        assertEquals(listOf("eq.c1", "eq.$ME"), listOf("club_id", "user_id").map(back::param))
        service.answer("POST /rest/v1/club_wishlists", """{"code":"42501","message":"no"}""", 403)
        assertEquals(ClubCareBackend.NOT_YOURS, failure { backend.bringList("c1", "s2") }.code)
    }

    @Test fun `puts a book on the shelf you brought`() = runBlocking {
        val backend = signedIn()
        service.answer("rpc/put_on_club_wishlist", "", 204)
        backend.putOnClubWishlist("c1", "b1")
        assertEquals(json("""{"p_club":"c1","p_book":"b1"}"""), json(service.asked("rpc/put_on_club_wishlist").single().body))
    }
}
