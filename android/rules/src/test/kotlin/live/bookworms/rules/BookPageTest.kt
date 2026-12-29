package live.bookworms.rules

import java.time.LocalDateTime
import kotlinx.serialization.Serializable
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Test

class BookPageTest {
    @Serializable
    data class Numbers(
        val ask: String,
        val n: Int = 0,
        val page: Int? = null,
        val before: Int? = null,
        val started: String? = null,
        val finished: String? = null,
        val days: List<String> = emptyList(),
        val day: String = "",
        val status: String = "",
        val read: Int = 0,
        val total: Int = 0,
    )

    @Test
    fun `writes a book's numbers like the website`() = replay<Numbers, String?>("book-numbers") { q ->
        when (q.ask) {
            "compact" -> BookWords.compactCount(q.n)
            "pages" -> BookWords.pagesDelta(q.page, q.before)
            "finished" -> BookWords.finished(q.started, q.finished, q.days, q.day).let { "${it.title} / ${it.detail}" }
            "minutes" -> ReadingTimer.minutesText(q.n)
            "clock" -> ReadingTimer.clock(q.n)
            "words" -> Durations.words(q.n)
            "hourMinute" -> Durations.hourMinute(q.n)
            "stamp" -> FinishMoment.stampDate(q.day)
            "moved" -> BookWords.moved(q.status)
            "collects" -> Comics.collectsReadLine(q.read, q.total)
            else -> error(q.ask)
        }
    }

    @Serializable
    data class Own(val average: Double?, val ratingsCount: Int)

    @Serializable
    data class Outside(val average: Double, val count: Int)

    @Serializable
    data class Sources(val bookWorms: Own?, val openLibrary: Outside?, val google: Outside?) {
        fun ratings() = Ratings(
            bookWorms = bookWorms?.average?.let { Rated(it, bookWorms.ratingsCount) },
            openLibrary = openLibrary?.let { Rated(it.average, it.count) },
            google = google?.let { Rated(it.average, it.count) },
        )
    }

    @Serializable
    data class Headline(val average: Double, val count: Int, val source: String)

    @Test
    fun `picks the rating beside the title like the website`() = replay<Sources, Headline?>("headline-rating") { sources ->
        BookWords.headlineRating(sources.ratings())?.let { Headline(it.average, it.count, it.source) }
    }

    // The iPhone's BookPageTests.
    @Test
    fun `names Book Worms, then Open Library, and Google only alone`() {
        val all = Ratings(Rated(4.5, 6), Rated(3.9, 12_431), Rated(3.8, 2104))
        assertEquals(listOf("4.5" to "Book Worms", "3.9" to "Open Library"), BookWords.ratingChips(all))
        assertEquals(listOf("3.8" to "Google Books"), BookWords.ratingChips(all.copy(bookWorms = null, openLibrary = Rated(0.0, 0))))
        assertEquals(emptyList<Pair<String, String>>(), BookWords.ratingChips(Ratings(null, null, null)))
        // 4 stars are "4.0", as on the iPhone, in any language.
        assertEquals(listOf("4.0" to "Book Worms"), BookWords.ratingChips(Ratings(Rated(4.0, 1), null, null)))
    }

    @Test
    fun `says what a log entry added`() {
        assertEquals("+22 pages · 42% · Chapter 12 · 25 min", BookWords.logSummary(42.7, page = 50, previousPage = 28, timed = false, chapter = "Chapter 12", minutes = 25))
        assertEquals("42% · 1 hr 5 min", BookWords.logSummary(42.7, page = null, previousPage = 28, timed = true, chapter = null, minutes = 65))
        // A percent on its own is already the entry's title.
        assertNull(BookWords.logSummary(42.7, page = null, previousPage = null, timed = false, chapter = "", minutes = 0))
    }

    @Test
    fun `shows the year only when it isn't this one`() {
        assertEquals("Dec 13", BookWords.shortDay("2026-12-13", today = "2026-12-20"))
        assertEquals("Mar 3, 2019", BookWords.shortDay("2019-03-03", today = "2026-12-20"))
    }

    @Test
    fun `lists a book's facts, each kept whole on its line`() {
        assertEquals("1895 ·\u00a01,118\u00a0pages ·\u00a019\u00a0chapters ·\u00a03h\u00a031m\u00a0audio", BookWords.meta(1895, 1118, 19, 12_660))
        assertEquals("1\u00a0chapter", BookWords.meta(null, 0, 1, 0))
        assertNull(BookWords.meta(null, null, null, null))
    }

    @Serializable
    data class Estimate(val remaining: String, val percentPerDay: Double?, val daysLeft: Int?, val finishDate: String?)

    @Test
    fun `says when you'll finish like the website`() = replay<Estimate, String?>("finish-estimate") {
        Estimates.finishText(FinishEstimate(it.remaining, it.percentPerDay, it.daysLeft, it.finishDate), today = "2026-12-28")
    }

    @Test
    fun `says when you'll finish after how much is left`() {
        fun line(perDay: Double?, days: Int?, date: String?) = Estimates.line(FinishEstimate("223 pages left", perDay, days, date), today = "2026-12-28")
        assertEquals("223 pages left · Could finish tomorrow", line(12.0, 1, "2026-12-29"))
        assertEquals("223 pages left · log a couple of times to see when you'll finish", line(null, null, null))
        assertEquals("223 pages left", line(0.01, null, null))
    }

