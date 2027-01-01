package live.bookworms.app.data

import io.ktor.client.request.request
import kotlinx.coroutines.flow.first
import kotlinx.coroutines.runBlocking
import kotlinx.coroutines.withTimeout
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.jsonObject
import live.bookworms.app.auth.TestKeys
import live.bookworms.rules.Given
import live.bookworms.rules.LastHere
import live.bookworms.rules.Passage
import live.bookworms.rules.Reads
import live.bookworms.rules.ReportReason
import live.bookworms.rules.SpaceBook
import live.bookworms.rules.Spot
import live.bookworms.rules.SpotKind
import live.bookworms.rules.Tally
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Assert.fail
import org.junit.Rule
import org.junit.Test
import org.junit.rules.TemporaryFolder
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner

/** What the app asks and says in a club's discussion, compared with what the iPhone app sends. */
@RunWith(RobolectricTestRunner::class)
class SupabaseDiscussionTest {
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

    private fun theBook(status: String = "current") = service.answer("GET /rest/v1/club_books", """[{"id":"cb1","club_id":"c1","status":"$status","book_id":"b1","finish_by":null,"book":{"id":"b1","title":"The Salt Road","authors":["Ines Duarte"],"page_count":320,"cover_url":"https://covers.example/1.jpg"}}]""")

    @Test fun `reads the discussion`() = runBlocking {
        val backend = signedIn()
        theBook()
        service.answer("GET /rest/v1/comments", """[
            {"id":"m1","parent_id":null,"passage_id":"p1","author_id":"ana","body":"Look at this.","anchor_percent":12.5,"anchor_label":"The Tide","created_at":"2026-12-30T10:00:00+00:00","edited_at":null,"deleted_at":null,"hidden_at":null,"author":{"display_name":"Ana Reyes","username":"ana","avatar_url":null},"reactions":[{"kind":"love","user_id":"leo"}]},
            {"id":"m2","words":"of a later version"}
        ]""")
        service.answer("rpc/club_passages", """{"passages":[{"id":"p1","kind":"pages","quote":null,"label":"The Tide","from_percent":12.25,"anchor_percent":12.5,"created_at":"2026-12-30T10:00:00+00:00","comment_count":1,"reactions":[{"kind":"fire","count":2,"mine":true}]}],"next":51.5}""")
        service.answer("rpc/discussion_summary", """[{"visible_count":1,"locked_count":4,"viewer_percent":40.5,"next_locked_percent":50.4}]""")
        val talk = backend.discussion("cb1")!!
        assertEquals(SpaceBook("b1", "The Salt Road", listOf("Ines Duarte"), "https://covers.example/1.jpg"), talk.book)
        assertEquals(listOf("cb1", "c1", false, 320, 4, 50.4, 40.5), listOf(talk.clubBookId, talk.clubId, talk.finished, talk.pages, talk.locked, talk.nextLocked, talk.reached))
        assertEquals("one this version can't read is left out", listOf("m1"), talk.comments.map { it.id })
        assertEquals("Ana Reyes", talk.comments[0].author?.name)
        assertEquals(listOf(Given("love", "leo")), talk.comments[0].reactions)
        assertEquals(listOf(Passage("p1", "pages", null, "The Tide", 12.25, 12.5, "2026-12-30T10:00:00+00:00", listOf(Tally("fire", 2, true)))), talk.passages)
        val said = one("GET /rest/v1/comments")
        assertEquals(listOf("eq.cb1", "500", Reads.COMMENT_COLUMNS.replace(" ", "")), listOf("club_book_id", "limit", "select").map(said::param))
        assertEquals("anchor_percent.asc.nullslast,created_at.asc.nullslast", said.param("order"))
        assertEquals(json("""{"p_club_book":"cb1"}"""), json(one("rpc/discussion_summary").body))
        assertEquals("the page on screen is the reader's business", json("""{"p_club_book":"cb1","p_reached":null}"""), json(one("rpc/club_passages").body))
        theBook("finished")
        assertTrue(backend.discussion("cb1")!!.finished)
    }

