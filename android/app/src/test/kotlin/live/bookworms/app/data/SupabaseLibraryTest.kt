package live.bookworms.app.data

import kotlinx.coroutines.flow.first
import kotlinx.coroutines.runBlocking
import kotlinx.coroutines.withTimeout
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.jsonArray
import kotlinx.serialization.json.jsonObject
import kotlinx.serialization.json.jsonPrimitive
import live.bookworms.app.auth.TestKeys
import live.bookworms.rules.Keepsake
import live.bookworms.rules.KeepsakeSpot
import live.bookworms.rules.MissingBook
import live.bookworms.rules.Series
import live.bookworms.rules.ShelfBack
import live.bookworms.rules.ShelfEdge
import live.bookworms.rules.ShelfLook
import live.bookworms.rules.ShelfStyle
import live.bookworms.rules.SpinePalette
import org.junit.Assert.assertArrayEquals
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
import java.time.ZoneId

/** What the app asks and saves about your whole library, compared with what the iPhone app sends. */
@RunWith(RobolectricTestRunner::class)
class SupabaseLibraryTest {
    @get:Rule val folder = TemporaryFolder()

    private val service = PretendService()
    private val lenient = Json { ignoreUnknownKeys = true }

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

    private fun ids(range: IntRange) = range.map { "c$it" }

    // Tags

    @Test fun `your tags, by copy`() = runBlocking {
        val backend = signedIn()
        service.answer("rpc/my_book_tags", """{"c1":["Beach","comfort read"],"c2":["beach"]}""")
        assertEquals(mapOf("c1" to listOf("Beach", "comfort read"), "c2" to listOf("beach")), backend.tags())
    }

    @Test fun `a tag goes on, and one that's there already is no trouble`() = runBlocking {
        val backend = signedIn()
        service.answer("POST /rest/v1/book_tags", "")
        backend.addTag("c1", "Beach")
        assertEquals(json("""{"user_book_id":"c1","tag":"Beach"}"""), json(one("POST /rest/v1/book_tags").body).let { (it as? JsonArray)?.single() ?: it })
        service.answer("POST /rest/v1/book_tags", """{"code":"23505","message":"duplicate key"}""", 409)
        backend.addTag("c1", "beach")
        service.answer("POST /rest/v1/book_tags", """{"code":"23514","message":"too many tags"}""", 400)
        assertEquals("23514", failure { backend.addTag("c1", "one more") }.code)
    }

    @Test fun `a tag comes off`() = runBlocking {
        val backend = signedIn()
        service.answer("DELETE /rest/v1/book_tags", "")
        backend.removeTag("c1", "comfort read")
        assertEquals("eq.c1", one("DELETE /rest/v1/book_tags").param("user_book_id"))
        assertEquals("eq.comfort read", one("DELETE /rest/v1/book_tags").param("tag"))
    }

    // How your bookcase is built

    @Test fun `your look, and the one everybody starts with`() = runBlocking {
        val backend = signedIn()
        service.answer("/user_achievements", """[{"key":"on_a_roll"},{"key":"critic"},{"key":"a_newer_stamp"}]""")
        service.answer("/user_settings", """[{"bookcase_shelf":"oak","bookcase_back":"wood","bookcase_edge":"names","bookcase_keepsakes":["quill","plant","cat"],"bookcase_keepsake_spots":{"quill":{"section":"2026"},"plant":{"section":"want","before":"C1","order":1.5}}}]""")
        val look = ShelfLook(ShelfStyle.Oak, ShelfBack.Wood, ShelfEdge.Names, listOf(Keepsake.Plant), mapOf(Keepsake.Plant to KeepsakeSpot("want", "c1", 1.5)))
        assertEquals("a keepsake stands while you have its stamp", Bookcase(look, listOf(Keepsake.Plant, Keepsake.Inkwell)), backend.bookcase())
        assertEquals("eq.$ME", one("/user_settings").param("user_id"))
        assertEquals("eq.$ME", one("/user_achievements").param("user_id"))
        service.answer("/user_achievements", "[]")
        service.answer("/user_settings", "[]")
        assertEquals(Bookcase(ShelfLook(), emptyList()), backend.bookcase())
        service.answer("/user_settings", """[{"bookcase_shelf":"marble","bookcase_back":null,"bookcase_edge":3,"bookcase_keepsakes":null,"bookcase_keepsake_spots":7}]""")
        assertEquals("what this version doesn't know", ShelfLook(), backend.bookcase().look)
    }