    @Test
    fun `says where you are in the book, in your copy's own pages or time`() {
        assertEquals("Page 120 of 1310", BookWords.place(page = 120, seconds = null, totalPages = 1310, totalSeconds = 28_920, audiobook = false))
        assertEquals("2h 14m of 8h 2m", BookWords.place(page = null, seconds = 8040, totalPages = 310, totalSeconds = 28_920, audiobook = true))
        assertEquals("read", BookWords.place(page = 120, seconds = null, totalPages = null, totalSeconds = null, audiobook = false))
        assertEquals("read", BookWords.place(page = 120, seconds = null, totalPages = 0, totalSeconds = null, audiobook = false))
        assertEquals("listened", BookWords.place(page = null, seconds = null, totalPages = 310, totalSeconds = 28_920, audiobook = true))
    }

    @Serializable
    data class Style(val style: String, val ms: Int, val label: String, val hint: String)

    @Test
    fun `knows the finish moments like the website`() = replay<String?, Style>("finish-styles") {
        with(FinishMoment.of(it)) { Style(key, ms, label, hint) }
    }

    @Serializable
    data class Change(val style: String, val was: String?, val now: String?, val finishedOn: String?, val today: String, val issue: Boolean)

    @Test
    fun `plays the finish moment when the website does`() = replay<Change, Boolean>("finish-plays") {
        FinishMoment.of(it.style).plays(it.was, it.now, it.finishedOn, it.today, it.issue)
    }

    @Serializable
    data class Piece(val left: Double, val delayMs: Int, val durationMs: Int, val drift: Int, val turn: Int, val size: Int, val tone: Int)

    @Test
    fun `throws the same confetti`() = replay<Int, List<Piece>>("confetti") { count ->
        FinishMoment.confetti(count).map { Piece(it.left, it.delayMs, it.durationMs, it.drift, it.turn, it.size, it.tone) }
    }

    @Serializable
    data class Active(val id: String, val last_active_at: String?, val updated_at: String)

    @Test
    fun `puts the book you were last in first`() = replay<List<Active>, List<String>>("recent") { books ->
        Bookcase.byRecentActivity(books, lastActiveAt = { it.last_active_at }, updatedAt = { it.updated_at }).map { it.id }
    }

    @Test
    fun `greets by the time of day`() {
        fun at(hour: Int) = Greeting.at(LocalDateTime.of(2026, 12, 28, hour, 30))
        assertEquals(Greeting("Monday night", "Up late"), at(4))
        assertEquals(Greeting("Monday morning", "Good morning"), at(5))
        assertEquals(Greeting("Monday morning", "Good morning"), at(11))
        assertEquals(Greeting("Monday afternoon", "Good afternoon"), at(12))
        assertEquals(Greeting("Monday evening", "Good evening"), at(18))
    }

    @Serializable
    data class Choices(val moods: List<String>, val most: Int, val full: String, val paces: List<String>)

    @Test
    fun `offers the website's moods and paces`() =
        replay<String, Choices>("review-choices") { with(Reviews) { Choices(MOODS, MOST_MOODS, MOODS_FULL, PACES) } }

    @Test
    fun `picks up to five moods, kept in their order`() {
        assertEquals(listOf("dark", "tense"), Reviews.toggle(listOf("tense"), "dark"))
        assertEquals(listOf("tense"), Reviews.toggle(listOf("dark", "tense"), "dark"))
        val five = Reviews.MOODS.take(5)
        assertEquals(five, Reviews.toggle(five, "tense"))
        assertEquals(five.drop(1), Reviews.toggle(five, five[0]))
    }

    @Serializable
    data class Waiting(val percent: String, val name: String, val words: Boolean, val buddy: Boolean)

    @Test
    fun `holds a review back in the website's words`() = replay<Waiting, String>("review-waits") {
        if (it.buddy) Reviews.waits(it.name) else Reviews.shield(it.percent, it.name, it.words)
    }

    @Serializable
    data class Said(val text: String, val on: Boolean)

    @Test
    fun `covers the words the website covers`() = replay<Said, String>("word-filter") { WordFilter.shown(it.text, it.on) }

    @Test
    fun `sums up a review`() {
        assertEquals("Dark · hopeful · fast pace", Reviews.tags(listOf("dark", "hopeful"), "fast"))
        assertEquals("Slow pace", Reviews.tags(emptyList(), "slow"))
        assertNull(Reviews.tags(emptyList(), null))
        assertEquals("finished it", Reviews.line("finished", words = true))
        assertEquals("didn't finish it", Reviews.line("did_not_finish", words = true))
        assertEquals("reviewed it", Reviews.line("reading", words = true))
        assertEquals("rated it", Reviews.line("reading", words = false))
    }

    @Test
    fun `says where a log entry was`() {
        assertEquals("Page 50", BookWords.logged(50, 3600, 12.0))
        assertEquals("1h 0m in", BookWords.logged(null, 3600, 12.0))
        assertEquals("12m in", BookWords.logged(null, 725, 12.0))
        assertEquals("12%", BookWords.logged(null, null, 12.9))
    }

    @Serializable
    data class Choice(val slug: String, val label: String)

    @Test
    fun `lists the website's genres and comic kinds`() = replay<String, List<Choice>>("genre-list") { list ->
        if (list == "genres") Genres.all.map { Choice(it.slug, it.label) } else Comics.KINDS.map { Choice(it, checkNotNull(Comics.kindLabel(it))) }
    }

    @Serializable
    data class GenreBook(val subjects: List<String>?, val comic_kind: String?)

    @Serializable
    data class GenreCopy(val genre: String?, val book: GenreBook)

    @Test
    fun `shelves a copy under the website's genre`() =
        replay<GenreCopy, String?>("genre-of") { Genres.of(it.genre, it.book.subjects, it.book.comic_kind) }
}
