package live.bookworms.app.data

import java.time.ZoneId
import kotlinx.coroutines.flow.first
import kotlinx.coroutines.runBlocking
import kotlinx.coroutines.withTimeout
import kotlinx.serialization.json.Json
import live.bookworms.app.auth.TestKeys
import live.bookworms.rules.BookSpeed
import live.bookworms.rules.DayActivity
import live.bookworms.rules.FinishEstimate
import live.bookworms.rules.FixDay
import live.bookworms.rules.FixState
import live.bookworms.rules.FixWeek
import live.bookworms.rules.GoalPace
import live.bookworms.rules.NumbersScope
import live.bookworms.rules.NumbersTeaser
import live.bookworms.rules.QuickRead
import live.bookworms.rules.StreakFix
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

/** What the app asks and saves about your reading days, compared with what the iPhone app sends. */
@RunWith(RobolectricTestRunner::class)
class SupabaseStatsTest {
    @get:Rule val folder = TemporaryFolder()

    private val service = PretendService()
    private val zone = ZoneId.of("America/New_York")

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

    @Test fun `everything the week and the Stats page show`() = runBlocking {
        val backend = signedIn()
        service.answer("/api/v1/stats", WHOLE)
        val stats = backend.stats(zone)
        assertEquals("America/New_York", one("/api/v1/stats").param("tz"))
        assertTrue(stats.known)
        assertEquals("2026-12-29", stats.today)
        assertEquals(ReadingStats.Streaks(3, 12, atRisk = true), stats.streaks)
        assertEquals(ReadingStats.Totals(120, 3900), stats.thisWeek)
        assertEquals(listOf(DayActivity("2026-12-28", 40, 3900, 55, 12.5, 90), DayActivity("2026-12-29", pages = 80)), stats.lastSevenDays)
        assertEquals(ReadingStats.Year(2026, 14, 2, 4100, 72_000, 180, listOf(1, 2, 0, 0, 3, 1, 1, 2, 1, 1, 1, 1)), stats.year)
        assertEquals(listOf(listOf(ReadingStats.Cell("2026-12-28", 3, DayActivity("2026-12-28", 40)), ReadingStats.Cell("2026-12-30", 0, future = true))), stats.heatmap)
        assertEquals(ReadingStats.AllTime(9000, 90_000, 400, 41, 5), stats.allTime)
        assertEquals(GoalPace(5000, 4100, 82, -880, "behind", 900.0, 2, "pages"), stats.currentGoal)
        assertEquals(ReadingStats.Ring("today", "Today", 0.5, false, "10 of 20 pages", value = 10, target = 20), stats.rings.single())
        assertEquals(FixWeek(listOf(FixDay("2026-12-27", FixState.Missed), FixDay("2026-12-28", FixState.Read)), 3), stats.streakFix)
        assertEquals(FinishEstimate("223 pages left", 4.5, 3, "2027-01-01"), stats.estimates["c1"])
        assertTrue(stats.hasActivity)
    }

    @Test fun `a goal in books is used when there's no other`() {
        val books = GoalPace(24, 3, 12, 0, "on_track", 2.0)
        assertEquals(books, ReadingStats("2026-12-29", goal = books).currentGoal)
        assertNull(ReadingStats("2026-12-29").currentGoal)
    }

    @Test fun `what an older version of the app kept still opens, and says it doesn't know your week`() {
        val old = Json.decodeFromString(ReadingStats.serializer(), """{"today":"2026-12-29","estimates":{"c1":{"remaining":"60% left"}}}""")
        assertFalse(old.known)
        assertEquals("60% left", old.estimates["c1"]?.remaining)
    }

    @Test fun `a month of your history, by your own days`() = runBlocking {
        val backend = signedIn()
        service.answer("/api/v1/history", MONTH)
        val history = backend.history("2026-11", zone)
        assertEquals("America/New_York", one("/api/v1/history").param("tz"))
        assertEquals("2026-11", one("/api/v1/history").param("month"))
        assertEquals(listOf("2026-11", "2026-12-29", "2026-03", "2 reading days", "64 pages"), history.run { listOf(month, today, firstMonth, readingDays, summary) })
        val (fixed, read) = history.days
        assertEquals(ReadingHistory.Day("2026-11-03", 0, fixed = true, "Marked as read to keep your streak"), fixed)
        assertEquals(listOf(4, "64 pages"), listOf(read.level, read.summary))
        val book = read.books.single()
        assertEquals(listOf("c1", "b1", "Piranesi", "https://c/1.jpg", "64 pages"), book.run { listOf(userBookId, bookId, title, coverUrl, summary) })
        assertEquals(LogEvent(8, "physical", 40.0, page = 98, chapter = "The Tides", note = "Wow", createdAt = "2026-11-04T20:00:00Z", minutes = 35, pageBefore = 34), book.entries.first())
        assertEquals(read, history.day("2026-11-04"))
        assertNull(history.day("2026-11-05"))
    }

