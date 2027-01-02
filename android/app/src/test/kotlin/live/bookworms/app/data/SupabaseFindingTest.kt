package live.bookworms.app.data

import java.time.Duration
import java.time.Instant
import java.time.LocalDate
import kotlinx.coroutines.flow.first
import kotlinx.coroutines.runBlocking
import kotlinx.coroutines.withTimeout
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.jsonObject
import kotlinx.serialization.json.jsonPrimitive
import live.bookworms.app.auth.TestKeys
import live.bookworms.rules.Author
import live.bookworms.rules.BookSeries
import live.bookworms.rules.ComicIssue
import live.bookworms.rules.ComicSeries
import live.bookworms.rules.Dismissal
import live.bookworms.rules.FoundBook
import live.bookworms.rules.Suggestion
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Assert.assertThrows
import org.junit.Assert.assertTrue
import org.junit.Assert.fail
import org.junit.Rule
import org.junit.Test
import org.junit.rules.TemporaryFolder
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner

/** What the app asks to find and add books, compared with what the iPhone app sends. */
@RunWith(RobolectricTestRunner::class)
class SupabaseFindingTest {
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

    private fun PretendService.Asked.json() = Json.parseToJsonElement(body).let { (it as? JsonArray)?.single() ?: it }

    private fun json(text: String) = Json.parseToJsonElement(text)

    private val piranesi = FoundBook("Piranesi", authors = listOf("Susanna Clarke"), pageCount = 272, openLibraryId = "OL20893680W")

    // Search

    @Test fun `books for some words, as the person signed in and in their languages`() = runBlocking {
        val backend = signedIn()
        service.answer(
            "/api/v1/books/search",
            """{"results":[{"title":"Piranesi","subtitle":null,"authors":["Susanna Clarke"],"coverUrl":"https://c/1.jpg","publishedYear":2020,"pageCount":272,
                "isbn13":"9781635575637","openLibraryId":"OL20893680W","googleBooksId":null,"shelf":"reading","knownReaders":2,"new":"thing"}]}""",
        )
        assertEquals(
            listOf(FoundBook("Piranesi", null, listOf("Susanna Clarke"), "https://c/1.jpg", 2020, 272, "9781635575637", "OL20893680W", shelf = "reading", knownReaders = 2)),
            backend.searchBooks(" piranesi "),
        )
        val asked = one("/api/v1/books/search")
        assertEquals("piranesi", asked.param("q"))
        assertNull(asked.param("suggest"))
        assertEquals("Bearer access-1", asked.bearer)
        assertEquals("de-DE, en-US", asked.request.headers["Accept-Language"])
    }

    @Test fun `the quick half of a search says so`() = runBlocking {
        val backend = signedIn()
        service.answer("/api/v1/books/search", """{"results":[]}""")
        assertEquals(emptyList<FoundBook>(), backend.searchBooks("piranesi", quick = true))
        assertEquals("1", one("/api/v1/books/search").param("suggest"))
    }

    @Test fun `a search that isn't answering is a failure, not nothing found`() = runBlocking {
        val backend = signedIn()
        service.answer("/api/v1/books/search", """{"error":"search_unavailable"}""", 503)
        val failed = failure { backend.searchBooks("piranesi") }
        assertEquals(503, failed.status)
        assertNull(failed.forReader)
        service.offline = true
        assertTrue(failure { backend.searchBooks("piranesi") }.isOffline)
    }

    @Test fun `one result this version can't read doesn't cost the others`() = runBlocking {
        val backend = signedIn()
        service.answer("/api/v1/books/search", """{"results":[{"subtitle":"no title"},{"title":"Piranesi"}]}""")
        assertEquals(listOf(FoundBook("Piranesi")), backend.searchBooks("piranesi"))
    }

    @Test fun `authors for some words`() = runBlocking {
        val backend = signedIn()
        service.answer("/api/v1/authors/search", """{"results":[{"name":"Susanna Clarke","openLibraryKey":"OL1A","years":"1959–","topWork":"Piranesi","photoUrl":null}]}""")
        assertEquals(listOf(Author("Susanna Clarke", "OL1A", "1959–", "Piranesi")), backend.searchAuthors("clarke"))
        assertEquals("clarke", one("/api/v1/authors/search").param("q"))
    }

