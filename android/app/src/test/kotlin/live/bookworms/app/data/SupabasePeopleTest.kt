package live.bookworms.app.data

import java.time.Instant
import java.time.ZoneId
import kotlinx.coroutines.flow.first
import kotlinx.coroutines.runBlocking
import kotlinx.coroutines.withTimeout
import kotlinx.serialization.encodeToString
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.jsonPrimitive
import live.bookworms.app.auth.TestKeys
import live.bookworms.rules.Bookplate
import live.bookworms.rules.FriendBook
import live.bookworms.rules.GivenCheer
import live.bookworms.rules.GroupBy
import live.bookworms.rules.Keepsake
import live.bookworms.rules.PageStatus
import live.bookworms.rules.PageTheme
import live.bookworms.rules.Person
import live.bookworms.rules.PlateFrame
import live.bookworms.rules.PlateInk
import live.bookworms.rules.PlateMotif
import live.bookworms.rules.ProfileBookcase
import live.bookworms.rules.ProfileSpace
import live.bookworms.rules.PublicPage
import live.bookworms.rules.Reads
import live.bookworms.rules.ReportReason
import live.bookworms.rules.ShelfBack
import live.bookworms.rules.ShelfEdge
import live.bookworms.rules.ShelfLook
import live.bookworms.rules.ShelfStyle
import live.bookworms.rules.SpaceBook
import live.bookworms.rules.SuggestionReason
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

/** What the app asks and saves about other readers, compared with what the iPhone app sends. */
@RunWith(RobolectricTestRunner::class)
class SupabasePeopleTest {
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
    private fun sent(part: String) = json(one(part).body).let { (it as? JsonArray)?.single() ?: it }

    private fun who(id: String) = """{"id":"$id","username":"${id}_reads","display_name":"${id.replaceFirstChar(Char::uppercase)}","avatar_url":null}"""
    private fun person(id: String) = Person(id, "${id}_reads", id.replaceFirstChar(Char::uppercase))

    @Test fun `friends, who asked you and whom you asked, without anyone a block hides`() = runBlocking {
        val backend = signedIn()
        fun row(id: String, from: String, to: String, status: String, hidden: Boolean = false) =
            """{"id":"$id","requester_id":"$from","addressee_id":"$to","status":"$status","created_at":"2026-12-01T10:00:00+00:00","requester":${if (from != ME && hidden) "null" else who(from)},"addressee":${if (to != ME && hidden) "null" else who(to)}}"""
        service.answer(
            "/rest/v1/friendships",
            listOf(row("f1", ME, "ana", "accepted"), row("f2", "leo", ME, "accepted"), row("f3", "ines", ME, "pending"), row("f4", ME, "tom", "pending"), row("f5", "zed", ME, "pending", hidden = true)).toString(),
        )
        assertEquals(
            Friendships(listOf(Friendship("f1", person("ana")), Friendship("f2", person("leo"))), listOf(Friendship("f3", person("ines"))), listOf(Friendship("f4", person("tom")))),
            backend.friendships(),
        )
        assertEquals("created_at.desc", one("/rest/v1/friendships").param("order")?.substringBefore(".nulls"))
    }

    @Test fun `whom you blocked, which only you are told`() = runBlocking {
        val backend = signedIn()
        service.answer("rpc/my_blocks", """[{"id":"zed","username":"zed_reads","display_name":"Zed","avatar_url":null,"blocked_at":"2026-12-01T10:00:00+00:00"}]""")
        assertEquals(listOf(person("zed")), backend.blockedPeople())
    }

