package live.bookworms.app.data

import java.time.Instant
import java.time.OffsetDateTime
import kotlinx.serialization.SerialName
import kotlinx.serialization.Serializable
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import live.bookworms.rules.Author
import live.bookworms.rules.ComicIssue
import live.bookworms.rules.ComicSeries
import live.bookworms.rules.FoundBook
import live.bookworms.rules.PickVoteBook
import live.bookworms.rules.Suggestion
import live.bookworms.rules.SuggestionRow

data class FoundComics(val series: List<ComicSeries> = emptyList(), val issues: List<ComicIssue> = emptyList())

/** A series' page, as far as the catalogs go. */
@Serializable
data class SeriesAnswer(
    /** Who wrote it, when the catalogs know. */
    val author: String? = null,
    /** In reading order, each as a search finds it. */
    val books: List<FoundBook> = emptyList(),
)

/** An author's page as the website puts it together. */
@Serializable
data class AuthorAnswer(
    /** Null when the catalog doesn't know them. */
    val author: Author? = null,
    val bio: String? = null,
    /** Their books, most read first. */
    val books: List<FoundBook> = emptyList(),
    val friends: Friends? = null,
    /** One of the favorites on your page. Null when it isn't known. */
    val favorite: Boolean? = null,
) {
    /** The friends who read them, whose reading you may see. */
    @Serializable
    data class Friends(val people: List<Friend> = emptyList(), val line: String)

    @Serializable
    data class Friend(val id: String, @SerialName("display_name") val name: String, @SerialName("avatar_url") val avatarUrl: String? = null)
}

/** The book "More like this" starts from. */
@Serializable
data class MoreLike(val title: String, val authors: List<String>, val bookId: String? = null, val openLibraryId: String? = null) {
    constructor(item: Suggestion) : this(item.candidate.title, item.candidate.authors, item.bookId, item.candidate.openLibraryId)
}

/** "Tune your picks": your own answers, which nobody else sees. */
@Serializable
data class Taste(
    val genres: List<String> = emptyList(),
    @SerialName("avoid_genres") val avoid: List<String> = emptyList(),
    @SerialName("max_pages") val maxPages: Int? = null,
    val loved: List<FoundBook> = emptyList(),
)

/** One award on the list of them. */
@Serializable
data class AwardSummary(
    val slug: String,
    val name: String,
    val about: String,
    /** The heading it goes under. */
    val group: String,
    val latest: Latest? = null,
    val read: Int = 0,
    val total: Int = 0,
) {
    @Serializable
    data class Latest(val year: Int, val item: Suggestion)
}

/** One award: a decade of winners and nominees year by year, or every winner by decade. */
@Serializable
data class AwardAnswer(
    val name: String,
    val about: String,
    val site: String,
    val category: String,
    val decade: Int,
    val categories: List<Category> = emptyList(),
    val decades: List<Int> = emptyList(),
    val read: Int = 0,
    val total: Int = 0,
    val rows: List<SuggestionRow> = emptyList(),
) {
    @Serializable
    data class Category(val slug: String, val name: String)
}

/** Your "Help me pick", open or over. */
@Serializable
data class PickVote(
    val code: String,
    val name: String = "",
    @SerialName("closes_at") val closesAt: String,
    val closed: Boolean,
    val total: Int = 0,
    val books: List<PickVoteBook> = emptyList(),
) {
    val closes: Instant? get() = runCatching { OffsetDateTime.parse(closesAt).toInstant() }.getOrNull()
}

/** What came of adding a comic: its place in the catalog, and for a volume how much of it you read as issues. */
data class AddedComic(val bookId: String, val pageCount: Int? = null, val collects: Collects? = null)

data class ComicPage(
    val issues: List<ComicIssue>,
    val hasMore: Boolean = false,
    /** The issues a volume in your library already has, with that volume's title. */
    val inTrades: Map<String, String> = emptyMap(),
)

/** Where an export came from. The website works it out from the file. */
enum class ImportSource(val key: String, val label: String) {
    Goodreads("goodreads", "Goodreads"), StoryGraph("storygraph", "StoryGraph"), Hardcover("hardcover", "Hardcover"), Audible("audible", "Audible");

    companion object {
        fun of(key: String): ImportSource? = entries.find { it.key == key }
    }
}

/** An export the website read. Its rows go back a few at a time, as they came. */
data class ReadExport(val source: ImportSource, val summary: Summary, val skipped: Int, val rows: List<JsonObject>) {
    @Serializable
    data class Summary(val total: Int, val finished: Int, val reading: Int, val wantToRead: Int, val didNotFinish: Int, val reviews: Int, val shelves: Int)

    /** The rows that go, with your choice about the books you only want to read. */
    fun sent(wantToRead: Boolean): List<JsonObject> = if (wantToRead) rows else rows.filter { (it["status"] as? JsonPrimitive)?.content != "want_to_read" }
}

@Serializable
data class ImportCount(val added: Int = 0, val merged: Int = 0, val unsure: Int = 0, val failed: Int = 0) {
    operator fun plus(other: ImportCount) = ImportCount(added + other.added, merged + other.merged, unsure + other.unsure, failed + other.failed)
}

@Serializable
data class ImportRecord(
    val id: String,
    val source: String,
    @SerialName("file_name") val fileName: String? = null,
    val added: Int = 0,
    val merged: Int = 0,
    @SerialName("created_at") val createdAt: String,
    @SerialName("undone_at") val undoneAt: String? = null,
) {
    val sourceLabel: String get() = ImportSource.of(source)?.label ?: source.replaceFirstChar(Char::uppercase)
}

/** An imported book matched by its title and author alone, for you to look at. */
@Serializable
data class ImportCheck(val id: String, @SerialName("import_original") val original: Original? = null, val book: Book) {
    @Serializable
    data class Original(val title: String? = null, val authors: List<String>? = null)

    @Serializable
    data class Book(
        val id: String,
        val title: String,
        val authors: List<String> = emptyList(),
        @SerialName("cover_url") val coverUrl: String? = null,
        @SerialName("published_year") val publishedYear: Int? = null,
    )
}

data class Imports(val imports: List<ImportRecord> = emptyList(), val checks: List<ImportCheck> = emptyList())