    @Test fun `photos of authors, and nothing about one it doesn't answer about`() = runBlocking {
        val backend = signedIn()
        service.answer("/api/v1/authors/portraits", """{"portraits":{"Jane Austen":"https://a/j.jpg","Ines Duarte":null}}""")
        assertEquals(mapOf("Jane Austen" to "https://a/j.jpg", "Ines Duarte" to null), backend.authorPhotos(listOf("Jane Austen", "Ines Duarte", "Tom Hale")))
        assertEquals(listOf("Jane Austen", "Ines Duarte", "Tom Hale"), one("/api/v1/authors/portraits").request.url.parameters.getAll("name"))
    }

    @Test fun `comics for some words, the runs and the issue asked for`() = runBlocking {
        val backend = signedIn()
        service.answer(
            "/api/v1/comics/search",
            """{"series":[{"metronSeriesId":"33","name":"Saga (2012)","publisher":"Image","yearBegan":2012,"yearEnd":null,"issueCount":66,"kind":"issue","seriesType":"Ongoing"}],
                "issues":[{"metronId":"7","metronSeriesId":"33","seriesName":"Saga (2012)","number":"12","position":12,"title":"Saga (2012) #12","coverUrl":null,"publishedYear":2013,"storeDate":"2013-04-10","kind":"issue"}]}""",
        )
        val found = backend.searchComics("saga 12")
        assertEquals(listOf(ComicSeries("33", "Saga (2012)", "Image", 2012, null, 66, "issue", "Ongoing")), found.series)
        assertEquals(listOf(SAGA_12), found.issues)
        assertEquals("saga 12", one("/api/v1/comics/search").param("q"))
    }

    @Test fun `the website's own sentence about a search reaches the reader`() = runBlocking {
        val backend = signedIn()
        service.answer("/api/v1/comics/search", """{"error":"Comic search is busy. Try again in a minute."}""", 503)
        assertEquals("Comic search is busy. Try again in a minute.", failure { backend.searchComics("saga") }.forReader)
    }

    @Test fun `series of books for some words`() = runBlocking {
        val backend = signedIn()
        service.answer(
            "/api/v1/series/search",
            """{"results":[{"key":"dune","name":"Dune","author":"Frank Herbert","count":6,"books":[{"title":"Dune","authors":["Frank Herbert"],"coverUrl":"https://c/1.jpg"}],"new":1},
                {"key":"emma","name":"Emma","author":null,"count":2,"books":[]}]}""",
        )
        assertEquals(
            listOf(BookSeries("dune", "Dune", "Frank Herbert", 6, listOf(BookSeries.Cover("Dune", listOf("Frank Herbert"), "https://c/1.jpg"))), BookSeries("emma", "Emma", count = 2)),
            backend.searchSeries(" dune "),
        )
        assertEquals("dune", one("/api/v1/series/search").param("q"))
        service.answer("/api/v1/series/search", """{"error":"rate_limited"}""", 429)
        assertEquals(429, failure { backend.searchSeries("dune") }.status)
    }

    @Test fun `a series' books, by its name and author`() = runBlocking {
        val backend = signedIn()
        service.answer(
            "/api/v1/series/books",
            """{"name":"Dune","author":"Frank Herbert","books":[{"title":"Dune","authors":["Frank Herbert"],"seriesName":"Dune","seriesPosition":1,"bookId":"b1","shelf":"finished"}]}""",
        )
        assertEquals(
            SeriesAnswer("Frank Herbert", listOf(FoundBook("Dune", authors = listOf("Frank Herbert"), seriesName = "Dune", seriesPosition = 1.0, bookId = "b1", shelf = "finished"))),
            backend.seriesBooks("Dune", "Frank Herbert"),
        )
        assertEquals(listOf("Dune", "Frank Herbert"), one("/api/v1/series/books").let { listOf(it.param("name"), it.param("author")) })
        backend.seriesBooks("Dune", null)
        assertNull(service.asked("/api/v1/series/books").last().param("author"))
        service.answer("/api/v1/series/books", """{"error":"search_unavailable"}""", 503)
        assertEquals(503, failure { backend.seriesBooks("Dune", null) }.status)
    }

    // Authors