    @Test fun `this month is asked for without naming it`() = runBlocking {
        val backend = signedIn()
        service.answer("/api/v1/history", MONTH)
        backend.history(null, zone)
        assertNull(one("/api/v1/history").param("month"))
        service.answer("/api/v1/history", """{"error":"nope"}""", 500)
        assertEquals(500, failure { backend.history(null, zone) }.status)
    }

    @Test fun `a month without an entry, before the website has worked it out anew`() = runBlocking {
        val backend = signedIn()
        service.answer("/api/v1/history", MONTH)
        val history = backend.history(null, zone)
        assertEquals(listOf(7L), history.without(8).day("2026-11-04")?.books?.single()?.entries?.map { it.id })
        // A book without entries goes, and its day stays, like on the iPhone.
        assertEquals(emptyList<ReadingHistory.Book>(), history.without(8).without(7).day("2026-11-04")?.books)
        assertEquals(history, history.without(99))
    }

    @Test fun `marks a day as read, and takes it back`() = runBlocking {
        val backend = signedIn()
        service.answer("rpc/fix_streak_day", "")
        service.answer("rpc/unfix_streak_day", "")
        backend.fixDay("2026-12-27", zone)
        backend.unfixDay("2026-12-26")
        assertEquals("""{"p_day":"2026-12-27","p_tz":"America/New_York"}""", one("rpc/fix_streak_day").body)
        assertEquals("""{"p_day":"2026-12-26"}""", one("rpc/unfix_streak_day").body)
    }

    @Test fun `the database says why a day can't be fixed`() = runBlocking {
        val backend = signedIn()
        service.answer("rpc/fix_streak_day", """{"code":"P0001","message":"no_fixes_left","hint":"You can fix up to 4 days in any 30.","details":null}""", 400)
        val no = failure { backend.fixDay("2026-12-27", zone) }
        assertFalse(no.isUnsure)
        assertEquals("You can fix up to 4 days in any 30.", StreakFix.error(no.message.orEmpty()))
    }

    @Test fun `your books in numbers, for the year asked for`() = runBlocking {
        val backend = signedIn()
        service.answer("/api/v1/numbers", "${answers("numbers-answer")[1]}")
        assertEquals(THIS_YEAR, backend.numbers("2026", zone))
        val asked = one("/api/v1/numbers")
        assertEquals(listOf("America/New_York", "2026", null, null), listOf("tz", "scope", "part", "reader").map(asked::param))
    }

    @Test fun `the year to open on is the website's pick`() = runBlocking {
        val backend = signedIn()
        service.answer("/api/v1/numbers", "${answers("numbers-answer")[1]}")
        backend.numbers(null, zone)
        assertNull(one("/api/v1/numbers").param("scope"))
        service.answer("/api/v1/numbers", """{"error":"nope"}""", 500)
        assertEquals(500, failure { backend.numbers(null, zone) }.status)
    }

    @Test fun `a few lines of your numbers for Stats, and none before you finish a book`() = runBlocking {
        val backend = signedIn()
        service.answer("/api/v1/numbers", """{"teaser":{"scope":{"kind":"year","year":2026},"books":14,"genres":[{"slug":"fantasy","label":"Fantasy","books":6}],"author":{"name":"Mara Ellison","books":3},"average":4.1},"datesShown":true}""")
        assertEquals(
            NumbersTeaser(NumbersScope("year", 2026), 14, listOf(NumbersTeaser.Genre("fantasy", "Fantasy", 6)), NumbersTeaser.Author("Mara Ellison", 3), 4.1),
            backend.numbersTeaser(zone),
        )
        assertEquals(listOf("America/New_York", "teaser"), one("/api/v1/numbers").run { listOf(param("tz"), param("part")) })
        service.answer("/api/v1/numbers", """{"teaser":null,"datesShown":true}""")
        assertNull(backend.numbersTeaser(zone))
    }