    @Test fun `suggestions, without a reason from a later version`() = runBlocking {
        val backend = signedIn()
        fun row(id: String, reason: String, club: String?, mutual: Int) = """{"id":"$id","username":"${id}_reads","display_name":"${id.replaceFirstChar(Char::uppercase)}","avatar_url":null,"reason":"$reason","club_name":${club?.let { "\"$it\"" }},"mutual_friends":$mutual}"""
        service.answer("rpc/friend_suggestions", listOf(row("ana", "club", "Tidewater", 0), row("leo", "same_street", null, 0), row("tom", "mutual", null, 2)).toString())
        assertEquals(listOf(SuggestedFriend(person("ana"), SuggestionReason.Club, "Tidewater"), SuggestedFriend(person("tom"), SuggestionReason.Mutual, mutual = 2)), backend.suggestedFriends())
        assertEquals(json("""{"p_limit":8}"""), json(one("rpc/friend_suggestions").body))
    }

    @Test fun `finds people by name or username, with nothing in the words that means something to the database`() = runBlocking {
        val backend = signedIn()
        service.answer("/rest/v1/profiles", "[${who("ana")}]")
        assertEquals(listOf(person("ana")), backend.findPeople(""" @Ana, "Reyes")%* """))
        val asked = one("/rest/v1/profiles")
        assertEquals("(username.ilike.ana_reyes%,display_name.ilike.%ana reyes%)", asked.param("or"))
        assertEquals("neq.$ME", asked.param("id"))
        assertEquals("not.is.null", asked.param("onboarded_at"))
        assertEquals("10", asked.param("limit"))
    }

    @Test fun `asks nothing for one letter`() = runBlocking {
        val backend = signedIn()
        assertEquals(emptyList<Person>(), backend.findPeople(" @a! "))
        assertTrue(service.asked("/rest/v1/profiles").isEmpty())
    }

    @Test fun `who reads now, without anyone or any book you may not see`() = runBlocking {
        val backend = signedIn()
        fun row(user: String?, book: String?, via: String?) =
            """{"started_at":"2026-12-31T11:40:00+00:00","updated_at":"2026-12-31T11:58:00+00:00","via":${via?.let { "\"$it\"" }},"user":${user?.let(::who)},"book":${book?.let { """{"id":"b1","title":"$it","authors":["Jane Austen","Another"],"cover_url":"https://covers.example/e.jpg"}""" }}}"""
        service.answer("/rest/v1/reading_presence", listOf(row("ana", "Emma", null), row("leo", "Emma", "log"), row(null, "Emma", null), row("tom", null, null)).toString())
        val emma = FriendBook("b1", "Emma", "Jane Austen", "https://covers.example/e.jpg")
        assertEquals(
            listOf("ana" to false, "leo" to true).map { (id, log) -> ReadingNow(person(id), emma, "2026-12-31T11:40:00+00:00", "2026-12-31T11:58:00+00:00", log) },
            backend.readingNow(listOf("ana", "leo", "tom")),
        )
        val asked = one("/rest/v1/reading_presence")
        assertEquals("in.(ana,leo,tom)", asked.param("user_id")?.replace("\"", ""))
        val since = Instant.parse(asked.param("updated_at")!!.removePrefix("gte."))
        assertTrue("$since", java.time.Duration.between(since, Instant.now()).toMinutes() in 14..15)
        assertEquals(2, backend.readingNow(null).size)
        val everybody = service.asked("/rest/v1/reading_presence").last()
        assertEquals("neq.$ME", everybody.param("user_id"))
    }

    @Test fun `the places friends logged`() = runBlocking {
        val backend = signedIn()
        service.answer(
            "/rest/v1/progress_events",
            """[{"id":7,"percent":62.5,"format":"ebook","created_at":"2026-12-31T10:00:00+00:00","user":${who("ana")},"book":{"id":"b1","title":"Emma","authors":[],"cover_url":null},"cheers":[{"emoji":"clap","from_user":"leo"}]},
                {"id":6,"percent":20,"format":"ebook","created_at":"2026-12-31T09:00:00+00:00","user":${who("ana")},"book":null,"cheers":[]}]""",
        )
        assertEquals(listOf(FriendLog("ana", FriendBook("b1", "Emma"), 62.5, "2026-12-31T10:00:00+00:00", 7, listOf(GivenCheer("clap", "leo")))), backend.friendLogs(listOf("ana")))
        val asked = one("/rest/v1/progress_events")
        assertEquals("300", asked.param("limit"))
        assertEquals("created_at.desc", asked.param("order")?.substringBefore(".nulls"))
    }