    @Test fun `an author's page`() = runBlocking {
        val backend = signedIn()
        service.answer(
            "/api/v1/authors/books",
            """{"author":{"name":"Susanna Clarke","openLibraryKey":"OL1A","years":"1959–","topWork":"Piranesi","photoUrl":"https://p/1.jpg"},"bio":"Writes.",
                "books":[{"title":"Piranesi","authors":["Susanna Clarke"],"bookId":"b1","seriesName":"House","seriesPosition":1}],
                "friends":{"people":[{"id":"u2","display_name":"Maya","avatar_url":null,"username":"maya"}],"line":"Maya read Susanna Clarke."},"favorite":true}""",
        )
        val page = backend.authorPage("Susanna Clarke", "OL1A")
        assertEquals("1959–", page.author?.years)
        assertEquals("Writes.", page.bio)
        assertEquals("b1", page.books.single().bookId)
        assertEquals(1.0, page.books.single().seriesPosition)
        assertEquals(AuthorAnswer.Friends(listOf(AuthorAnswer.Friend("u2", "Maya")), "Maya read Susanna Clarke."), page.friends)
        assertEquals(true, page.favorite)
        val asked = one("/api/v1/authors/books")
        assertEquals(listOf("Susanna Clarke", "1", "OL1A"), listOf(asked.param("name"), asked.param("all"), asked.param("key")))
    }

    @Test fun `an author known only by name`() = runBlocking {
        val backend = signedIn()
        service.answer("/api/v1/authors/books", """{"author":null,"bio":null,"books":[],"friends":null,"favorite":false}""")
        assertEquals(AuthorAnswer(favorite = false), backend.authorPage("Nobody Known", null))
        assertNull(one("/api/v1/authors/books").param("key"))
    }

    @Test fun `a favorite author, and the list that's full`() = runBlocking {
        val backend = signedIn()
        service.answer("/api/v1/authors/favorite", """{"favorite":true}""")
        backend.setFavoriteAuthor("Susanna Clarke", true)
        assertEquals(json("""{"name":"Susanna Clarke","favorite":true}"""), one("/api/v1/authors/favorite").json())
        service.answer("/api/v1/authors/favorite", """{"error":"You have five favorites already."}""", 409)
        assertEquals("You have five favorites already.", failure { backend.setFavoriteAuthor("Susanna Clarke", true) }.forReader)
    }

    // Adding

    @Test fun `a book found in a catalog gets its place in ours, with what's known of it`() = runBlocking {
        val backend = signedIn()
        service.answer("rpc/upsert_book", "\"b1\"")
        assertEquals("b1", backend.addToCatalog(piranesi.copy(shelf = "reading", knownReaders = 3, publishedYear = 2020)))
        assertEquals(
            json("""{"p_title":"Piranesi","p_authors":["Susanna Clarke"],"p_published_year":2020,"p_page_count":272,"p_open_library_id":"OL20893680W"}"""),
            one("rpc/upsert_book").json(),
        )
    }

    @Test fun `putting a book in your library, once`() = runBlocking {
        val backend = signedIn()
        service.answer("POST /rest/v1/user_books", """[{"id":"c1"}]""", 201)
        assertEquals("c1", backend.shelve("b1", "want_to_read", 272))
        val asked = one("POST /rest/v1/user_books")
        assertEquals("user_id,book_id", asked.param("on_conflict"))
        assertTrue("ignore-duplicates" in asked.request.headers["Prefer"].orEmpty())
        assertEquals(json("""{"book_id":"b1","status":"want_to_read","total_pages":272}"""), asked.json())
        // Already there: nothing comes back.
        service.answer("POST /rest/v1/user_books", "[]")
        assertNull(backend.shelve("b1", "want_to_read", null))
        assertEquals(json("""{"book_id":"b1","status":"want_to_read","total_pages":null}"""), service.asked("POST /rest/v1/user_books").last().json())
    }

    @Test fun `a book added as read is finished today`() = runBlocking {
        val backend = signedIn()
        service.answer("POST /rest/v1/user_books", """[{"id":"c1"}]""", 201)
        backend.shelve("b1", "finished", 272)
        assertEquals(
            json("""{"book_id":"b1","status":"finished","total_pages":272,"progress_percent":100,"finished_on":"${LocalDate.now()}"}"""),
            one("POST /rest/v1/user_books").json(),
        )
    }

