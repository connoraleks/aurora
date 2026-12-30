package live.bookworms.app.data

import kotlinx.serialization.SerialName
import kotlinx.serialization.Serializable
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.contentOrNull
import live.bookworms.rules.AuthorCopy
import live.bookworms.rules.Genres
import live.bookworms.rules.SeriesSource
import live.bookworms.rules.ShelfBook
import live.bookworms.rules.TitleSeries

/** A copy in your library, as the database sends it (Reads.MY_SHELF_COLUMNS). */
@Serializable
data class ShelfRow(
    val id: String,
    val status: String,
    @SerialName("progress_percent") val percent: Double = 0.0,
    @SerialName("updated_at") val updatedAt: String,
    @SerialName("finished_on") val finishedOn: String? = null,
    /** Half stars: 1 to 10. */
    val rating: Int? = null,
    /** The cover you picked for this copy. */
    @SerialName("cover_url") val ownCoverUrl: String? = null,
    val book: Book,
    /** How you read it: a key of [live.bookworms.rules.Format]. */
    val format: String? = null,
    @SerialName("total_pages") val totalPages: Int? = null,
    @SerialName("total_seconds") val totalSeconds: Int? = null,
    @SerialName("spoiler_shield") val spoilerShield: Boolean = false,
    @SerialName("started_on") val startedOn: String? = null,
    val review: String? = null,
    @SerialName("review_has_spoilers") val reviewHasSpoilers: Boolean = false,
    val moods: List<String> = emptyList(),
    val pace: String? = null,
    /** Yours win over the book's. */
    @SerialName("own_series_name") val ownSeriesName: String? = null,
    @SerialName("own_series_position") val ownSeriesPosition: Double? = null,
    @SerialName("own_genre") val ownGenre: String? = null,
    @SerialName("last_active_at") val lastActiveAt: String? = null,
    /** Where you put it on its status' or year's shelf, and on the one Read shelf. 0 is nowhere. */
    @SerialName("library_position") val libraryPlace: Int = 0,
    @SerialName("read_position") val readPlace: Int = 0,
    /** The stack of yours it's in, and where you put it there. 0 is nowhere. */
    @SerialName("stack_id") val stackId: String? = null,
    @SerialName("stack_position") val stackPlace: Int = 0,
) {
    @Serializable
    data class Book(
        val id: String,
        val title: String,
        val authors: List<String> = emptyList(),
        @SerialName("cover_url") val coverUrl: String? = null,
        val subtitle: String? = null,
        @SerialName("published_year") val publishedYear: Int? = null,
        @SerialName("page_count") val pageCount: Int? = null,
        @SerialName("series_name") val seriesName: String? = null,
        @SerialName("series_position") val seriesPosition: Double? = null,
        @SerialName("series_count") val seriesCount: Int? = null,
        val isbn13: String? = null,
        @SerialName("comic_kind") val comicKind: String? = null,
        val subjects: List<String> = emptyList(),
        /** The catalog's number for its series, which comes as text or as a number. */
        @SerialName("hardcover_series_id") val series: JsonPrimitive? = null,
        /** When its genres were looked up. */
        @SerialName("subjects_checked_at") val subjectsCheckedAt: String? = null,
    ) {
        val seriesId: String? get() = series?.contentOrNull

        /** Nobody asked the catalog what genre it is. A comic has one without asking. */
        val needsGenre: Boolean get() = comicKind == null && subjectsCheckedAt == null && subjects.isEmpty()
    }

    val bookId: String get() = book.id

    /** Your own pick, else the book's. */
    val coverUrl: String? get() = ownCoverUrl ?: book.coverUrl

    /** What it knows about its series. [named] is the one it's named after, by [live.bookworms.rules.Series.byTitle]. */
    fun seriesSource(named: TitleSeries? = null) =
        SeriesSource(book.title, book.subtitle, book.authors, book.seriesName, book.seriesPosition, book.seriesCount, ownSeriesName, ownSeriesPosition, named)

    /** This copy as its shelf in the Library sorts it. */
    fun shelfBook(named: TitleSeries? = null) = ShelfBook(
        id, status, updatedAt, finishedOn, seriesSource(named), rating, percent, libraryPlace, readPlace, book.comicKind, Genres.of(ownGenre, book.subjects, book.comicKind), stackId, stackPlace,
    )

    /** One that goes to another shelf leaves its place and its stack behind, as at the database. */
    fun on(status: String) = if (status == this.status) this else copy(status = status, libraryPlace = 0, readPlace = 0, stackId = null, stackPlace = 0)

    /** This copy as an author's and a series' page sort it. */
    fun authorCopy() = AuthorCopy(id, status, rating, bookId, coverUrl, totalPages ?: book.pageCount, book.publishedYear, seriesSource())
}

/** Your name and picture. [filterProfanity] covers swear words in what others write. */
@Serializable
data class Me(
    @SerialName("display_name") val displayName: String,
    val username: String,
    @SerialName("avatar_url") val avatarUrl: String? = null,
    @SerialName("filter_profanity") val filterProfanity: Boolean = true,
)

/** Night, Paper or the phone's own, and the glow behind every page. Somebody who never chose has these. */
@Serializable
data class Look(
    val theme: String = "night",
    @SerialName("backdrop_style") val backdropStyle: String = "cover",
    @SerialName("backdrop_intensity") val backdropIntensity: Int = 100,
)

/** The theme on your page, and whether the app wears it too. */
@Serializable
data class SavedTheme(
    val backdrop: String? = null,
    val accent: String? = null,
    @SerialName("heading_font") val font: String? = null,
    @SerialName("accent_color") val accentColor: String? = null,
    @SerialName("backdrop_color") val backdropColor: String? = null,
    @SerialName("card_style") val cards: String? = null,
    @SerialName("card_color") val cardColor: String? = null,
    @SerialName("app_wide") val appWide: Boolean = true,
)

/** A book a theme glows with. */
@Serializable
data class GlowBook(
    val id: String,
    val title: String,
    @SerialName("cover_url") val coverUrl: String? = null,
)