    @Test fun `knows one that isn't there from one that couldn't be read`() = runBlocking {
        val backend = signedIn()
        service.answer("GET /rest/v1/club_books", "[]")
        service.answer("GET /rest/v1/comments", "[]")
        service.answer("rpc/club_passages", """{"passages":[],"next":null}""")
        service.answer("rpc/discussion_summary", """[{"visible_count":0,"locked_count":0,"viewer_percent":0,"next_locked_percent":null}]""")
        assertNull(backend.discussion("cb1"))
        theBook()
        service.answer("rpc/discussion_summary", """{"code":"XX000","message":"no"}""", 500)
        assertEquals("nothing there and nothing you may see aren't the same", "XX000", failure { backend.discussion("cb1") }.code)
        service.answer("rpc/discussion_summary", "[]")
        assertNull("out of the club it says nothing", backend.discussion("cb1"))
    }

    @Test fun `says what's new since the last time`() = runBlocking {
        val backend = signedIn()
        service.answer("rpc/visit_discussion", """[{"new_since":"2026-12-29T10:00:00+00:00","unlocked_from":12.5}]""")
        assertEquals(LastHere("2026-12-29T10:00:00+00:00", 12.5), backend.visitDiscussion("cb1"))
        service.answer("rpc/visit_discussion", "[]")
        assertEquals(LastHere(), backend.visitDiscussion("cb1"))
        service.answer("rpc/club_discussion_new", """[{"club_book_id":"cb1","new_comments":3},{"club_book_id":"cb2","new_comments":0}]""")
        assertEquals(mapOf("cb1" to 3, "cb2" to 0), backend.newComments("c1"))
        assertEquals(json("""{"p_club":"c1"}"""), json(one("rpc/club_discussion_new").body))
    }

    @Test fun `asks how long the club took`() = runBlocking {
        val backend = signedIn()
        service.answer("rpc/club_finish_times", """[{"user_id":"ana","username":"ana","display_name":"Ana","format":"ebook","place":1,"days":7}]""")
        assertEquals(listOf(7), backend.clubFinishTimes("cb1").map { it.days })
        assertEquals(json("""{"p_club_book":"cb1"}"""), json(one("rpc/club_finish_times").body))
    }

    @Test fun `puts a comment up`() = runBlocking {
        val backend = signedIn()
        service.answer("POST /rest/v1/comments", "", 201)
        backend.comment("cb1", NewComment("  What a start.\n", 0.0))
        backend.comment("cb1", NewComment("Yes!", 12.504, "  ${"x".repeat(250)}", parentId = "m1", passageId = "p1"))
        val (first, reply) = service.asked("POST /rest/v1/comments").map { json(it.body) }
        assertEquals(json("""[{"club_book_id":"cb1","parent_id":null,"passage_id":null,"body":"What a start.","anchor_percent":0.0,"anchor_label":null}]"""), first)
        assertEquals(json("""[{"club_book_id":"cb1","parent_id":"m1","passage_id":"p1","body":"Yes!","anchor_percent":12.5,"anchor_label":"${"x".repeat(200)}"}]"""), reply)
        service.answer("POST /rest/v1/comments", """{"code":"42501","message":"new row violates row-level security policy"}""", 403)
        assertEquals("Couldn't post that. Are you still in this club?", failure { backend.comment("cb1", NewComment("Yes!", 0.0)) }.forReader)
        service.answer("POST /rest/v1/comments", """{"code":"23514","message":"check"}""", 400)
        assertEquals("Couldn't post that. Try again.", failure { backend.comment("cb1", NewComment("Yes!", 0.0)) }.forReader)
    }

    @Test fun `marks what a comment is about`() = runBlocking {
        val backend = signedIn()
        service.answer("rpc/mark_passage", "\"p9\"")
        backend.markPassage("cb1", Spot(SpotKind.Pages, 12.254, 12.506, " The Tide "), " Look. ")
        assertEquals(
            "where it ends is the database's to round",
            json("""{"p_club_book":"cb1","p_kind":"pages","p_quote":null,"p_from":12.254,"p_to":12.506,"p_label":"The Tide","p_reaction":null,"p_comment":"Look."}"""),
            json(one("rpc/mark_passage").body),
        )
        service.answer("rpc/mark_passage", """{"code":"42501","message":"not in this club"}""", 403)
        assertEquals("Couldn't post that. Are you still in this club?", failure { backend.markPassage("cb1", Spot(SpotKind.Chapter, 0.0, 12.0, null), "Look.") }.forReader)
    }