    @Test fun `when friends were last around`() = runBlocking {
        val backend = signedIn()
        service.answer("/rest/v1/user_last_active", """[{"user_id":"ana","active_at":"2026-12-31T10:00:00+00:00"}]""")
        assertEquals(mapOf("ana" to "2026-12-31T10:00:00+00:00"), backend.lastActive(listOf("ana", "leo")))
    }

    @Test fun `asks nothing about friends when there are none`() = runBlocking {
        val backend = signedIn()
        assertTrue(backend.readingNow(emptyList()).isEmpty() && backend.friendLogs(emptyList()).isEmpty() && backend.lastActive(emptyList()).isEmpty())
        assertTrue(service.asked("/rest/v1/").isEmpty())
    }

    @Test fun `somebody's page, with what they let you do and the clubs you share`() = runBlocking {
        val backend = signedIn()
        service.answer("/rest/v1/profiles", """[{"id":"ana","username":"ana_reads","display_name":"Ana","avatar_url":null,"bio":"Mostly sea stories.","favorite_genres":["fantasy"],"bookplate":{"frame":"round","ink":"navy","motif":"cat"}}]""")
        service.answer("rpc/profile_access", """[{"can_see_shelf":false,"accepts_friend_requests":true}]""")
        service.answer(
            "/rest/v1/club_memberships",
            """[{"user_id":"$ME","club":{"id":"c1","name":"Tidewater"}},{"user_id":"ana","club":{"id":"c1","name":"Tidewater"}},{"user_id":"ana","club":{"id":"c2","name":"Night Owls"}},{"user_id":"$ME","club":{"id":"c3","name":"Mine"}}]""",
        )
        service.answer("rpc/profile_space", """{"status":{"text":"Ch. 32","set_at":"2026-12-30T10:00:00+00:00","pinned":false},"theme":{"backdrop":"night","accent":"rose"},"shows_books":false,"top_books":[]}""")
        service.answer("rpc/public_page", """{"username":"ana_reads","name":"Ana","top_books":[{"id":"b1","title":"Emma"}],"reading":[],"finished":[]}""")
        val ana = Someone(
            person("ana"), "Mostly sea stories.", seesShelf = false, takesRequests = true, clubs = listOf(SharedClub("c1", "Tidewater")), genres = listOf("fantasy"),
            space = ProfileSpace(PageStatus("Ch. 32", "2026-12-30T10:00:00+00:00", false), PageTheme(backdrop = "night", accent = "rose")), open = PublicPage("Ana", listOf(SpaceBook("b1", "Emma"))),
            bookplate = Bookplate(PlateFrame.Round, PlateInk.Navy, PlateMotif.Cat),
        )
        assertEquals(ana, backend.someone("Ana_Reads"))
        assertEquals("eq.ana_reads", one("/rest/v1/profiles").param("username"))
        assertEquals(json("""{"p_user":"ana"}"""), json(one("rpc/profile_access").body))
        assertEquals(json("""{"p_user":"ana"}"""), json(one("rpc/profile_space").body))
        assertEquals(json("""{"p_username":"ana_reads"}"""), json(one("rpc/public_page").body))
        assertEquals("it can be kept on the phone as it is", ana, Json.decodeFromString<Someone>(Json.encodeToString(ana)))
    }