    @Test fun `covers nobody looked at are mended a batch at a time, and never on and on`() = runBlocking {
        val backend = signedIn()
        service.answer("/api/v1/books/refresh-covers", """{"checked":4,"updated":3,"batch":25,"more":false}""")
        assertEquals(3, backend.refreshCovers())
        assertEquals(1, service.asked("/api/v1/books/refresh-covers").size)
        service.answer("/api/v1/books/refresh-covers", """{"checked":25,"updated":2,"batch":25,"more":true}""")
        assertEquals(24, backend.refreshCovers())
        assertEquals(13, service.asked("/api/v1/books/refresh-covers").size)
    }

    // Discover

    @Test fun `Discover's rows, narrowed or quick`() = runBlocking {
        val backend = signedIn()
        service.answer(
            "/api/v1/discover",
            """{"rows":[{"id":"friends","title":"From your people","note":"Loved by friends","items":[{"key":"ol:OL1W","bookId":null,"candidate":{"title":"Piranesi","authors":["Susanna Clarke"]},
                "reason":"Maya rated it 4.5★","people":[{"username":"maya"}],"rating":{"average":4.2,"count":1203,"source":"Open Library"},"pages":272,"moods":["dark"],"genres":["fantasy"],"social":null,"onShelf":false}]}]}""",
        )
        val row = backend.discover(genre = "fantasy", length = "short").single()
        assertEquals("From your people", row.title)
        assertEquals("4.2★ · 272 pages", row.items.single().meta)
        val asked = one("/api/v1/discover")
        assertEquals(listOf(null, "fantasy", "short"), listOf(asked.param("quick"), asked.param("genre"), asked.param("length")))
        backend.discover(quick = true)
        assertEquals(listOf("1", null, null), service.asked("/api/v1/discover").last().let { listOf(it.param("quick"), it.param("genre"), it.param("length")) })
    }

    @Test fun `more like a book, by its first three authors`() = runBlocking {
        val backend = signedIn()
        service.answer("/api/v1/discover/more", """{"rows":[]}""")
        backend.moreLike(MoreLike("Good Omens", listOf("A", "B", "C", "D"), bookId = "b1", openLibraryId = "OL1W"))
        val asked = one("/api/v1/discover/more")
        assertEquals(listOf("A", "B", "C"), asked.request.url.parameters.getAll("author"))
        assertEquals(listOf("Good Omens", "b1", "OL1W"), listOf(asked.param("title"), asked.param("book"), asked.param("ol")))
    }

    @Test fun `a suggestion that's not for you`() = runBlocking {
        val backend = signedIn()
        service.answer("POST /rest/v1/discovery_dismissals", "", 201)
        val item = Suggestion("ol:OL1W", candidate = piranesi, genres = listOf("fantasy", "made-up", "mystery"))
        backend.dismiss(item, Dismissal.TooLong)
        val asked = one("POST /rest/v1/discovery_dismissals")
        assertEquals("user_id,item_key", asked.param("on_conflict"))
        assertTrue("merge-duplicates" in asked.request.headers["Prefer"].orEmpty())
        assertEquals(
            json("""{"item_key":"ol:OL1W","title":"Piranesi","authors":["Susanna Clarke"],"until":null,"reason":"length","genres":["fantasy","mystery"],"pages":272}"""),
            asked.json(),
        )
        // Only "Too long" says how long, and only "Not now" ends.
        backend.dismiss(item, Dismissal.NotNow)
        val later = service.asked("POST /rest/v1/discovery_dismissals").last().json().jsonObject
        assertEquals("null", later["pages"].toString())
        val days = Duration.between(Instant.now(), Instant.parse(later["until"]!!.jsonPrimitive.content)).toHours()
        assertTrue("$days hours", days in 719..720)
    }

    @Test fun `a suggestion comes back after Undo`() = runBlocking {
        val backend = signedIn()
        service.answer("DELETE /rest/v1/discovery_dismissals", "", 204)
        backend.bringBack("ol:OL1W")
        assertEquals("eq.ol:OL1W", one("DELETE /rest/v1/discovery_dismissals").param("item_key"))
    }