    @Test fun `somebody else's numbers, when they let you see them`() = runBlocking {
        val backend = signedIn()
        service.answer("/api/v1/numbers", "${answers("numbers-answer")[1]}")
        backend.numbers("all", zone, "ana")
        assertEquals(listOf("ana", "all"), one("/api/v1/numbers").run { listOf(param("reader"), param("scope")) })
        service.answer("/api/v1/numbers", """{"error":"not_found"}""", 404)
        assertEquals(404, failure { backend.numbersTeaser(zone, "leo") }.status)
        assertEquals("leo", service.asked("/api/v1/numbers").last().param("reader"))
    }

    @Test fun `your pages an hour, for all your books and for one`() = runBlocking {
        val backend = signedIn()
        service.answer("rpc/my_reading_speeds", """[{"book_id":"b1","title":"Piranesi","cover_url":"https://c/1.jpg","listening":true,"pages":120.5,"seconds":7200,"speed":1.25,"estimated":false,"last_at":"2026-12-28T20:00:00+00:00"},
            {"book_id":"b2","title":"Circe","cover_url":null,"listening":false,"pages":40,"seconds":3600,"speed":null,"estimated":true,"last_at":null}]""")
        assertEquals(
            listOf(BookSpeed("b1", "Piranesi", "https://c/1.jpg", true, 120.5, 7200.0, 1.25, false), BookSpeed("b2", "Circe", null, false, 40.0, 3600.0, null, true)),
            backend.readingSpeeds(),
        )
        backend.readingSpeeds("b1")
        assertEquals(listOf("{}", """{"p_book":"b1"}"""), service.asked("rpc/my_reading_speeds").map { it.body })
    }

    @Test fun `the books you read quickest`() = runBlocking {
        val backend = signedIn()
        service.answer("rpc/my_quickest_reads", """[{"book_id":"b1","title":"Piranesi","cover_url":null,"pages":357,"days":4}]""")
        assertEquals(listOf(QuickRead("b1", "Piranesi", null, 357, 4)), backend.quickestReads())
    }

    private companion object {
        const val WHOLE = """{"timeZone":"America/New_York","today":"2026-12-29","streaks":{"current":3,"longest":12,"atRisk":true},
            "thisWeek":{"pages":120,"seconds":3900,"activeDays":2},
            "lastSevenDays":[{"date":"2026-12-28","pages":40,"seconds":3900,"listenedPages":55,"percent":12.5,"minutes":90},{"date":"2026-12-29","pages":80,"seconds":0,"percent":0}],
            "year":{"year":2026,"pages":4000,"seconds":1,"activeDays":180,"booksFinished":14,"issuesFinished":2,"finishedPages":4100,"finishedSeconds":72000,"finishedByMonth":[1,2,0,0,3,1,1,2,1,1,1,1],"didNotFinish":1},
            "heatmap":[[{"date":"2026-12-28","level":3,"day":{"date":"2026-12-28","pages":40,"seconds":0,"percent":0},"future":false},{"date":"2026-12-30","level":0,"day":null,"future":true}]],
            "allTime":{"pages":9000,"seconds":90000,"activeDays":400,"booksFinished":41,"issuesFinished":5},"hasActivity":true,"goal":null,
            "yearGoal":{"target":5000,"finished":4100,"percent":82,"delta":-880,"status":"behind","perMonthNeeded":900,"daysLeft":2,"unit":"pages"},
            "rings":[{"key":"today","label":"Today","value":10,"target":20,"fraction":0.5,"closed":false,"caption":"10 of 20 pages","unit":"pages"}],
            "streakFix":{"days":[{"date":"2026-12-27","state":"missed"},{"date":"2026-12-28","state":"read"}],"left":3},"dailyGoal":20,
            "estimates":{"c1":{"remaining":"223 pages left","percentPerDay":4.5,"daysLeft":3,"finishDate":"2027-01-01"}}}"""

        const val MONTH = """{"month":"2026-11","today":"2026-12-29","firstMonth":"2026-03","readingDays":"2 reading days","summary":"64 pages","days":[
            {"date":"2026-11-03","level":0,"fixed":true,"summary":"Marked as read to keep your streak","books":[]},
            {"date":"2026-11-04","level":4,"fixed":false,"summary":"64 pages","books":[{"userBookId":"c1","bookId":"b1","title":"Piranesi","coverUrl":"https://c/1.jpg","summary":"64 pages","entries":[
                {"id":8,"format":"physical","percent":40,"page":98,"position_seconds":null,"chapter_label":"The Tides","note":"Wow","created_at":"2026-11-04T20:00:00Z","minutes":35,"previous_page":34},
                {"id":7,"format":"physical","percent":14,"page":34,"position_seconds":null,"chapter_label":null,"note":null,"created_at":"2026-11-04T08:00:00Z","minutes":null,"previous_page":null}]}]}]}"""
    }
}