    @Test fun `what anybody may open is only asked when their library isn't shared with you`() = runBlocking {
        val backend = signedIn()
        service.answer("/rest/v1/profiles", """[{"id":"ana","username":"ana_reads","display_name":"Ana","avatar_url":null,"bookplate":{"frame":"from the future","ink":"navy","motif":"cat"}}]""")
        service.answer("/rest/v1/club_memberships", "[]")
        service.answer("rpc/profile_access", """[{"can_see_shelf":true,"accepts_friend_requests":true}]""")
        service.answer("rpc/profile_space", "null")
        assertEquals(Someone(person("ana"), seesShelf = true, takesRequests = true), backend.someone("ana_reads"))
        assertTrue(service.asked("rpc/public_page").isEmpty())
        service.answer("rpc/profile_access", """[{"can_see_shelf":false,"accepts_friend_requests":true}]""")
        service.answer("rpc/public_page", "null")
        assertNull("they keep it closed", backend.someone("ana_reads")?.open)
    }

    @Test fun `a page that can't be asked in full isn't said to be all there is`() = runBlocking {
        val backend = signedIn()
        for (part in listOf("rpc/profile_access", "rpc/profile_space", "rpc/public_page", "/rest/v1/club_memberships")) {
            service.answer("/rest/v1/profiles", """[{"id":"ana","username":"ana_reads","display_name":"Ana","avatar_url":null}]""")
            service.answer("/rest/v1/club_memberships", "[]")
            service.answer("rpc/profile_access", """[{"can_see_shelf":false,"accepts_friend_requests":true}]""")
            service.answer("rpc/profile_space", "null")
            service.answer("rpc/public_page", "null")
            service.answer(part, """{"message":"no"}""", 500)
            assertEquals(part, 500, failure { backend.someone("ana_reads") }.status)
        }
    }

    private val profile = mapOf(
        "rpc/profile_shelf" to """[
            {"id":"s1","status":"reading","progress_percent":41.5,"rating":null,"finished_on":null,"updated_at":"2026-12-30T10:00:00+00:00","own_series_name":null,"own_series_position":null,"total_pages":310,"own_genre":"fantasy","stack_id":"k1","stack_position":2,"book":{"id":"b1","title":"Emma","authors":["Jane Austen"],"cover_url":"https://covers.example/e.jpg","subtitle":null,"series_name":null,"series_position":null,"series_count":null,"comic_kind":null,"subjects":["Classics"],"page_count":400}},
            {"id":"s2","status":"someday","progress_percent":0,"updated_at":"2026-12-29T10:00:00+00:00","book":{"id":"b2","title":"Circe"}},
            {"id":"s3","status":"finished","updated_at":"2026-12-28T10:00:00+00:00","book":null}]""",
        "rpc/profile_bookcase" to """[{"arrange":"author","stack_series":true,"show_dates":false,"pinned":["author-jane austen"],"shelf":"walnut","keepsakes":["cat"],"keepsake_spots":{"cat":{"section":"reading"}},"back":"wood","edge":"thin"}]""",
        "/rest/v1/collections" to """[{"id":"c1","name":"Beach","description":null,"visibility":"library","books":[{"user_book_id":"s1","added_at":"2026-12-01T10:00:00+00:00","position":0}]}]""",
        "/rest/v1/book_stacks" to """[{"id":"k1","name":"Austen"}]""",
        "rpc/reader_summary" to """[{"books_this_year":12,"books_all_time":57,"streak":4,"days_this_week":3}]""",
        "rpc/reader_goal" to """[{"unit":"books","target":30,"done":12}]""",
        "rpc/reader_portrait" to """{"books":57,"genres":[{"slug":"fantasy","books":20}],"genre_books":40}""",
        "rpc/reader_quotes" to """{"total":31,"locked_count":2,"quotes":[
            {"id":"q1","user_id":"ana","book_id":"b1","book_title":"Emma","book_authors":["Jane Austen"],"book_cover_url":"https://covers.example/e.jpg","body":"Badly done, Emma!","note":null,"percent":80,"place_label":null,"visibility":"shelf","pinned":true,"source":"manual","created_at":"2026-12-01T10:00:00+00:00","mine":false,"covered":true},
            {"id":"q2","user_id":"ana","body":"Of no book"}]}""",
    )