    @Test fun `your stamps are counted before they're read, so one you just earned is there`() = runBlocking {
        val backend = signedIn()
        service.answer("/rpc/sync_achievements", "[]")
        service.answer("/user_achievements", """[{"key":"on_a_roll"}]""")
        service.answer("/user_settings", "[]")
        assertEquals(listOf(Keepsake.Plant), backend.bookcase().earned)
        val asked = service.asked("/rest/v1/").map { it.path.substringAfterLast("/") }
        assertTrue("$asked", asked.indexOf("sync_achievements") in 0..<asked.indexOf("user_achievements"))
        assertEquals(json("""{"p_tz":"${ZoneId.systemDefault().id}"}"""), json(one("/rpc/sync_achievements").body))
    }

    @Test fun `when they can't be counted, those you had are there`() = runBlocking {
        val backend = signedIn()
        service.answer("/user_achievements", """[{"key":"on_a_roll"}]""")
        service.answer("/user_settings", "[]")
        service.answer("/rpc/sync_achievements", """{"message":"No"}""", 500)
        assertEquals(listOf(Keepsake.Plant), backend.bookcase().earned)
        service.silentOn = "/rpc/sync_achievements"
        service.answer("/rpc/sync_achievements", "[]")
        assertEquals("nor when they take forever", listOf(Keepsake.Plant), withTimeout(20_000) { backend.bookcase().earned })
    }

    @Test fun `a style is saved alone, and keepsakes with a look only when you set them out`() = runBlocking {
        val backend = signedIn()
        service.answer("POST /rest/v1/user_settings", "", 201)
        backend.saveShelfStyle(ShelfStyle.Glass)
        val style = one("POST /rest/v1/user_settings")
        assertEquals("user_id", style.param("on_conflict"))
        assertEquals(json("""{"user_id":"$ME","bookcase_shelf":"glass"}"""), json(style.body).let { (it as? JsonArray)?.single() ?: it })
        service.answer("POST /rest/v1/user_settings", "", 201)
        val look = ShelfLook(ShelfStyle.Oak, ShelfBack.Color, ShelfEdge.Thin, listOf(Keepsake.Cat, Keepsake.Plant), mapOf(Keepsake.Cat to KeepsakeSpot("want")))
        assertNull(backend.saveShelfLook(look, null))
        assertEquals(json("""{"user_id":"$ME","bookcase_shelf":"oak","bookcase_back":"color","bookcase_edge":"thin"}"""), written())
        service.answer("POST /rest/v1/user_settings", "", 201)
        service.answer("GET /rest/v1/user_settings", """[{"bookcase_keepsakes":["plant"]}]""")
        assertEquals(listOf(Keepsake.Cat, Keepsake.Plant), backend.saveShelfLook(look, listOf(Keepsake.Plant)))
        assertEquals("where they stand is saved as you move them", json("""{"user_id":"$ME","bookcase_shelf":"oak","bookcase_back":"color","bookcase_edge":"thin","bookcase_keepsakes":["cat","plant"]}"""), written())
    }

    @Test fun `setting keepsakes out leaves what was set out elsewhere meanwhile`() = runBlocking {
        val backend = signedIn()
        service.answer("GET /rest/v1/user_settings", """[{"bookcase_keepsakes":["quill","mug"]}]""")
        service.answer("POST /rest/v1/user_settings", "", 201)
        val look = ShelfLook(ShelfStyle.Oak, keepsakes = listOf(Keepsake.Cat, Keepsake.Plant))
        assertEquals("the plant was put away elsewhere", listOf(Keepsake.Cat, Keepsake.Mug), backend.saveShelfLook(look, listOf(Keepsake.Plant)))
        assertEquals("eq.$ME", one("GET /rest/v1/user_settings").param("user_id"))
        assertEquals(json("""["cat","quill","mug"]"""), written().jsonObject["bookcase_keepsakes"])
    }

    private fun written() = json(service.asked("POST /rest/v1/user_settings").last().body).let { (it as? JsonArray)?.single() ?: it }

    @Test fun `a keepsake is moved, and the others stay where they are`() = runBlocking {
        val backend = signedIn()
        service.answer("GET /rest/v1/user_settings", """[{"bookcase_keepsake_spots":{"quill":{"section":"2026"},"plant":{"section":"want"},"cat":{"section":"reading","order":2}}}]""")
        service.answer("POST /rest/v1/user_settings", "", 201)
        backend.moveKeepsake(Keepsake.Plant, KeepsakeSpot("did_not_finish", "c1", -1.0))
        assertEquals("eq.$ME", one("GET /rest/v1/user_settings").param("user_id"))
        assertEquals(json("""{"user_id":"$ME","bookcase_keepsake_spots":{"quill":{"section":"2026"},"plant":{"section":"did_not_finish","before":"c1","order":-1.0},"cat":{"section":"reading","order":2}}}"""), written())
        service.answer("GET /rest/v1/user_settings", """[{"bookcase_keepsake_spots":{"plant":{"section":"want"}}}]""")
        service.answer("POST /rest/v1/user_settings", "", 201)
        backend.moveKeepsake(Keepsake.Plant, null)
        assertEquals("it finds its own shelf again", json("""{"user_id":"$ME","bookcase_keepsake_spots":{}}"""), written())
        service.answer("GET /rest/v1/user_settings", "[]")
        service.answer("POST /rest/v1/user_settings", "", 201)
        backend.moveKeepsake(Keepsake.Cat, KeepsakeSpot("want"))
        assertEquals("nothing saved yet", json("""{"user_id":"$ME","bookcase_keepsake_spots":{"cat":{"section":"want"}}}"""), written())
    }

