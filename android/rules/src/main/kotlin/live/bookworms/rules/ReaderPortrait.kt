package live.bookworms.rules

import kotlinx.serialization.Serializable
import kotlinx.serialization.json.JsonElement

/** How much of what they read is in one format, in whole percent. */
@Serializable
data class FormatShare(val format: Format, val percent: Int)

/** "27", "in the last year". */
@Serializable
data class PortraitNumber(val value: String, val label: String)

/** "When", "Mostly late at night". */
@Serializable
data class PortraitLine(val label: String, val value: String)

/** The card the app writes about a reader from what they logged (src/domain/reader-portrait.ts): only what there's enough behind to be true. */
@Serializable
data class ReaderPortrait(
    /** Three books are finished. */
    val ready: Boolean = false,
    /** "Night-owl fantasy reader". */
    val headline: String,
    /** The biggest share first. */
    val formats: List<FormatShare> = emptyList(),
    val numbers: List<PortraitNumber> = emptyList(),
    /** What the shares and numbers don't say. */
    val lines: List<PortraitLine> = emptyList(),
    /** The reader's own page shows what others don't see. */
    val datesHidden: Boolean = false,
) {
    companion object {
        /** Under the heading, so it's clear nobody typed this. */
        const val CAPTION = "Written by the app from the reading log."

        /** On your own page before there's enough. */
        const val EMPTY = "Finish three books and the app writes your reader portrait here."
        const val DATES_HIDDEN = "Only you see your pace and when you read, because you hide your reading dates."

        /** From what reader_portrait() answers. Null when you may not see it. */
        fun of(stored: JsonElement?): ReaderPortrait? = stored.parts?.let { PortraitNumbers(it).portrait() }
    }
}

/** Counts are whole and never below zero. */
internal val JsonElement?.count: Int get() = number?.takeIf { it > 0 }?.toInt() ?: 0

/** What the database counted, and what may be said of it. */
private class PortraitNumbers(private val stored: Map<String, JsonElement>) {
    private val books = stored["books"].count
    private val genres = stored["genres"].items.mapNotNull { item ->
        val read = item.parts?.get("books").count
        Genres.all.firstOrNull { it.slug == item.parts?.get("slug").text }?.takeIf { read > 0 }?.let { it.label to read }
    }.take(MOST_GENRES)
    private val medianPages = of("length", "median_pages")
    private val measured = of("length", "books")
    private val started = of("series", "started")
    private val continued = of("series", "continued")
    private val completed = of("series", "completed")
    private val lastYear = of("pace", "last_year")

    /** Null under three books with both their dates. */
    private val days = of("pace", "median_days").takeIf { it > 0 && of("pace", "dated_books") >= ENOUGH }

    /** To the nearest ten. Null under three books of a known length. */
    private val pages = if (medianPages > 0 && measured >= ENOUGH) maxOf(10, (medianPages + 5) / 10 * 10) else null

    private fun of(part: String, key: String): Int = stored[part].parts?.get(key).count

    private enum class PartOfDay(val key: String, val headline: String, val mostly: String) {
        Morning("morning", "Early-bird", "Mostly in the morning"),
        Afternoon("afternoon", "Afternoon", "Mostly in the afternoon"),
        Evening("evening", "Evening", "Mostly in the evening"),
        Night("night", "Night-owl", "Mostly late at night"),
    }

    /** Four in ten of five days or more. */
    private val partOfDay: PartOfDay? = run {
        val counts = PartOfDay.entries.associateWith { of("hours", it.key).toLong() }
        val (top, most) = counts.maxBy { it.value }
        top.takeIf { counts.values.sum() >= 5 && most * 10 >= counts.values.sum() * 4 }
    }

    /** Two books or more, and three in ten of those whose genre is known. */
    private val genre: String? = genres.firstOrNull()?.takeIf { (_, read) -> read >= 2 && read * 10L >= stored["genre_books"].count * 3L }?.first

    fun portrait() = ReaderPortrait(books >= ENOUGH, headline(), formats(), numbers(), lines(), stored["dates_hidden"].yes)

    private fun headline(): String {
        val time = partOfDay?.headline
        return when {
            time != null && genre != null -> "$time ${genre.lowercase()} reader"
            else -> "${genre ?: time ?: "Wide-ranging"} reader"
        }
    }

    /** In thousandths of a book where the database knows what was followed with its audiobook. */
    private fun formats(): List<FormatShare> {
        val parts = stored["format_parts"].parts
        val read = Format.entries.associateWith { (parts ?: stored["formats"].parts)?.get(it.key).count.toLong() }.filterValues { it > 0 }
        val total = read.values.sum()
        if (total < ENOUGH * (if (parts == null) 1 else 1000)) return emptyList()
        return read.entries.sortedByDescending { it.value }.map { (format, count) -> FormatShare(format, (count * 100 / total).toInt()) }
    }

    private fun numbers() = listOfNotNull(
        PortraitNumber(Words.formatCount(lastYear), "in the last year").takeIf { lastYear > 0 },
        pages?.let { PortraitNumber(Words.formatCount(it), "pages a book") },
        days?.let { PortraitNumber(Words.formatCount(it), if (it == 1) "day a book" else "days a book") },
        PortraitNumber(Words.formatCount(completed), "series finished").takeIf { completed > 0 },
    )

    private fun lines() = listOfNotNull(
        genres.takeIf { it.isNotEmpty() }?.let { known -> PortraitLine("Top genres", known.joinToString(", ") { it.first }) },
        whenTheyRead()?.let { PortraitLine("When", it) },
        series()?.let { PortraitLine("Series", it) },
    )

    private fun whenTheyRead(): String? {
        val days = of("hours", "days")
        // Two days in seven are at a weekend: half of them is a lean.
        val weekends = days >= 7 && of("hours", "weekend_days") * 2L >= days
        return when {
            partOfDay != null -> partOfDay.mostly + if (weekends) ", weekends most of all" else ""
            weekends -> "Weekends most of all"
            days >= 5 -> "At all hours"
            else -> null
        }
    }

    /** Nothing when the numbers already say how many are finished. */
    private fun series(): String? = when {
        completed > 0 -> null
        started >= 2 && continued * 2L >= started -> "Sticks with a series: past book one in ${Words.formatCount(continued)} of ${Words.formatCount(started)}"
        started >= 3 -> "Series sampler: ${Words.formatCount(started)} started"
        books >= 5 && of("series", "books") * 4L < books -> "Mostly standalones"
        else -> null
    }

    private companion object {
        const val ENOUGH = 3
        const val MOST_GENRES = 3
    }
}
