package live.bookworms.rules

import java.time.DateTimeException
import java.time.Duration
import java.time.Instant
import java.time.ZoneId
import java.time.format.DateTimeFormatter
import java.util.Locale

/** The line under your name as you write it (src/domain/profile-space.ts). */
object StatusLine {
    const val LONGEST = 80
    private val WEEK = Duration.ofDays(7)
    private val day = DateTimeFormatter.ofPattern("MMM d", Locale.US)

    fun clean(text: String): String = ThemeChoices.cleanLine(text, LONGEST)

    /** Of one that isn't pinned. One you're only writing, or whose time can't be read, starts now. */
    fun until(setAt: String?, now: Instant, zone: ZoneId): String = "Shows until ${on((at(setAt) ?: now) + WEEK, zone)}"

    /** Why nobody sees it anymore, once they don't. */
    fun stopped(setAt: String?, now: Instant, zone: ZoneId): String? {
        val end = (at(setAt) ?: return null) + WEEK
        return if (end > now) null else "It stopped showing on ${on(end, zone)}. Change it, or pin it to show it again."
    }

    private fun on(at: Instant, zone: ZoneId) = day.format(at.atZone(zone))

    private fun at(text: String?): Instant? = try {
        text?.let(Days::instant)
    } catch (_: DateTimeException) {
        null
    }
}

/** Your Top 8, as you pick it (FavoritePicks on the iPhone). */
object TopBooks {
    const val MOST = 8

    /** At its end: never twice, and never a ninth. */
    fun adding(books: List<SpaceBook>, book: SpaceBook): List<SpaceBook> = if (books.size >= MOST || books.any { it.id == book.id }) books else books + book

    /** Whether one that was found is this [book] of yours. */
    fun same(book: SpaceBook, title: String, authors: List<String>): Boolean = book.title.equals(title, ignoreCase = true) && book.authors.firstOrNull().orEmpty().equals(authors.firstOrNull().orEmpty(), ignoreCase = true)
}