    @Test fun `a keepsake is put away, and the others stay out`() = runBlocking {
        val backend = signedIn()
        service.answer("GET /rest/v1/user_settings", """[{"bookcase_keepsakes":["cat","quill","plant"]}]""")
        service.answer("POST /rest/v1/user_settings", "", 201)
        backend.putAway(Keepsake.Cat)
        assertEquals(json("""{"user_id":"$ME","bookcase_keepsakes":["quill","plant"]}"""), written())
        service.answer("GET /rest/v1/user_settings", """[{"bookcase_keepsakes":["quill","plant"]}]""")
        backend.putAway(Keepsake.Cat)
        assertEquals("it was already", 1, service.asked("POST /rest/v1/user_settings").size)
    }

    // Series

    @Test fun `the catalog's books of your series, by the series' key`() = runBlocking {
        val backend = signedIn()
        service.answer(
            "/rest/v1/books",
            """[{"id":"b3","title":"Oathbringer","cover_url":"https://c/3.jpg","series_name":"The Stormlight Archive","series_position":3},
                {"id":"b4","title":"Nameless","cover_url":null,"series_name":null,"series_position":null}]""",
        )
        assertEquals(mapOf(Series.key("The Stormlight Archive") to listOf(MissingBook("b3", "Oathbringer", "https://c/3.jpg", 3.0))), backend.booksOfSeries((1..250).map { "$it" }))
        val asked = one("/rest/v1/books")
        assertEquals("id,title,cover_url,series_name,series_position", asked.param("select")?.replace(" ", ""))
        assertEquals("200 series at most, which fit in an address", 200, asked.param("hardcover_series_id")!!.removePrefix("in.(").removeSuffix(")").split(",").size)
        assertEquals("series_position.asc.nullslast", asked.param("order"))
        assertEquals("1000", asked.param("limit"))
        backend.booksOfSeries(emptyList())
        assertEquals("nothing to ask", 1, service.asked("/rest/v1/books").size)
    }

    @Test fun `a series' number reads as text or as a number, and a copy knows its places`() {
        fun row(series: String) = lenient.decodeFromString<ShelfRow>(
            """{"id":"c1","status":"reading","updated_at":"2026-12-01","library_position":3,"read_position":2,"progress_percent":40.5,
                "book":{"id":"b1","title":"Edgedancer","hardcover_series_id":$series,"subjects_checked_at":null}}""",
        )
        assertEquals("997", row("997").book.seriesId)
        assertEquals("997", row("\"997\"").book.seriesId)
        assertNull(row("null").book.seriesId)
        val book = row("997").shelfBook()
        assertEquals(listOf(3, 2, 40.5, "Edgedancer"), listOf(book.libraryPlace, book.readPlace, book.percent, book.about.title))
        assertTrue("never looked up", row("null").book.needsGenre)
        assertFalse(row("null").book.copy(subjectsCheckedAt = "2026-12-01").needsGenre)
        assertFalse(row("null").book.copy(comicKind = "issue").needsGenre)
        assertFalse(row("null").book.copy(subjects = listOf("fantasy")).needsGenre)
    }

    @Test fun `the website looks up genres, a few books at a time`() = runBlocking {
        val backend = signedIn()
        service.answer("POST /api/v1/me/library/genres", """{"checked":8,"found":5,"remaining":12}""")
        assertEquals(GenreFill(checked = 8, remaining = 12), backend.findGenres())
        assertEquals("Bearer access-1", one("/api/v1/me/library/genres").bearer)
    }

    @Test fun `the website reads your covers' colors, and what can't be read is left out`() = runBlocking {
        val backend = signedIn()
        service.answer(
            "POST /api/v1/spine-colors",
            """{"palettes":{"https://a/1.jpg":{"base":"#040603","accent":"#26F307","ink":"#26f307"},"https://a/2.jpg":{"base":"#444444","accent":"#ffffff","ink":"#555555"},"https://a/3.jpg":{"base":null}},"pending":3}""",
        )
        assertEquals(SpineAnswer(mapOf("https://a/1.jpg" to SpinePalette("#040603", "#26f307", "#26f307")), pending = 3), backend.spineColors())
        assertEquals("Bearer access-1", one("/api/v1/spine-colors").bearer)
    }

