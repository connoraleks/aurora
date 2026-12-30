package live.bookworms.app.data

import kotlinx.serialization.SerialName
import kotlinx.serialization.Serializable
import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.JsonElement
import kotlinx.serialization.json.JsonPrimitive
import live.bookworms.rules.AudioChapter
import live.bookworms.rules.FinishEstimate
import live.bookworms.rules.Rated
import live.bookworms.rules.Ratings
import live.bookworms.rules.Reviews
import live.bookworms.rules.TextChapter

/** A book of the catalog, for a page of one that isn't in your library (Reads.BOOK_PAGE_COLUMNS). */
@Serializable
data class BookRow(
    val id: String,
    val title: String,
    val subtitle: String? = null,
    val authors: List<String> = emptyList(),
    @SerialName("published_year") val publishedYear: Int? = null,
    @SerialName("page_count") val pageCount: Int? = null,
    @SerialName("series_name") val seriesName: String? = null,
    @SerialName("series_position") val seriesPosition: Double? = null,
    @SerialName("series_count") val seriesCount: Int? = null,
    @SerialName("series_slug") val seriesSlug: String? = null,
    @SerialName("cover_url") val coverUrl: String? = null,
    @SerialName("comic_kind") val comicKind: String? = null,
    @SerialName("issue_number") val issueNumber: String? = null,
    /** Set for a comic that came from the comic database, which then knows its kind. */
    @SerialName("metron_series_id") val metronSeriesId: String? = null,
)

/** What the website found out about a book. */
@Serializable
data class BookDetails(
    val description: String? = null,
    /** "open_library" or "google_books". */
    val descriptionSource: String? = null,
    val descriptionUrl: String? = null,
    val genres: List<Genre> = emptyList(),
    val publishedYear: Int? = null,
    val pageCount: Int? = null,
    val audioSeconds: Int? = null,
    val chapterCount: Int? = null,
    val awards: List<Award> = emptyList(),
) {
    @Serializable
    data class Genre(val slug: String, val label: String)

    /** One it won or was up for: "Won the Pulitzer Prize for Fiction, 2025". */
    @Serializable
    data class Award(val text: String, val won: Boolean, val award: String, val name: String, val category: String, val year: Int)
}

/** What readers here and elsewhere gave a book. */
@Serializable
data class BookRatings(val bookWorms: BookWorms? = null, val openLibrary: OpenLibrary? = null, val google: Google? = null) {
    /** [average] is null until three readers have rated it. */
    @Serializable
    data class BookWorms(val ratingsCount: Int, val average: Double? = null, val readers: Int = 0, val moods: List<String> = emptyList(), val pace: String? = null)

    @Serializable
    data class OpenLibrary(val average: Double, val count: Int, val wantToRead: Int? = null, val url: String? = null)

    @Serializable
    data class Google(val average: Double, val count: Int, val url: String? = null)

    val isEmpty: Boolean get() = bookWorms == null && openLibrary == null && google == null

    fun rated() = Ratings(
        bookWorms = bookWorms?.let { ours -> ours.average?.let { Rated(it, ours.ratingsCount) } },
        openLibrary = openLibrary?.let { Rated(it.average, it.count) },
        google = google?.let { Rated(it.average, it.count) },
    )
}

/** What the website works out from your log. [today] is your own day; [estimates] go by copy. */
@Serializable
data class ReadingStats(val today: String, val estimates: Map<String, FinishEstimate> = emptyMap())

/** A book's chapters, which its readers share. */
data class ChapterLists(
    val text: List<TextChapter> = emptyList(),
    val audio: List<AudioChapter> = emptyList(),
    val audioSeconds: Int? = null,
    /** Where a list came from: "epub", "audnexus" or "manual". */
    val textSource: String? = null,
    val audioSource: String? = null,
    val audibleAsin: String? = null,
)

enum class ChapterKind(val key: String) { Text("text"), Audio("audio") }

/** The issues in a comic's volume, and how many of them you've read. [total] is 0 when only the words are known. */
data class Collects(val label: String, val total: Int, val read: Int, /** Its number at the Grand Comics Database. */ val gcdId: String? = null)

/** One time you logged where you are. */
@Serializable
data class LogEvent(
    val id: Long,
    val format: String,
    val percent: Double,
    val page: Int? = null,
    @SerialName("position_seconds") val positionSeconds: Int? = null,
    @SerialName("chapter_label") val chapter: String? = null,
    val note: String? = null,
    @SerialName("created_at") val createdAt: String,
    val minutes: Int? = null,
)

/**
 * Where you are now. [copy] is set when the log also says something new about the copy itself: how
 * you read it, or how long it is.
 */
data class NewLog(
    val format: String,
    val percent: Double,
    val page: Int? = null,
    val positionSeconds: Int? = null,
    val chapter: String? = null,
    val note: String? = null,
    /** Time read. */
    val minutes: Int? = null,
    val copy: Copy? = null,
) {
    /** What stays null isn't known, and is left as it is. */
    data class Copy(val totalPages: Int? = null, val totalSeconds: Int? = null)
}