    @Test fun `what somebody lets you see of their reading`() = runBlocking {
        val backend = signedIn()
        profile.forEach { (path, answer) -> service.answer(path, answer) }
        val theirs = backend.reading("ana", 2026, ZoneId.of("America/New_York"))
        // A status from a later version is left to the shelves, which leave it out. A row without its book is one you may not see.
        assertEquals(listOf("s1", "s2"), theirs.books.map { it.id })
        assertEquals(ShelfRow.Book("b1", "Emma", listOf("Jane Austen"), "https://covers.example/e.jpg", pageCount = 400, subjects = listOf("Classics")), theirs.books.first().book)
        assertEquals(listOf(41.5, "fantasy", "k1", 2), theirs.books.first().run { listOf(percent, ownGenre, stackId, stackPlace) })
        assertEquals(listOf(MyShelf("c1", "Beach", books = listOf("s1"))), theirs.shelves)
        assertEquals(mapOf("k1" to "Austen"), theirs.stacks)
        assertEquals(ProfileBookcase(GroupBy.Author, stackSeries = true, showDates = false, pinned = listOf("author-jane austen")), theirs.bookcase.arranged)
        assertEquals(listOf(ShelfStyle.Walnut, ShelfBack.Wood, ShelfEdge.Thin), theirs.bookcase.look.run { listOf(style, back, edge) })
        assertEquals(listOf(Keepsake.Cat), theirs.bookcase.look.keepsakes)
        assertEquals(ReaderSummary(12, 57, 4, 3), theirs.summary)
        assertEquals(TheirGoal("books", 30, 12), theirs.goal)
        assertEquals("Fantasy reader", theirs.portrait?.headline)
        val badly = SavedQuote("q1", "ana", "Badly done, Emma!", percent = 80.0, pinned = true, covered = true)
        assertEquals(TheirQuotes(listOf(PageQuote(badly, SpaceBook("b1", "Emma", listOf("Jane Austen"), "https://covers.example/e.jpg"))), total = 31, locked = 2), theirs.quotes)

        val shelf = one("rpc/profile_shelf")
        assertEquals("ana", (json(shelf.body) as JsonObject)["p_user"]?.jsonPrimitive?.content)
        assertEquals(
            "id,status,progress_percent,rating,finished_on,updated_at,own_series_name,own_series_position,total_pages,own_genre,stack_id,stack_position,book:shown_book!inner(id,title,authors,cover_url,subtitle,series_name,series_position,series_count,comic_kind,subjects,page_count)",
            shelf.param("select")?.replace(" ", ""),
        )
        assertEquals(listOf("2000", "updated_at.desc"), listOf(shelf.param("limit"), shelf.param("order")?.substringBefore(".nulls")))
        assertEquals(listOf("eq.ana", "eq.ana"), listOf("/rest/v1/collections", "/rest/v1/book_stacks").map { one(it).param("user_id") })
        assertEquals(json("""{"p_user":"ana","p_tz":"America/New_York"}"""), json(one("rpc/reader_summary").body))
        assertEquals(json("""{"p_user":"ana","p_year":2026,"p_tz":"America/New_York"}"""), json(one("rpc/reader_goal").body))
        assertEquals(json("""{"p_user":"ana"}"""), json(one("rpc/profile_bookcase").body))
        assertEquals(json("""{"p_user":"ana","p_tz":"America/New_York"}"""), json(one("rpc/reader_portrait").body))
        assertEquals(json("""{"p_user":"ana","p_limit":30}"""), json(one("rpc/reader_quotes").body))
        // It can be kept on the phone as it is.
        assertEquals(theirs, Json.decodeFromString<TheirReading>(Json.encodeToString(theirs)))
    }