    @Test fun `your taste, and before you gave any`() = runBlocking {
        val backend = signedIn()
        service.answer("GET /rest/v1/reader_tastes", """[{"genres":["fantasy"],"avoid_genres":["horror"],"max_pages":450,"loved":[{"title":"Piranesi","authors":["Susanna Clarke"],"pageCount":272}]}]""")
        assertEquals(Taste(listOf("fantasy"), listOf("horror"), 450, listOf(FoundBook("Piranesi", authors = listOf("Susanna Clarke"), pageCount = 272))), backend.taste())
        assertEquals("eq.$ME", one("GET /rest/v1/reader_tastes").param("user_id"))
        service.answer("GET /rest/v1/reader_tastes", "[]")
        assertEquals(Taste(), backend.taste())
    }

    @Test fun `saving your taste keeps every answer, the empty ones too`() = runBlocking {
        val backend = signedIn()
        service.answer("POST /rest/v1/reader_tastes", "", 201)
        backend.saveTaste(Taste(listOf("fantasy"), loved = listOf(FoundBook("Beowulf"), piranesi.copy(shelf = "finished"))))
        assertEquals("user_id", one("POST /rest/v1/reader_tastes").param("on_conflict"))
        assertEquals(
            json(
                """{"genres":["fantasy"],"avoid_genres":[],"max_pages":null,"loved":[{"title":"Beowulf","authors":[]},
                    {"title":"Piranesi","authors":["Susanna Clarke"],"pageCount":272,"openLibraryId":"OL20893680W"}]}""",
            ),
            one("POST /rest/v1/reader_tastes").json(),
        )
    }

    // Awards

    @Test fun `the awards, and one award's decade`() = runBlocking {
        val backend = signedIn()
        service.answer(
            "/api/v1/awards?",
            """{"awards":[{"slug":"pulitzer","name":"Pulitzer Prize","about":"American letters.","group":"Fiction and nonfiction","latest":{"year":2026,"item":{"key":"k","candidate":{"title":"Winner"},"reason":""}},"read":12,"total":98},
                {"slug":"hugo","name":"Hugo Award","about":"","group":"Fantasy","latest":null,"read":0,"total":70}]}""",
        )
        val all = backend.awards()
        assertEquals(listOf("pulitzer", "hugo"), all.map { it.slug })
        assertEquals("Winner", all[0].latest?.item?.candidate?.title)
        service.answer(
            "/api/v1/awards/pulitzer",
            """{"name":"Pulitzer Prize","about":"A","site":"https://www.pulitzer.org","category":"fiction","decade":2020,"categories":[{"slug":"fiction","name":"Fiction"}],"decades":[2020,2010],"read":1,"total":9,
                "rows":[{"id":"y2026","title":"2026","note":null,"items":[{"key":"k","candidate":{"title":"Winner"},"reason":"","whole":true,"shelf":"finished","runnerUp":true}]}]}""",
        )
        val page = backend.award("pulitzer", category = "fiction", winners = true, decade = 2020)
        assertEquals(listOf(2020, 2010), page.decades)
        assertEquals("Fiction", page.categories.single().name)
        assertTrue(page.rows.single().items.single().run { whole && runnerUp && shelf == "finished" })
        val asked = one("/api/v1/awards/pulitzer")
        assertEquals(listOf("winners", "fiction", "2020"), listOf(asked.param("view"), asked.param("category"), asked.param("decade")))
        backend.award("pulitzer")
        assertEquals(listOf("years", null, null), service.asked("/api/v1/awards/pulitzer").last().let { listOf(it.param("view"), it.param("category"), it.param("decade")) })
    }

    // Where to get a copy

    @Test fun `where to get a copy, and a book with nowhere to say`() = runBlocking {
        val backend = signedIn()
        service.answer(
            "/api/v1/books/b1/copies",
            """{"card":{"note":{"tone":"good","text":"Free."},"foldPurchases":true,"free":{"id":1},"groups":[{"key":"free","title":"Free","purchase":false,"links":[{"id":"g","name":"Gutenberg","monogram":"G","detail":"","url":"https://g","tagLabel":"Free","tagTone":"good"}]}]}}""",
        )
        val card = backend.copies("b1")
        assertEquals("Gutenberg", card?.groups?.single()?.links?.single()?.name)
        // Not the iPhone's store: no referral codes, and no file through the iPhone's catalog.
        assertNull(one("/api/v1/books/b1/copies").param("storefront"))
        assertNull(one("/api/v1/books/b1/copies").param("downloads"))
        assertNull(one("/api/v1/books/b1/copies").param("print"))
        service.answer("/api/v1/books/b1/copies", """{"card":null}""")
        assertNull(backend.copies("b1"))
    }