/** Something about a copy that only you decide. What you take away is written as null. */
sealed interface CopyChange {
    fun columns(): Map<String, JsonElement>

    /** The copy with this change. */
    fun on(row: ShelfRow): ShelfRow

    /** Half stars, 1 to 10. */
    data class Rating(val stars: Int?) : CopyChange {
        override fun columns() = mapOf("rating" to JsonPrimitive(stars))
        override fun on(row: ShelfRow) = row.copy(rating = stars)
    }

    data class Review(val stars: Int?, private val text: String?, val spoilers: Boolean, val moods: List<String>, val pace: String?) : CopyChange {
        private val words = text?.trim()?.take(Reviews.MAX_LENGTH)?.ifEmpty { null }

        override fun columns() = mapOf(
            "rating" to JsonPrimitive(stars),
            "review" to JsonPrimitive(words),
            "review_has_spoilers" to JsonPrimitive(spoilers),
            "moods" to JsonArray(moods.map(::JsonPrimitive)),
            "pace" to JsonPrimitive(pace),
        )

        override fun on(row: ShelfRow) = row.copy(rating = stars, review = words, reviewHasSpoilers = spoilers, moods = moods, pace = pace)

        companion object {
            /** What "Remove rating and review" saves. */
            val None = Review(null, null, false, emptyList(), null)
        }
    }

    data class Format(val format: String?) : CopyChange {
        override fun columns() = mapOf("format" to JsonPrimitive(format))
        override fun on(row: ShelfRow) = row.copy(format = format)
    }

    /** Null: the book's own. */
    data class Genre(val slug: String?) : CopyChange {
        override fun columns() = mapOf("own_genre" to JsonPrimitive(slug))
        override fun on(row: ShelfRow) = row.copy(ownGenre = slug)
    }

    /** Null: the book's own. An empty name: not in a series. */
    data class Series(val name: String?, val position: Double?) : CopyChange {
        override fun columns() = mapOf("own_series_name" to JsonPrimitive(name), "own_series_position" to JsonPrimitive(position))
        override fun on(row: ShelfRow) = row.copy(ownSeriesName = name, ownSeriesPosition = position)
    }

    data class SpoilerShield(val shown: Boolean) : CopyChange {
        override fun columns() = mapOf("spoiler_shield" to JsonPrimitive(shown))
        override fun on(row: ShelfRow) = row.copy(spoilerShield = shown)
    }
}

/** What somebody you can see made of a book, as the function book_reviews gives it. */
@Serializable
data class ReaderReview(
    val user: Person,
    val status: String,
    val rating: Int? = null,
    val review: String? = null,
    @SerialName("review_has_spoilers") val hasSpoilers: Boolean = false,
    val moods: List<String> = emptyList(),
    val pace: String? = null,
    /** You're reading it together: nothing of what they thought came along until you finish too. */
    val waits: Boolean = false,
    /** How far you are in it yourself, while your spoiler shield is on. */
    @SerialName("my_percent") val myPercent: Double? = null,
) {
    @Serializable
    data class Person(val id: String, val username: String, @SerialName("display_name") val displayName: String, @SerialName("avatar_url") val avatarUrl: String? = null)

    /** Somebody who only finished it says nothing about it. */
    val saysSomething: Boolean get() = waits || rating != null || !review.isNullOrEmpty() || moods.isNotEmpty() || pace != null
}

/** One audiobook at Audible. */
@Serializable
data class AudibleEdition(
    val asin: String,
    val title: String,
    val authors: List<String> = emptyList(),
    val narrators: List<String> = emptyList(),
    val runtimeSeconds: Int? = null,
)

/** The timer on your account, and the book it's timing. Times are the database's (Days.instant reads them). */
data class RunningTimer(
    val shelfId: String,
    val bookId: String,
    val title: String,
    val author: String?,
    val startedAt: String,
    val pausedAt: String?,
    val pausedSeconds: Int,
)

/** One edition's cover to choose from. [label] is its publisher, year and binding. */
@Serializable
data class CoverOption(val coverUrl: String, val label: String, val language: String? = null, val recommended: Boolean = false, val current: Boolean = false) {
    /** "Nova · 2010 · Spanish": the language only when it isn't English. */
    fun says(): String = if (language == null || language == "eng") label else "$label · ${LANGUAGES[language] ?: language}"
}

/** The website's names for the codes libraries use. */
private val LANGUAGES = mapOf(
    "spa" to "Spanish", "fre" to "French", "ger" to "German", "ita" to "Italian", "por" to "Portuguese", "dut" to "Dutch",
    "jpn" to "Japanese", "chi" to "Chinese", "kor" to "Korean", "rus" to "Russian", "pol" to "Polish",
)

/** The covers a book can have. [custom] when you picked one for your copy. */
@Serializable
data class CoverOptions(val options: List<CoverOption>, val custom: Boolean = false)