    @Test fun `looks for what you said`() = runBlocking {
        val backend = signedIn()
        service.answer("GET /rest/v1/comments", """[{"id":"m1","body":"Look."},{"id":"m2","body":"Yes!"}]""")
        assertEquals(mapOf("m1" to "Look.", "m2" to "Yes!"), backend.yourComments("cb1"))
        val asked = one("GET /rest/v1/comments")
        assertEquals(listOf("eq.cb1", "eq.${ME}"), listOf("club_book_id", "author_id").map(asked::param))
    }

    @Test fun `changes, takes back, hides and shows`() = runBlocking {
        val backend = signedIn()
        service.answer("PATCH /rest/v1/comments", """[{"id":"m1"}]""")
        backend.editComment("m1", " Better. ")
        backend.deleteComment("m1")
        backend.showComment("m1")
        val sent = service.asked("PATCH /rest/v1/comments")
        assertEquals(listOf("eq.m1"), sent.map { it.param("id") }.distinct())
        assertEquals(json("""{"body":"Better."}"""), json(sent[0].body))
        assertEquals(setOf("deleted_at"), json(sent[1].body).jsonObject.keys)
        assertEquals(json("""{"hidden_at":null}"""), json(sent[2].body))
        service.answer("PATCH /rest/v1/comments", "[]")
        for (change in listOf<suspend () -> Unit>({ backend.editComment("m1", "x") }, { backend.deleteComment("m1") }, { backend.showComment("m1") }))
            assertEquals("no row is a no", ClubCareBackend.NOT_YOURS, failure(change).code)
    }

    @Test fun `gives a reaction and takes it back`() = runBlocking {
        val backend = signedIn()
        service.answer("POST /rest/v1/comment_reactions", "", 201)
        service.answer("DELETE /rest/v1/comment_reactions", "", 204)
        service.answer("rpc/set_passage_reaction", "", 204)
        backend.react("m1", "love", on = true)
        backend.react("m1", "love", on = false)
        backend.reactToPassage("p1", "fire", on = true)
        val given = one("POST /rest/v1/comment_reactions")
        assertEquals(json("""[{"comment_id":"m1","kind":"love"}]"""), json(given.body))
        assertEquals("comment_id,user_id,kind", given.param("on_conflict"))
        assertTrue("one that's there stays", given.request.headers["Prefer"].orEmpty().contains("resolution=ignore-duplicates"))
        val taken = one("DELETE /rest/v1/comment_reactions")
        assertEquals(listOf("eq.m1", "eq.${ME}", "eq.love"), listOf("comment_id", "user_id", "kind").map(taken::param))
        assertEquals(json("""{"p_passage":"p1","p_kind":"fire","p_on":true,"p_reached":null}"""), json(one("rpc/set_passage_reaction").body))
    }

    @Test fun `reports one, and picks the club's cover`() = runBlocking {
        val backend = signedIn()
        service.answer("POST /rest/v1/reports", "", 201)
        service.answer("rpc/set_club_book_cover", "", 204)
        backend.reportComment("m1", ReportReason.Spoilers, " The end. ")
        assertEquals(json("""[{"subject_type":"comment","subject_id":"m1","reason":"spoilers","details":"The end."}]"""), json(one("POST /rest/v1/reports").body))
        backend.setClubCover("cb1", "https://covers.openlibrary.org/b/id/1-L.jpg")
        backend.setClubCover("cb1", null)
        assertEquals(
            listOf("""{"p_club_book":"cb1","p_cover_url":"https://covers.openlibrary.org/b/id/1-L.jpg"}""", """{"p_club_book":"cb1","p_cover_url":null}""").map(::json),
            service.asked("rpc/set_club_book_cover").map { json(it.body) },
        )
    }
}