    @Test fun `the print book is asked for with the US store's code, and never an ebook's file`() = runBlocking {
        val backend = signedIn()
        service.answer(
            "/api/v1/books/b1/copies",
            """{"card":{"groups":[{"key":"print","title":"Print book","purchase":true,"note":null,"footnote":"You buy from the store.","links":[{"id":"bookshop","name":"Bookshop.org","monogram":"B","detail":"Supports local bookshops","url":"https://bookshop.org/book/9781635577808","tag":"print","tagLabel":"Buy","tagTone":"plain","allowedEverywhere":false}]}]}}""",
        )
        assertEquals("You buy from the store.", backend.copies("b1", print = true)?.groups?.single()?.footnote)
        assertEquals(listOf("1", "USA", null), one("/api/v1/books/b1/copies").let { listOf(it.param("print"), it.param("storefront"), it.param("downloads")) })
    }

    @Test fun `a friend's book is given as the printed one, and one that isn't on their list isn't`() = runBlocking {
        val backend = signedIn()
        val path = "/api/v1/books/b1/gift"
        service.answer(
            path,
            """{"gift":{"choices":[{"id":"bookshop","kind":"Print book","store":"Bookshop.org","monogram":"B","detail":"Your message is printed on the packing slip","url":"https://bookshop.org/book/9781635577808","referral":false}],"footnote":"Ana isn't told you looked. You buy from the store."},"friend":{"username":"ana_reads","first_name":"Ana"},"book":{"id":"b1"}}""",
        )
        val gift = backend.gift("b1", "ana_reads")
        assertEquals("Print book · Bookshop.org", gift?.choices?.single()?.title)
        assertEquals("Ana isn't told you looked. You buy from the store.", gift?.footnote)
        assertEquals(listOf("ana_reads", "1", "USA"), one(path).let { listOf(it.param("to"), it.param("print"), it.param("storefront")) })
        service.answer(path, """{"error":"That book isn't on a friend's list."}""", 404)
        assertNull(backend.gift("b1", "ana_reads"))
        service.answer(path, """{"error":"Try again in a moment."}""", 503)
        assertEquals(503, assertThrows(BackendError::class.java) { runBlocking { backend.gift("b1", "ana_reads") } }.status)
    }

    // Help me pick

    private val vote = """{"code":"abc123","name":"Sam","closes_at":"2027-01-01T12:00:00+00:00","closed":false,"mine":true,"voted_for":null,"total":3,
        "books":[{"id":"b1","title":"Piranesi","authors":["Susanna Clarke"],"cover_url":"https://c/1.jpg","votes":2},{"id":"b2","title":"Beowulf","authors":[],"votes":1}]}"""

    @Test fun `your latest vote, or none`() = runBlocking {
        val backend = signedIn()
        service.answer("rpc/my_pick_vote", vote)
        val mine = backend.pickVote()
        assertEquals("abc123", mine?.code)
        assertEquals(listOf(2, 1), mine?.books?.map { it.votes })
        assertEquals(Instant.parse("2027-01-01T12:00:00Z"), mine?.closes)
        service.answer("rpc/my_pick_vote", "null")
        assertNull(backend.pickVote())
    }

    @Test fun `asking friends, ending it and deleting it`() = runBlocking {
        val backend = signedIn()
        service.answer("rpc/start_pick_vote", vote)
        assertEquals("abc123", backend.startPickVote(listOf("b1", "b2"), 72).code)
        assertEquals(json("""{"p_books":["b1","b2"],"p_hours":72}"""), one("rpc/start_pick_vote").json())
        service.answer("rpc/close_pick_vote", "", 204)
        backend.closePickVote("abc123")
        assertEquals(json("""{"p_code":"abc123"}"""), one("rpc/close_pick_vote").json())
        service.answer("rpc/delete_pick_vote", "", 204)
        backend.deletePickVote("abc123")
        assertEquals(json("""{"p_code":"abc123"}"""), one("rpc/delete_pick_vote").json())
    }