    // Several books

    private fun moved(ids: List<String>) = ids.joinToString(",", "[", "]") { """{"id":"$it","point":{"status":"reading","n":"$it"}}""" }

    @Test fun `moves 100 books at a time, and takes them back last part first`() = runBlocking {
        val backend = signedIn()
        service.answer("rpc/move_books", moved(listOf("c1")))
        val moves = backend.moveBooks(ids(1..150), "finished")
        assertNull(moves.failed)
        assertEquals(listOf("c1", "c1"), moves.done.map { it.id })
        val asked = service.asked("rpc/move_books").map { json(it.body).jsonObject }
        assertEquals(listOf(ids(1..100), ids(101..150)), asked.map { part -> part.getValue("p_user_books").jsonArray.map { it.jsonPrimitive.content } })
        assertEquals(JsonPrimitive("finished"), asked[0]["p_status"])

        service.answer("rpc/undo_move_books", "null")
        backend.undoMoves(ids(1..150).map { MovedBook(it, JsonPrimitive("point $it")) })
        val back = service.asked("rpc/undo_move_books").map { json(it.body).jsonObject.getValue("p_moves").jsonArray }
        assertEquals("the last first", listOf(50, 100), back.map { it.size })
        assertEquals(json("""{"id":"c101","point":"point c101"}"""), back[0][0])
    }

    @Test fun `books that were all gone moved nowhere`() = runBlocking {
        val backend = signedIn()
        service.answer("rpc/move_books", "[]")
        assertEquals(BackendError.GONE, failure { backend.moveBooks(listOf("c1"), "reading") }.code)
    }

    @Test fun `a part that failed leaves what moved before it`() = runBlocking {
        val backend = signedIn()
        service.answer("rpc/move_books", moved(listOf("c1")))
        service.fail("rpc/move_books", after = 1)
        val moves = backend.moveBooks(ids(1..250), "reading")
        assertEquals(listOf("c1"), moves.done.map { it.id })
        assertTrue(moves.failed!!.isOffline)
        assertEquals("the third part isn't tried", 2, service.asked("rpc/move_books").size)
        service.offline = true
        assertTrue("nothing moved at all", failure { backend.moveBooks(listOf("c1"), "reading") }.isOffline)
    }

    @Test fun `a format, or none, 200 books at a time`() = runBlocking {
        val backend = signedIn()
        service.answer("PATCH /rest/v1/user_books", "")
        backend.setFormat(ids(1..201), "ebook")
        backend.setFormat(listOf("c1"), null)
        val asked = service.asked("PATCH /rest/v1/user_books")
        assertEquals(listOf(200, 1, 1), asked.map { it.param("id")!!.removePrefix("in.(").removeSuffix(")").split(",").size })
        assertEquals(listOf("""{"format":"ebook"}""", """{"format":"ebook"}""", """{"format":null}"""), asked.map { it.body })
    }

    @Test fun `several books leave your library`() = runBlocking {
        val backend = signedIn()
        service.answer("DELETE /rest/v1/user_books", "")
        backend.removeCopies(ids(1..201))
        assertEquals(listOf(200, 1), service.asked("DELETE /rest/v1/user_books").map { it.param("id")!!.split(",").size })
    }

    @Test fun `your own order, and that of the one shelf with all of Read`() = runBlocking {
        val backend = signedIn()
        service.answer("rpc/reorder_library", "")
        service.answer("rpc/reorder_read_shelf", "")
        backend.orderLibrary(listOf("c2", "c1"))
        backend.orderRead(listOf("c3", "c1"))
        assertEquals("""{"p_entries":["c2","c1"]}""", service.asked("rpc/reorder_library").single().body)
        assertEquals("""{"p_entries":["c3","c1"]}""", service.asked("rpc/reorder_read_shelf").single().body)
    }

    // As a file

    @Test fun `your library as Goodreads reads it, letter for letter`() = runBlocking {
        val backend = signedIn()
        val file = "Title,Author\nLes Misérables,Victor Hugo\n"
        service.answer("GET /api/v1/me/export/goodreads", file)
        assertArrayEquals(file.toByteArray(), backend.goodreadsFile())
        service.answer("GET /api/v1/me/export/goodreads", "Couldn't read your library. Try again.", 500)
        assertEquals(500, failure { backend.goodreadsFile() }.status)
    }
}