    @Test fun `somebody with nothing set, and nothing read`() = runBlocking {
        val backend = signedIn()
        profile.keys.forEach { service.answer(it, when { "portrait" in it -> "null"; "quotes" in it -> """{"quotes":[],"total":0,"locked_count":0}"""; else -> "[]" }) }
        assertEquals(TheirReading(year = 2026), backend.reading("ana", 2026, ZoneId.of("UTC")))
        assertEquals(ProfileBookcase(), TheirReading().bookcase.arranged)
        assertEquals(ShelfLook(), TheirReading().bookcase.look)
    }

    @Test fun `a part that can't be asked fails it all, so nobody's page says less than there is`() = runBlocking {
        val backend = signedIn()
        for (part in profile.keys) {
            profile.forEach { (path, answer) -> service.answer(path, answer) }
            service.answer(part, """{"message":"no"}""", 500)
            assertEquals(part, 500, failure { backend.reading("ana", 2026, ZoneId.of("UTC")) }.status)
        }
    }

    @Test fun `nobody by that name`() = runBlocking {
        val backend = signedIn()
        service.answer("/rest/v1/profiles", "[]")
        assertNull(backend.someone("nobody"))
        assertTrue(service.asked("rpc/").isEmpty())
    }

    @Test fun `adding somebody asks them, and accepts when they asked already`() = runBlocking {
        val backend = signedIn()
        service.answer("PATCH /rest/v1/friendships", "[]")
        service.answer("POST /rest/v1/friendships", "")
        assertTrue(backend.addFriend("ana"))
        val looked = one("PATCH /rest/v1/friendships")
        assertEquals(listOf("eq.ana", "eq.$ME", "eq.pending"), listOf("requester_id", "addressee_id", "status").map(looked::param))
        assertEquals(json("""{"status":"accepted"}"""), sent("PATCH /rest/v1/friendships"))
        assertEquals(json("""{"addressee_id":"ana"}"""), sent("POST /rest/v1/friendships"))

        service.answer("PATCH /rest/v1/friendships", """[{"id":"f1"}]""")
        assertFalse(backend.addFriend("leo"))
        assertEquals(1, service.asked("POST /rest/v1/friendships").size)
    }

    @Test fun `when you both ask at once you're friends, and asking twice is asking once`() = runBlocking {
        val backend = signedIn()
        service.answer("PATCH /rest/v1/friendships", "[]")
        service.answer("POST /rest/v1/friendships", """{"code":"23505","message":"duplicate key"}""", 409)
        assertFalse(backend.addFriend("ana"))
        // Theirs may have come in between.
        assertEquals(2, service.asked("PATCH /rest/v1/friendships").size)
    }

    @Test fun `somebody who takes no requests says so`() = runBlocking {
        val backend = signedIn()
        service.answer("PATCH /rest/v1/friendships", "[]")
        service.answer("POST /rest/v1/friendships", """{"code":"42501","message":"new row violates row-level security policy"}""", 403)
        assertEquals("42501", failure { backend.addFriend("ana") }.code)
    }

    @Test fun `a request that was taken back can't be accepted`() = runBlocking {
        val backend = signedIn()
        service.answer("PATCH /rest/v1/friendships", """[{"id":"f1"}]""")
        backend.acceptFriend("f1")
        assertEquals("eq.f1", one("PATCH /rest/v1/friendships").param("id"))
        service.answer("PATCH /rest/v1/friendships", "[]")
        assertEquals(BackendError.GONE, failure { backend.acceptFriend("f1") }.code)
    }

    @Test fun `ending a friendship, blocking and unblocking, also a second time`() = runBlocking {
        val backend = signedIn()
        service.answer("DELETE /rest/v1/friendships", "")
        backend.endFriendship("f1")
        assertEquals("eq.f1", one("DELETE /rest/v1/friendships").param("id"))
        service.answer("POST /rest/v1/blocks", "")
        backend.block("ana")
        assertEquals(json("""{"blocked_id":"ana"}"""), sent("POST /rest/v1/blocks"))
        service.answer("POST /rest/v1/blocks", """{"code":"23505","message":"duplicate key"}""", 409)
        backend.block("ana")
        service.answer("DELETE /rest/v1/blocks", "")
        backend.unblock("ana")
        assertEquals("eq.ana", one("DELETE /rest/v1/blocks").param("blocked_id"))
    }