    @Test fun `the database's refusals of a vote, in words`() = runBlocking {
        val backend = signedIn()
        service.answer("rpc/start_pick_vote", """{"code":"P0001","message":"pick_vote_rate_limit"}""", 400)
        assertEquals("That's a lot of votes for one day. Try again tomorrow.", failure { backend.startPickVote(listOf("b1", "b2"), 72) }.forReader)
        service.answer("rpc/start_pick_vote", """{"code":"P0001","message":"something else"}""", 400)
        assertNull(failure { backend.startPickVote(listOf("b1", "b2"), 72) }.forReader)
    }

    // Comics

    @Test fun `adding an issue sends what the website asks for, and nothing more`() = runBlocking {
        val backend = signedIn()
        service.answer("/api/v1/comics/add", """{"bookId":"b9","pageCount":32,"collects":{"label":"#1-3","total":3,"read":2,"gcdId":null}}""")
        assertEquals(AddedComic("b9", 32, Collects("#1-3", 3, 2)), backend.addComic(SAGA_12))
        assertEquals(
            json("""{"metronId":"7","metronSeriesId":"33","seriesName":"Saga (2012)","number":"12","position":12.0,"title":"Saga (2012) #12","coverUrl":null,"publishedYear":2013,"kind":"issue"}"""),
            one("/api/v1/comics/add").json(),
        )
        service.answer("/api/v1/comics/add", """{"bookId":"b9","pageCount":null,"collects":null}""")
        assertEquals(AddedComic("b9"), backend.addComic(SAGA_12))
    }

    @Test fun `a run's issues, a page at a time`() = runBlocking {
        val backend = signedIn()
        service.answer(
            "/api/v1/comics/series/33",
            """{"issues":[{"metronId":"7","metronSeriesId":"33","seriesName":"Saga (2012)","number":"12","position":12,"title":"Saga (2012) #12","publishedYear":2013,"storeDate":"2013-04-10","kind":"issue"}],"hasMore":true,"inTrades":{"7":"Saga Vol. 2"}}""",
        )
        val page = backend.comicIssues(ComicSeries("33", "Saga (2012)", kind = "issue"), 2)
        assertEquals(listOf(SAGA_12), page.issues)
        assertTrue(page.hasMore)
        assertEquals(mapOf("7" to "Saga Vol. 2"), page.inTrades)
        val asked = one("/api/v1/comics/series/33")
        assertEquals(listOf("Saga (2012)", "issue", "2"), listOf(asked.param("name"), asked.param("kind"), asked.param("page")))
    }

    @Test fun `catching up on a run, or adding all of it`() = runBlocking {
        val backend = signedIn()
        service.answer("/api/v1/comics/catch-up", """{"marked":11,"issues":12}""")
        val saga = ComicSeries("33", "Saga (2012)", kind = "issue")
        assertEquals(11, backend.addSeries(saga, "finished", through = 12.0, finishedOn = "2026-12-01"))
        assertEquals(
            json("""{"metronSeriesId":"33","seriesName":"Saga (2012)","kind":"issue","status":"finished","through":12.0,"finishedOn":"2026-12-01"}"""),
            one("/api/v1/comics/catch-up").json(),
        )
        backend.addSeries(saga, "want_to_read")
        assertEquals(json("""{"metronSeriesId":"33","seriesName":"Saga (2012)","kind":"issue","status":"want_to_read"}"""), service.asked("/api/v1/comics/catch-up").last().json())
    }

    // Bringing a library in

    @Test fun `reading an export sends the file as it is`() = runBlocking {
        val backend = signedIn()
        service.answer(
            "/api/v1/imports/parse",
            """{"source":"goodreads","rows":[{"title":"Piranesi","status":"finished","odd":{"a":1}},{"title":"Beowulf","status":"want_to_read"}],"skipped":1,
                "summary":{"total":2,"finished":1,"reading":0,"wantToRead":1,"didNotFinish":0,"reviews":1,"shelves":2}}""",
        )
        val file = byteArrayOf(80, 75, 3, 4, -1, 0, 10)
        val read = backend.readExport("goodreads_library_export.csv", file)
        assertEquals(ImportSource.Goodreads, read.source)
        assertEquals(ReadExport.Summary(2, 1, 0, 1, 0, 1, 2), read.summary)
        assertEquals(1, read.skipped)
        assertEquals(2, read.sent(wantToRead = true).size)
        assertEquals(json("""{"title":"Piranesi","status":"finished","odd":{"a":1}}"""), read.sent(wantToRead = false).single())
        val asked = one("/api/v1/imports/parse")
        assertEquals(file.toString(Charsets.ISO_8859_1), asked.body)
        assertEquals("application/octet-stream", asked.request.body.contentType.toString())
        assertEquals(listOf("all", "1", "goodreads_library_export.csv"), listOf(asked.param("sources"), asked.param("audible"), asked.param("name")))
    }

