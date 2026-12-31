package live.bookworms.app.data

import java.time.ZoneId
import kotlinx.coroutines.flow.first
import kotlinx.coroutines.runBlocking
import kotlinx.coroutines.withTimeout
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.buildJsonObject
import kotlinx.serialization.json.put
import live.bookworms.app.auth.TestKeys
import live.bookworms.rules.AudioChapter
import live.bookworms.rules.BookPerson
import live.bookworms.rules.FinishEstimate
import live.bookworms.rules.FinishTime
import live.bookworms.rules.FriendBook
import live.bookworms.rules.GivenCheer
import live.bookworms.rules.Person
import live.bookworms.rules.Reads
import live.bookworms.rules.ReportReason
import live.bookworms.rules.TextChapter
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

/** What the app asks for a book and how it saves, compared with what the iPhone app sends. */
@RunWith(RobolectricTestRunner::class)
class SupabaseBooksTest {
    @get:Rule val folder = TemporaryFolder()

    private val service = PretendService()

    private suspend fun signedIn(): SupabaseBackend {
        service.answer("token?grant_type=password", PretendService.session())
        val backend = SupabaseBackend(
            url = "https://made-up.supabase.co", key = "sb_publishable_made_up", folder = folder.root, keys = TestKeys(),
            engine = service.engine, open = {}, languages = { "de-DE, en-US" }, followsTheApp = false,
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

    private fun PretendService.Asked.select() = param("select")?.replace(" ", "")

    private fun String.squeezed() = replace(" ", "")

    /** The body, key by key, so the order they were put in doesn't matter. */
    private fun PretendService.Asked.json() = Json.parseToJsonElement(body).let { (it as? JsonArray)?.single() ?: it }

    private fun json(text: String) = Json.parseToJsonElement(text)

    /** What the database says when a copy was changed. */
    private fun changes() = service.answer("PATCH /rest/v1/user_books", """[{"id":"c1"}]""")

    // Your copies

    @Test fun `a copy comes with all your page shows of it`() = runBlocking {
        val backend = signedIn()
        service.answer(
            "/user_books",
            """[{"id":"c1","book_id":"b1","status":"reading","format":"ebook","total_pages":310,"total_seconds":28920,"progress_percent":41.7,
                "spoiler_shield":true,"started_on":"2026-12-01","updated_at":"2026-12-02","rating":9,"review":"Good","review_has_spoilers":true,
                "moods":["dark"],"pace":"fast","own_series_name":"Mine","own_series_position":2.5,"own_genre":"fantasy","last_active_at":"2026-12-03",
                "book":{"id":"b1","title":"Piranesi","subtitle":"A novel","authors":["Susanna Clarke"],"published_year":2020,"page_count":272,
                "series_name":"House","series_position":1,"series_count":3,"isbn13":"9781635575637","comic_kind":null,"subjects":["Fantasy"]}}]""",
        )
        val row = backend.library().single()
        assertEquals("ebook", row.format)
        assertEquals(310, row.totalPages)
        assertEquals(28920, row.totalSeconds)
        assertTrue(row.spoilerShield && row.reviewHasSpoilers)
        assertEquals("Good", row.review)
        assertEquals(listOf("dark"), row.moods)
        assertEquals("fast", row.pace)
        assertEquals("Mine" to 2.5, row.ownSeriesName to row.ownSeriesPosition)
        assertEquals("fantasy", row.ownGenre)
        assertEquals("2026-12-03", row.lastActiveAt)
        assertEquals("b1", row.bookId)
        assertEquals(ShelfRow.Book("b1", "Piranesi", listOf("Susanna Clarke"), null, "A novel", 2020, 272, "House", 1.0, 3, "9781635575637", null, listOf("Fantasy")), row.book)
    }

    @Test fun `a copy kept by the app's first version still reads`() {
        val old = """{"id":"c1","status":"reading","updated_at":"2026-12-01","book":{"id":"b1","title":"Piranesi","authors":["Susanna Clarke"]}}"""
        val row = Json.decodeFromString<ShelfRow>(old)
        assertEquals("b1", row.bookId)
        assertNull(row.format)
        assertFalse(row.spoilerShield)
        assertEquals(emptyList<String>(), row.moods)
    }

    @Test fun `which copies are private`() = runBlocking {
        val backend = signedIn()
        service.answer("/user_books", """[{"id":"c1"},{"id":"c2"}]""")
        assertEquals(setOf("c1", "c2"), backend.privateIds())
        assertEquals("eq.$ME", one("/user_books").param("user_id"))
        assertEquals("eq.true", one("/user_books").param("private"))
    }

    // The book

    @Test fun `a book of the catalog, or null when there's none`() = runBlocking {
        val backend = signedIn()
        service.answer(
            "/rest/v1/books",
            """[{"id":"b1","title":"Saga #12","subtitle":null,"authors":null,"published_year":2013,"page_count":null,"series_name":"Saga","series_position":12,
                "series_count":null,"cover_url":"https://c/1.jpg","series_slug":"saga","comic_kind":"issue","issue_number":"12","metron_series_id":"33"}]""",
        )
        assertEquals(
            BookRow("b1", "Saga #12", publishedYear = 2013, seriesName = "Saga", seriesPosition = 12.0, seriesSlug = "saga", coverUrl = "https://c/1.jpg", comicKind = "issue", issueNumber = "12", metronSeriesId = "33"),
            backend.book("b1"),
        )
        assertEquals(Reads.BOOK_PAGE_COLUMNS.squeezed(), one("/rest/v1/books").select())
        assertEquals("eq.b1", one("/rest/v1/books").param("id"))
        service.answer("/rest/v1/books", "[]")
        assertNull(backend.book("b1"))
        service.answer("/rest/v1/books", """{"code":"57014","message":"timeout"}""", 500)
        assertEquals(500, failure { backend.book("b1") }.status)
    }

    @Test fun `what a volume collects, and how much of it you read`() = runBlocking {
        val backend = signedIn()
        service.answer("/rest/v1/books", """[{"collects_metron_ids":["7","8","9"],"collects_label":"#1-3","gcd_id":"44"}]""")
        service.answer("/rest/v1/user_books", """[{"book_id":"x","books":{"metron_id":"7"}},{"book_id":"y","books":{"metron_id":"8"}}]""")
        assertEquals(Collects("#1-3", total = 3, read = 2, gcdId = "44"), backend.collects("b1"))
        val asked = one("/rest/v1/user_books")
        assertEquals("book_id,books!inner(metron_id)", asked.select())
        assertEquals("eq.$ME", asked.param("user_id"))
        assertEquals("eq.finished", asked.param("status"))
        assertTrue(asked.param("books.metron_id").orEmpty().startsWith("in.("))
        service.answer("/rest/v1/books", """[{"collects_metron_ids":null,"collects_label":"#1-3","gcd_id":null}]""")
        assertEquals(Collects("#1-3", total = 0, read = 0), backend.collects("b1"))
        service.answer("/rest/v1/books", """[{"collects_metron_ids":null,"collects_label":null,"gcd_id":null}]""")
        assertNull(backend.collects("b1"))
    }

    @Test fun `text and audio chapters, with the audiobook's length and where they came from`() = runBlocking {
        val backend = signedIn()
        service.answer(
            "/book_chapters",
            """[{"kind":"text","title":"One","start_percent":0,"start_seconds":null},{"kind":"audio","title":"Opening","start_percent":null,"start_seconds":0},
                {"kind":"audio","title":"One","start_percent":null,"start_seconds":61}]""",
        )
        service.answer("/rest/v1/books", """[{"audio_seconds":28920,"text_chapters_source":"epub","audio_chapters_source":"audnexus","audible_asin":"B08G9PRS1K"}]""")
        val lists = backend.chapters("b1")
        assertEquals(listOf(TextChapter("One", 0.0)), lists.text)
        assertEquals(listOf(AudioChapter("Opening", 0.0), AudioChapter("One", 61.0)), lists.audio)
        assertEquals(ChapterLists(lists.text, lists.audio, 28920, "epub", "audnexus", "B08G9PRS1K"), lists)
        assertEquals("eq.b1", one("/book_chapters").param("book_id"))
        assertTrue(one("/book_chapters").param("order").orEmpty().startsWith("idx.asc"))
        service.answer("/book_chapters", "[]", 500)
        assertEquals(500, failure { backend.chapters("b1") }.status)
    }

    // What the website knows

    @Test fun `asks the website as you, in your languages`() = runBlocking {
        val backend = signedIn()
        service.answer(
            "/api/v1/books/b1/details",
            """{"description":"A house.","descriptionSource":"open_library","descriptionUrl":"https://openlibrary.org/x","genres":[{"slug":"fantasy","label":"Fantasy"}],
                "publishedYear":2020,"pageCount":272,"audioSeconds":null,"chapterCount":7,"awards":[]}""",
        )
        assertEquals(
            BookDetails("A house.", "open_library", "https://openlibrary.org/x", listOf(BookDetails.Genre("fantasy", "Fantasy")), 2020, 272, null, 7),
            backend.details("b1"),
        )
        val asked = one("/details")
        assertEquals("bookworms.live", asked.request.url.host)
        assertEquals("https", asked.request.url.protocol.name)
        assertEquals("Bearer access-1", asked.bearer)
        assertEquals("de-DE, en-US", asked.request.headers["Accept-Language"])
        // The project's key is for the database alone.
        assertNull(asked.request.headers["apikey"])
    }

    @Test fun `a book the website doesn't know is null, and any other trouble is an error`() = runBlocking {
        val backend = signedIn()
        service.answer("/details", """{"error":"not_found"}""", 404)
        assertNull(backend.details("b1"))
        service.answer("/details", "Bad gateway", 502)
        assertEquals(502, failure { backend.details("b1") }.status)
        service.answer("/details", "<html>")
        assertFalse(failure { backend.details("b1") }.isOffline)
        service.offline = true
        assertTrue(failure { backend.details("b1") }.isOffline)
    }

    @Test fun `a sign-in the website no longer takes is renewed once`() = runBlocking {
        val backend = signedIn()
        service.answer("/details", """{"error":"unauthorized"}""", 401)
        service.answer("token?grant_type=refresh_token", PretendService.session(token = "access-2", refresh = "refresh-2"))
        assertEquals(401, failure { backend.details("b1") }.status)
        assertEquals(listOf("Bearer access-1", "Bearer access-2"), service.asked("/details").map { it.bearer })
        assertEquals(1, service.asked("grant_type=refresh_token").size)
    }

    @Test fun `ratings, each left out when nobody rated`() = runBlocking {
        val backend = signedIn()
        service.answer(
            "/ratings",
            """{"bookWorms":{"ratingsCount":4,"average":4.5,"readers":6,"moods":["dark"],"pace":"fast"},
                "openLibrary":{"average":4.1,"count":12400,"wantToRead":900,"url":"https://openlibrary.org/x"},"google":null}""",
        )
        val ratings = backend.ratings("b1")
        assertEquals(BookRatings.BookWorms(4, 4.5, 6, listOf("dark"), "fast"), ratings.bookWorms)
        assertEquals(BookRatings.OpenLibrary(4.1, 12400, 900, "https://openlibrary.org/x"), ratings.openLibrary)
        assertNull(ratings.google)
        service.answer("/ratings", """{"bookWorms":{"ratingsCount":1,"average":null,"readers":1,"moods":[],"pace":null},"openLibrary":null,"google":null}""")
        assertNull(backend.ratings("b1").rated().bookWorms)
    }

    @Test fun `when you'll finish, by your own day`() = runBlocking {
        val backend = signedIn()
        service.answer(
            "/api/v1/stats",
            """{"timeZone":"America/New_York","today":"2026-12-29","streak":{"current":3},
                "estimates":{"c1":{"remaining":"223 pages left","percentPerDay":4.5,"daysLeft":3,"finishDate":"2027-01-01"},"c2":{"remaining":"60% left","percentPerDay":null,"daysLeft":null,"finishDate":null}}}""",
        )
        val stats = backend.stats(ZoneId.of("America/New_York"))
        assertEquals("2026-12-29", stats.today)
        assertEquals(FinishEstimate("223 pages left", 4.5, 3, "2027-01-01"), stats.estimates["c1"])
        assertEquals(FinishEstimate("60% left", null, null, null), stats.estimates["c2"])
        assertEquals("America/New_York", one("/api/v1/stats").param("tz"))
    }

    // Finding and saving chapters

    @Test fun `looks for the book on Audible, with your words`() = runBlocking {
        val backend = signedIn()
        service.answer("/audible", """{"results":[{"asin":"B1","title":"Piranesi","authors":["Susanna Clarke"],"narrators":["Chiwetel Ejiofor"],"runtimeSeconds":25020},{"asin":"B2","title":"ASIN B2","authors":[],"narrators":[],"runtimeSeconds":null}]}""")
        assertEquals(
            listOf(AudibleEdition("B1", "Piranesi", listOf("Susanna Clarke"), listOf("Chiwetel Ejiofor"), 25020), AudibleEdition("B2", "ASIN B2")),
            backend.findAudible("b1", "piranesi & co"),
        )
        assertEquals("piranesi & co", one("GET /api/v1/books/b1/audible").param("q"))
    }

    @Test fun `uses an edition's chapter times`() = runBlocking {
        val backend = signedIn()
        service.answer("POST /api/v1/books/b1/audible", """{"saved":31,"runtimeSeconds":25020}""")
        backend.useAudible("b1", "B1")
        assertEquals("""{"asin":"B1"}""", one("POST /api/v1/books/b1/audible").body)
        service.answer("POST /api/v1/books/b1/audible", """{"error":"no chapter times for that edition"}""", 404)
        assertEquals(404, failure { backend.useAudible("b1", "B1") }.status)
    }

    @Test fun `a typed chapter list goes to the website, whose sentence comes back`() = runBlocking {
        val backend = signedIn()
        service.answer("/chapters", """{"saved":2}""")
        assertEquals(2, backend.saveChapters("b1", ChapterKind.Audio, "One | 0:00\nTwo | 1:01", totalPages = null, audioLength = "8:02"))
        assertEquals(json("""{"kind":"audio","lines":"One | 0:00\nTwo | 1:01","audioLength":"8:02"}"""), one("/chapters").json())
        assertEquals("POST", one("/chapters").request.method.value)
        service.answer("/chapters", """{"error":"Line 2 needs a page."}""", 400)
        assertEquals("Line 2 needs a page.", failure { backend.saveChapters("b1", ChapterKind.Text, "x", 300, null) }.forReader)
        assertEquals(json("""{"kind":"text","lines":"x","totalPages":300}"""), service.asked("/chapters").last().json())
        service.answer("/chapters", """{"error":"unauthorized"}""", 403)
        assertNull(failure { backend.saveChapters("b1", ChapterKind.Text, "x", 300, null) }.forReader)
    }

    // Your reading log

    @Test fun `the latest 50 entries, and an odd one is left out alone`() = runBlocking {
        val backend = signedIn()
        service.answer(
            "/progress_events",
            """[{"id":12,"format":"physical","percent":41.7,"page":120,"position_seconds":null,"chapter_label":"Chapter 12","note":"Hm","created_at":"2026-12-14T10:00:00Z","minutes":25},
                {"id":null,"format":"physical","percent":1,"created_at":"2026-12-13T10:00:00Z"},
                {"id":10,"format":"audiobook","percent":5,"page":null,"position_seconds":600,"chapter_label":null,"note":null,"created_at":"2026-12-12T10:00:00Z","minutes":null}]""",
        )
        assertEquals(
            listOf(
                LogEvent(12, "physical", 41.7, 120, null, "Chapter 12", "Hm", "2026-12-14T10:00:00Z", 25),
                LogEvent(10, "audiobook", 5.0, positionSeconds = 600, createdAt = "2026-12-12T10:00:00Z"),
            ),
            backend.log("c1"),
        )
        val asked = one("/progress_events")
        assertEquals("id,format,percent,page,position_seconds,chapter_label,note,created_at,minutes", asked.select())
        assertEquals("eq.c1", asked.param("user_book_id"))
        assertTrue(asked.param("order").orEmpty().startsWith("created_at.desc"))
        assertEquals("50", asked.param("limit"))
        service.answer("/progress_events", """[{"id":null}]""")
        assertEquals("unreadable", failure { backend.log("c1") }.code)
    }

    @Test fun `a log is one insert when the copy stays as it is`() = runBlocking {
        val backend = signedIn()
        service.answer("POST /rest/v1/progress_events", "", 201)
        backend.saveLog("c1", NewLog("physical", 41.7, page = 120, chapter = "Chapter 12", note = "  Hm \n", minutes = 25))
        assertEquals(emptyList<Any>(), service.asked("/user_books"))
        assertEquals(
            json("""{"user_book_id":"c1","format":"physical","percent":41.7,"page":120,"chapter_label":"Chapter 12","note":"Hm","source":"manual","minutes":25}"""),
            one("/progress_events").json(),
        )
    }

    @Test fun `a log that says more about the copy changes that first`() = runBlocking {
        val backend = signedIn()
        changes()
        service.answer("POST /rest/v1/progress_events", "", 201)
        backend.saveLog("c1", NewLog("audiobook", 50.0, positionSeconds = 3600, copy = NewLog.Copy(totalSeconds = 7200)))
        assertEquals(json("""{"format":"audiobook","total_seconds":7200}"""), one("PATCH /rest/v1/user_books").json())
        assertEquals("eq.c1", one("PATCH /rest/v1/user_books").param("id"))
        val lines = service.asked.map { it.request.method.value }.takeLast(2)
        assertEquals(listOf("PATCH", "POST"), lines)
    }

    @Test fun `long notes and labels are cut, an empty note is none, and minutes stay in a day`() = runBlocking {
        val backend = signedIn()
        service.answer("POST /rest/v1/progress_events", "", 201)
        backend.saveLog("c1", NewLog("ebook", 130.0, chapter = "c".repeat(300), note = "n".repeat(1200), minutes = 5000))
        backend.saveLog("c1", NewLog("ebook", -1.0, note = "  ", minutes = 0))
        val (first, second) = service.asked("/progress_events").map { it.body }
        assertTrue(first, "\"percent\":100.0" in first && "\"minutes\":1440" in first)
        assertTrue("\"${"n".repeat(1000)}\"" in first && "\"${"c".repeat(200)}\"" in first)
        assertTrue(second, "\"percent\":0.0" in second && "\"minutes\":1" in second && "note" !in second)
    }

    @Test fun `an entry is taken off by its id`() = runBlocking {
        val backend = signedIn()
        service.answer("DELETE /rest/v1/progress_events", "")
        backend.deleteLog(12)
        assertEquals("eq.12", one("DELETE /rest/v1/progress_events").param("id"))
    }

    // Changing your copy

    @Test fun `a status, and back to Want to read forgets the finish date`() = runBlocking {
        val backend = signedIn()
        changes()
        backend.setStatus("c1", "reading")
        backend.setStatus("c1", "want_to_read")
        val asked = service.asked("PATCH /rest/v1/user_books")
        assertEquals(listOf("""{"status":"reading"}""", """{"status":"want_to_read","finished_on":null}""").map(::json), asked.map { it.json() })
        assertEquals(listOf("eq.c1", "eq.c1"), asked.map { it.param("id") })
    }

    @Test fun `what's taken off is written as null`() = runBlocking {
        val backend = signedIn()
        changes()
        suspend fun saved(vararg changes: CopyChange): Any {
            backend.saveCopy("c1", changes.toList())
            return service.asked("PATCH /rest/v1/user_books").last().json()
        }
        assertEquals(json("""{"rating":7}"""), saved(CopyChange.Rating(7)))
        assertEquals(json("""{"rating":null}"""), saved(CopyChange.Rating(null)))
        assertEquals(
            json("""{"rating":8,"review":"Good","review_has_spoilers":true,"moods":["dark"],"pace":"fast"}"""),
            saved(CopyChange.Review(8, " Good ", true, listOf("dark"), "fast")),
        )
        assertEquals(json("""{"rating":null,"review":null,"review_has_spoilers":false,"moods":[],"pace":null}"""), saved(CopyChange.Review.None))
        assertEquals(json("""{"format":null,"own_genre":null}"""), saved(CopyChange.Format(null), CopyChange.Genre(null)))
        assertEquals(json("""{"own_series_name":"House","own_series_position":2.5}"""), saved(CopyChange.Series("House", 2.5)))
        assertEquals(json("""{"own_series_name":null,"own_series_position":null}"""), saved(CopyChange.Series(null, null)))
        assertEquals(json("""{"spoiler_shield":true}"""), saved(CopyChange.SpoilerShield(true)))
    }

    @Test fun `a change shows on the copy as it was saved`() {
        val row = ShelfRow("c1", "reading", updatedAt = "2026-12-01", rating = 4, book = ShelfRow.Book("b1", "Piranesi"))
        assertEquals(9, CopyChange.Rating(9).on(row).rating)
        assertEquals("Good", CopyChange.Review(4, " Good ", false, emptyList(), null).on(row).review)
        assertNull(CopyChange.Review.None.on(row).rating)
        assertEquals("ebook", CopyChange.Format("ebook").on(row).format)
        assertEquals("fantasy", CopyChange.Genre("fantasy").on(row).ownGenre)
        assertEquals("House" to 1.0, CopyChange.Series("House", 1.0).on(row).let { it.ownSeriesName to it.ownSeriesPosition })
        assertTrue(CopyChange.SpoilerShield(true).on(row).spoilerShield)
    }

    @Test fun `a copy that's gone was not saved`() = runBlocking {
        val backend = signedIn()
        service.answer("PATCH /rest/v1/user_books", "[]")
        assertEquals(BackendError.GONE, failure { backend.setStatus("c1", "reading") }.code)
        assertEquals(BackendError.GONE, failure { backend.saveCopy("c1", listOf(CopyChange.Rating(3))) }.code)
        assertEquals(BackendError.GONE, failure { backend.setPrivate("c1", true) }.code)
    }

    @Test fun `private and shared again`() = runBlocking {
        val backend = signedIn()
        changes()
        backend.setPrivate("c1", true)
        assertEquals("""{"private":true}""", one("PATCH /rest/v1/user_books").body)
    }

    @Test fun `a book leaves your library`() = runBlocking {
        val backend = signedIn()
        service.answer("DELETE /rest/v1/user_books", "")
        backend.removeCopy("c1")
        assertEquals("eq.c1", one("DELETE /rest/v1/user_books").param("id"))
    }

    @Test fun `finished before, on a day or without one`() = runBlocking {
        val backend = signedIn()
        service.answer("rpc/finish_book_earlier", "null")
        backend.finishEarlier("c1", "2026-05-01")
        backend.finishEarlier("c1", null)
        assertEquals(
            listOf("""{"p_user_book":"c1","p_finished_on":"2026-05-01"}""", """{"p_user_book":"c1","p_finished_on":null}"""),
            service.asked("rpc/finish_book_earlier").map { it.body },
        )
    }

    @Test fun `how a book stood, and back to it whole`() = runBlocking {
        val backend = signedIn()
        val point = buildJsonObject { put("status", "reading"); put("last_event", 12) }
        service.answer("rpc/shelf_undo_point", point.toString())
        service.answer("rpc/undo_shelf_move", "null")
        assertEquals(point, backend.undoPoint("c1"))
        backend.undo("c1", point)
        assertEquals(json("""{"p_user_book":"c1","p_point":$point}"""), one("rpc/undo_shelf_move").json())
        service.answer("rpc/shelf_undo_point", "null")
        assertNull(backend.undoPoint("c1"))
    }

    // Other readers, and the kind of comic

    private fun user(id: String, name: String) = """"user_id":"$id","username":"${name.lowercase()}","display_name":"$name","avatar_url":null"""

    @Test fun `who of your people has a book, in the order they stand`() = runBlocking {
        val backend = signedIn()
        service.answer(
            "rpc/book_people",
            """[{${user("u3", "Leo")},"status":"finished","progress_percent":100,"format":"audiobook","rating":7,"is_friend":true,"updated_at":"2026-12-30T10:00:00+00:00"},
                {${user("u2", "Ana")},"status":"reading","progress_percent":41.80,"format":null,"rating":null,"is_friend":false,"updated_at":"2026-12-31T10:00:00+00:00"},
                {"user_id":"u4","status":"reading"}]""",
        )
        assertEquals(
            listOf(
                BookPerson("u2", "ana", "Ana", null, "reading", 41.8, updatedAt = "2026-12-31T10:00:00+00:00"),
                BookPerson("u3", "leo", "Leo", null, "finished", 100.0, "audiobook", 7, true, "2026-12-30T10:00:00+00:00"),
            ),
            backend.bookPeople("b1"),
        )
        assertEquals("""{"p_book":"b1"}""", one("rpc/book_people").body)
    }

    @Test fun `what they made of it, with the cheers and the replies`() = runBlocking {
        val backend = signedIn()
        fun by(id: String, name: String) = """"user":{"id":"$id","username":"${name.lowercase()}","display_name":"$name","avatar_url":null}"""
        val book = """"book":{"id":"b1","title":"Emma","authors":["Jane Austen"],"cover_url":null}"""
        val at = "2026-12-30T10:00:00+00:00"
        service.answer(
            "rpc/book_reviews",
            """[{"id":"c2",${by("u2", "Ana")},$book,"status":"finished","at":"$at","rating":8,"review":"Yes","review_has_spoilers":true,"moods":["dark"],"pace":null,"finished_on":"2026-12-29","waits":false,"my_percent":41.8,
                 "cheers":[{"emoji":"clap","from_user":"u3"}],"reply_count":1,"last_reply":{"author_id":"u3","author_name":"Leo","body":"No","created_at":"$at"}},
                {"id":"c3",${by(ME, "Sam")},$book,"status":"finished","at":"$at","rating":null,"review":null,"moods":[],"pace":null,"waits":false,"my_percent":null,"cheers":[],"reply_count":0,"last_reply":null},
                {"id":"c4","user":null,$book,"status":"finished","at":"$at"}]""",
        )
        val emma = FriendBook("b1", "Emma", "Jane Austen")
        assertEquals(
            listOf(
                ReviewCard(
                    "c2", Person("u2", "ana", "Ana"), emma, "finished", at, 8, "Yes", true, listOf("dark"), finishedOn = "2026-12-29", myPercent = 41.8,
                    cheers = listOf(GivenCheer("clap", "u3")), replies = 1, last = LastReply("u3", "Leo", "No", at),
                ),
                ReviewCard("c3", Person(ME, "sam", "Sam"), emma, "finished", at),
            ),
            backend.bookReviews("b1"),
        )
        assertEquals(json("""{"p_book":"b1","p_limit":30}"""), one("rpc/book_reviews").json())
    }

    @Test fun `in how many days it was read`() = runBlocking {
        val backend = signedIn()
        service.answer(
            "rpc/finish_times",
            """[{${user("u2", "Ana")},"format":"ebook","place":1,"days":7,"day":null,"progress_percent":null},
                {${user("u3", "Leo")},"format":null,"place":null,"days":null,"day":4,"progress_percent":71.90}]""",
        )
        assertEquals(
            listOf(FinishTime("u2", "ana", "Ana", null, "ebook", place = 1, days = 7), FinishTime("u3", "leo", "Leo", day = 4, percent = 71.9)),
            backend.finishTimes("b1"),
        )
        assertEquals("""{"p_book":"b1"}""", one("rpc/finish_times").body)
    }

    @Test fun `reports somebody, once`() = runBlocking {
        val backend = signedIn()
        service.answer("/reports", "", 201)
        backend.report("u2", ReportReason.Spam, " An ad ")
        assertEquals(json("""{"subject_type":"user","subject_id":"u2","reason":"spam","details":"An ad"}"""), one("/reports").json())
        service.answer("/reports", """{"code":"23505","message":"duplicate key value violates unique constraint","details":null,"hint":null}""", 409)
        backend.report("u2", ReportReason.Other, " ")
        service.answer("/reports", """{"code":"42501","message":"no","details":null,"hint":null}""", 403)
        assertEquals("42501", failure { backend.report("u2", ReportReason.Other, null) }.code)
    }

    @Test fun `who added a book, and what kind of comic it is`() = runBlocking {
        val backend = signedIn()
        service.answer("rpc/book_added_by_me", "true")
        assertTrue(backend.addedByMe("b1"))
        assertEquals("""{"p_book":"b1"}""", one("rpc/book_added_by_me").body)
        service.answer("rpc/book_added_by_me", "null")
        assertFalse(backend.addedByMe("b1"))
        service.answer("rpc/set_book_comic_kind", "null")
        backend.setComicKind("b1", "manga")
        assertEquals("""{"p_book":"b1","p_kind":"manga"}""", one("rpc/set_book_comic_kind").body)
    }

    // The timer and your settings

    @Test fun `the timer, with the book it's timing`() = runBlocking {
        val backend = signedIn()
        service.answer(
            "/reading_timers",
            """[{"user_book_id":"c1","started_at":"2026-12-29T10:00:00Z","paused_at":null,"paused_seconds":30,"user_book":{"book_id":"b1","format":"ebook","book":{"title":"Piranesi","authors":["Susanna Clarke","Someone"]}}}]""",
        )
        assertEquals(RunningTimer("c1", "b1", "Piranesi", "Susanna Clarke", "2026-12-29T10:00:00Z", null, 30), backend.timer())
        assertEquals(Reads.READING_TIMER_COLUMNS.squeezed(), one("/reading_timers").select())
        service.answer("/reading_timers", "[]")
        assertNull(backend.timer())
    }

    @Test fun `starting, pausing, going on and throwing the timer away`() = runBlocking {
        val backend = signedIn()
        service.answer("rpc/", "null")
        service.answer("DELETE /rest/v1/reading_timers", "")
        backend.startTimer("c1")
        backend.pauseTimer()
        backend.resumeTimer()
        backend.discardTimer()
        assertEquals("""{"p_user_book":"c1"}""", one("rpc/start_reading_timer").body)
        assertEquals(1, service.asked("rpc/pause_reading_timer").size)
        assertEquals(1, service.asked("rpc/resume_reading_timer").size)
        assertEquals("eq.$ME", one("DELETE /rest/v1/reading_timers").param("user_id"))
    }

    @Test fun `what plays when you finish is kept with your account`() = runBlocking {
        val backend = signedIn()
        service.answer("/user_settings", """[{"finish_moment":"confetti"}]""")
        assertEquals("confetti", backend.finishMoment())
        assertEquals("finish_moment", one("/user_settings").select())
        assertEquals("eq.$ME", one("/user_settings").param("user_id"))
        service.answer("/user_settings", "[]")
        assertNull(backend.finishMoment())
        service.answer("POST /rest/v1/user_settings", "", 201)
        backend.saveFinishMoment("none")
        val saved = one("POST /rest/v1/user_settings")
        assertEquals("user_id", saved.param("on_conflict"))
        assertTrue(saved.body, "\"user_id\":\"$ME\"" in saved.body && "\"finish_moment\":\"none\"" in saved.body)
    }

    // Cover art

    @Test fun `a book's editions come with what's said of them`() = runBlocking {
        val backend = signedIn()
        service.answer(
            "GET /api/v1/books/b1/covers",
            """{"options":[
                {"coverUrl":"https://covers.openlibrary.org/b/id/1-L.jpg","label":"Penguin · 2024","language":"eng","recommended":true,"current":true},
                {"coverUrl":"https://covers.openlibrary.org/b/id/2-L.jpg","label":"Nova · 2010","language":"spa","recommended":false},
                {"coverUrl":"https://covers.openlibrary.org/b/id/3-L.jpg","label":"Otava","language":"fin","recommended":false,"current":false},
                {"coverUrl":"https://covers.openlibrary.org/b/id/4-L.jpg","label":"Paperback","language":null,"recommended":false}
            ],"custom":true,"defaultCoverUrl":null}""",
        )
        val answer = backend.coverOptions("b1")
        assertEquals(listOf("Penguin · 2024", "Nova · 2010 · Spanish", "Otava · fin", "Paperback"), answer.map { it.says() })
        assertEquals(listOf(true, false, false, false), answer.map { it.current })
        assertEquals(listOf(true, false, false, false), answer.map { it.recommended })
        assertEquals("Suggested by the language you read in", "de-DE, en-US", one("/covers").request.headers["Accept-Language"])

        service.answer("GET /api/v1/books/b1/covers", """{"options":[]}""")
        assertEquals(emptyList<CoverOption>(), backend.coverOptions("b1"))
        service.answer("GET /api/v1/books/b1/covers", """{"error":"Open Library didn't answer. Try again in a minute."}""", 502)
        assertEquals(502, failure { backend.coverOptions("b1") }.status)
    }

    @Test fun `your pick goes to the website, and going back is a null`() = runBlocking {
        val backend = signedIn()
        service.answer("POST /api/v1/books/b1/covers", """{"coverUrl":null}""")
        backend.chooseCover("b1", "https://covers.openlibrary.org/b/id/2-L.jpg")
        backend.chooseCover("b1", null)
        assertEquals(listOf("""{"coverUrl":"https://covers.openlibrary.org/b/id/2-L.jpg"}""", """{"coverUrl":null}"""), service.asked("/covers").map { it.body })
    }

    @Test fun `a book that isn't in your library anymore is known as gone`() = runBlocking {
        val backend = signedIn()
        service.answer("POST /api/v1/books/b1/covers", """{"error":"add the book to your shelf first"}""", 403)
        assertEquals(BackendError.GONE, failure { backend.chooseCover("b1", null) }.code)
        service.answer("POST /api/v1/books/b1/covers", """{"error":"covers must come from Open Library or your own upload"}""", 400)
        assertEquals("website", failure { backend.chooseCover("b1", "https://elsewhere.example/1.jpg") }.code)
    }

    @Test fun `your own picture goes into your folder, and nothing is chosen yet`() = runBlocking {
        val backend = signedIn()
        service.answer("POST /storage/v1/object/covers/$ME/b1-", """{"Key":"covers/x.jpg","Id":"1"}""")
        val address = backend.uploadCover("b1", byteArrayOf(1, 2, 3))
        val sent = one("/storage/v1/object/covers/")
        assertTrue(sent.path, Regex("/storage/v1/object/covers/$ME/b1-[0-9]{13}\\.jpg").matches(sent.path))
        assertEquals("https://made-up.supabase.co/storage/v1/object/public/covers/${sent.path.substringAfter("/covers/")}", address)
        assertEquals("image/jpeg", sent.request.body.contentType.toString())
        assertEquals(emptyList<Any>(), service.asked("/api/v1/books"))
    }

    private fun picture(name: String) =
        """{"name":"$name","id":"$ME","updated_at":"2026-12-01T10:00:00.000Z","created_at":"2026-12-01T10:00:00.000Z","last_accessed_at":"2026-12-01T10:00:00.000Z","metadata":{"size":3}}"""

    @Test fun `pictures of yours that no book shows go`() = runBlocking {
        val backend = signedIn()
        service.answer("POST /storage/v1/object/list/covers", "[${picture("b1-1.jpg")},${picture("b1-2.jpg")},${picture("b2-3.jpg")}]")
        service.answer("GET /rest/v1/user_books", """[{"cover_url":"https://made-up.supabase.co/storage/v1/object/public/covers/$ME/b1-2.jpg"},{"cover_url":null}]""")
        service.answer("DELETE /storage/v1/object/covers", "[]")
        backend.tidyCovers()
        assertEquals("eq.$ME", one("GET /rest/v1/user_books").param("user_id"))
        assertEquals("like.%/covers/$ME/%", one("GET /rest/v1/user_books").param("cover_url"))
        val gone = one("DELETE /storage/v1/object/covers").body
        assertTrue(gone, "$ME/b1-1.jpg" in gone && "$ME/b2-3.jpg" in gone && "b1-2.jpg" !in gone)
        val order = service.asked.map { it.path }.filter { "covers" in it || "user_books" in it }
        assertTrue("The files are read before what's used, so one picked meanwhile stays", "list" in order[0] && "user_books" in order[1])
    }

    @Test fun `with no pictures of yours nothing more is asked`() = runBlocking {
        val backend = signedIn()
        service.answer("POST /storage/v1/object/list/covers", "[]")
        backend.tidyCovers()
        assertEquals(emptyList<Any>(), service.asked("user_books"))
        service.answer("POST /storage/v1/object/list/covers", "[${picture("b1-2.jpg")}]")
        service.answer("GET /rest/v1/user_books", """[{"cover_url":"https://made-up.supabase.co/storage/v1/object/public/covers/$ME/b1-2.jpg"}]""")
        backend.tidyCovers()
        assertEquals(emptyList<Any>(), service.asked("DELETE"))
    }
}