    @Test fun `the notes on somebody's page, the newest first`() = runBlocking {
        val backend = signedIn()
        val at = "2026-12-31T11:00:00+00:00"
        fun row(id: String, author: String) = """{"id":"$id","body":"Read it!","created_at":"$at","author":$author}"""
        fun signed(id: String, plate: String) = who(id).dropLast(1) + ""","bookplate":$plate}"""
        service.answer("/rest/v1/guestbook_entries", listOf(row("n1", signed("leo", """{"frame":"round","ink":"navy","motif":"cat"}""")), row("n2", signed("tom", """{"frame":"cube"}""")), row("n3", "null")).toString())
        assertEquals(
            listOf(
                GuestbookNote("n1", "Read it!", at, person("leo"), Bookplate(PlateFrame.Round, PlateInk.Navy, PlateMotif.Cat)),
                GuestbookNote("n2", "Read it!", at, person("tom")), GuestbookNote("n3", "Read it!", at),
            ),
            backend.guestbook("ana"),
        )
        val asked = one("/rest/v1/guestbook_entries")
        assertEquals(Reads.GUESTBOOK_COLUMNS.replace(" ", ""), asked.param("select")?.replace(" ", ""))
        assertEquals("eq.ana", asked.param("profile_id"))
        assertEquals("created_at.desc", asked.param("order")?.substringBefore(".nulls"))
        assertEquals("30", asked.param("limit"))
    }

    @Test fun `signing a guestbook, and what the database says against it`() = runBlocking {
        val backend = signedIn()
        service.answer("POST /rest/v1/guestbook_entries", "", 201)
        backend.signGuestbook("ana", "  Read Piranesi.\n")
        assertEquals(json("""{"profile_id":"ana","body":"Read Piranesi."}"""), sent("POST /rest/v1/guestbook_entries"))
        service.answer("POST /rest/v1/guestbook_entries", """{"code":"P0001","message":"guestbook_rate_limit"}""", 400)
        assertEquals("You've left a lot of notes today. Try again tomorrow.", failure { backend.signGuestbook("ana", "Again") }.forReader)
        service.answer("POST /rest/v1/guestbook_entries", """{"code":"42501","message":"new row violates row-level security policy for table \"guestbook_entries\""}""", 403)
        assertEquals("Only friends can sign this guestbook.", failure { backend.signGuestbook("ana", "Again") }.forReader)
    }

    @Test fun `taking a note down, and one that isn't there or isn't yours to take down`() = runBlocking {
        val backend = signedIn()
        service.answer("DELETE /rest/v1/guestbook_entries", """[{"id":"n1"}]""")
        backend.removeNote("n1")
        assertEquals("eq.n1", one("DELETE /rest/v1/guestbook_entries").param("id"))
        service.answer("DELETE /rest/v1/guestbook_entries", "[]")
        assertEquals(BackendError.GONE, failure { backend.removeNote("n2") }.code)
    }

    @Test fun `reporting a note`() = runBlocking {
        val backend = signedIn()
        service.answer("/rest/v1/reports", "", 201)
        backend.reportNote("n1", ReportReason.entries.first(), " Mean. ")
        assertEquals(json("""{"subject_type":"guestbook","subject_id":"n1","reason":"${ReportReason.entries.first().key}","details":"Mean."}"""), sent("/rest/v1/reports"))
    }

    @Test fun `says that you're here by asking for what's new, as the iPhone app does`() = runBlocking {
        val backend = signedIn()
        service.answer("rpc/notification_badges", """{"unread":0,"messages":0,"friends":0,"clubs":0}""")
        backend.active()
        assertEquals(1, service.asked("rpc/notification_badges").size)
    }
}