    @Test fun `a file that isn't an export says so in the website's words`() = runBlocking {
        val backend = signedIn()
        service.answer("/api/v1/imports/parse", """{"error":"That doesn't look like an export."}""", 422)
        assertEquals("That doesn't look like an export.", failure { backend.readExport("notes.txt", ByteArray(3)) }.forReader)
    }

    @Test fun `an export from somewhere this version doesn't know can't be read`() = runBlocking {
        val backend = signedIn()
        service.answer("/api/v1/imports/parse", """{"source":"newplace","rows":[],"skipped":0,"summary":{"total":0,"finished":0,"reading":0,"wantToRead":0,"didNotFinish":0,"reviews":0,"shelves":0}}""")
        assertEquals("unreadable", failure { backend.readExport("a.csv", ByteArray(3)) }.code)
    }

    @Test fun `an import from start to finish, and undone`() = runBlocking {
        val backend = signedIn()
        service.answer("POST /api/v1/imports?", """{"id":"i1"}""")
        assertEquals("i1", backend.startImport(ImportSource.StoryGraph, "a.csv", 2))
        assertEquals(json("""{"source":"storygraph","fileName":"a.csv","total":2}"""), one("POST /api/v1/imports?").json())
        service.answer("/api/v1/imports/i1/rows", """{"added":1,"merged":0,"unsure":1,"failed":0}""")
        val rows = listOf(json("""{"title":"Piranesi","odd":[1]}""").jsonObject)
        assertEquals(ImportCount(added = 1, unsure = 1), backend.importRows("i1", rows, wantToRead = true, reviews = false))
        assertEquals(json("""{"rows":[{"title":"Piranesi","odd":[1]}],"options":{"wantToRead":true,"reviews":false}}"""), one("/api/v1/imports/i1/rows").json())
        service.answer("/api/v1/imports/i1/finish", """{"ok":true}""")
        backend.finishImport("i1")
        assertEquals("{}", one("/api/v1/imports/i1/finish").body)
        service.answer("/api/v1/imports/i1/undo", """{"ok":true}""")
        backend.undoImport("i1")
        assertEquals("{}", one("/api/v1/imports/i1/undo").body)
    }

    @Test fun `earlier imports, and matches to look at`() = runBlocking {
        val backend = signedIn()
        service.answer(
            "GET /api/v1/imports?",
            """{"imports":[{"id":"i1","source":"goodreads","file_name":"a.csv","added":10,"merged":2,"created_at":"2026-12-01T10:00:00Z","undone_at":null}],
                "checks":[{"id":"c1","import_original":{"title":"Piranesi (Hardcover)","authors":["S. Clarke"]},"book":{"id":"b1","title":"Piranesi","authors":["Susanna Clarke"],"cover_url":"https://c/1.jpg","published_year":2020}},
                          {"id":"c2","import_original":null,"book":{"id":"b2","title":"Beowulf","authors":[],"cover_url":null,"published_year":null}}]}""",
        )
        val overview = backend.imports()
        assertEquals(ImportRecord("i1", "goodreads", "a.csv", 10, 2, "2026-12-01T10:00:00Z"), overview.imports.single())
        assertEquals("Goodreads", overview.imports.single().sourceLabel)
        assertEquals("Piranesi (Hardcover)", overview.checks[0].original?.title)
        assertEquals(2020, overview.checks[0].book.publishedYear)
        assertNull(overview.checks[1].original)
        service.answer("/api/v1/imports/checks/", """{"ok":true}""")
        backend.resolveCheck("c1", keep = true)
        backend.resolveCheck("c2", keep = false)
        assertEquals(json("""{"action":"confirm"}"""), one("/api/v1/imports/checks/c1").json())
        assertEquals(json("""{"action":"original"}"""), one("/api/v1/imports/checks/c2").json())
    }

    private companion object {
        val SAGA_12 = ComicIssue("7", "33", "Saga (2012)", "12", 12.0, "Saga (2012) #12", null, 2013, "2013-04-10", "issue")
    }
}
