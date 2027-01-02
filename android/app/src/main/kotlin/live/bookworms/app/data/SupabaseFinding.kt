package live.bookworms.app.data

import io.github.jan.supabase.postgrest.from
import io.github.jan.supabase.postgrest.query.Columns
import java.time.Duration
import java.time.Instant
import java.time.LocalDate
import kotlin.time.Duration.Companion.seconds
import kotlinx.serialization.Serializable
import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.JsonElement
import kotlinx.serialization.json.JsonNull
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.add
import kotlinx.serialization.json.buildJsonArray
import kotlinx.serialization.json.buildJsonObject
import kotlinx.serialization.json.decodeFromJsonElement
import kotlinx.serialization.json.encodeToJsonElement
import kotlinx.serialization.json.jsonArray
import kotlinx.serialization.json.jsonObject
import kotlinx.serialization.json.jsonPrimitive
import kotlinx.serialization.json.put
import kotlinx.serialization.json.putJsonObject
import live.bookworms.rules.Author
import live.bookworms.rules.BookGift
import live.bookworms.rules.BookSeries
import live.bookworms.rules.ComicIssue
import live.bookworms.rules.ComicSeries
import live.bookworms.rules.Dismissal
import live.bookworms.rules.FoundBook
import live.bookworms.rules.Genres
import live.bookworms.rules.GetACopy
import live.bookworms.rules.PickVotes
import live.bookworms.rules.Suggestion
import live.bookworms.rules.SuggestionRow

/** Finding and adding books, at the website and at the database: the same questions and changes as the iPhone app's. */
internal class SupabaseFinding(private val door: SupabaseDoor, private val website: Website) : FindBackend {
    private val client = door.client
    private val json = door.json

    /** A list of the answer. One entry this version can't read doesn't cost the others. */
    private inline fun <reified T> JsonElement.list(name: String): List<T> = door.readable(jsonObject.getValue(name).jsonArray)

    // Search

    override suspend fun searchBooks(query: String, quick: Boolean): List<FoundBook> = door.asked {
        val words = "q" to query.trim()
        // The quick half is only worth having quickly.
        val answer = if (quick) website.get("books/search", words, "suggest" to "1", within = 3.seconds) else website.get("books/search", words)
        answer.list("results")
    }

    override suspend fun searchAuthors(query: String): List<Author> = door.asked { website.get("authors/search", "q" to query.trim()).list("results") }

    override suspend fun authorPhotos(names: List<String>): Map<String, String?> = door.asked {
        json.decodeFromJsonElement(website.get("authors/portraits", *names.map { "name" to it }.toTypedArray()).jsonObject.getValue("portraits"))
    }

    override suspend fun searchComics(query: String): FoundComics = door.asked {
        website.get("comics/search", "q" to query.trim()).let { FoundComics(it.list("series"), it.list("issues")) }
    }

    override suspend fun searchSeries(query: String): List<BookSeries> = door.asked { website.get("series/search", "q" to query.trim()).list("results") }

    override suspend fun seriesBooks(name: String, author: String?): SeriesAnswer = door.asked {
        json.decodeFromJsonElement(website.get("series/books", *named("name" to name, "author" to author)))
    }

    // Authors

    override suspend fun authorPage(name: String, key: String?): AuthorAnswer = door.asked {
        json.decodeFromJsonElement(website.get("authors/books", *named("name" to name, "all" to "1", "key" to key)))
    }

    override suspend fun setFavoriteAuthor(name: String, favorite: Boolean) = door.asked {
        website.post("authors/favorite", buildJsonObject {
            put("name", name)
            put("favorite", favorite)
        })
        Unit
    }

    // Adding

    override suspend fun addToCatalog(book: FoundBook): String = door.signedIn {
        val known = buildJsonObject {
            put("p_title", book.title)
            put("p_authors", names(book.authors))
            book.subtitle?.let { put("p_subtitle", it) }
            book.coverUrl?.let { put("p_cover_url", it) }
            book.publishedYear?.let { put("p_published_year", it) }
            book.pageCount?.let { put("p_page_count", it) }
            book.isbn13?.let { put("p_isbn13", it) }
            book.openLibraryId?.let { put("p_open_library_id", it) }
            book.googleBooksId?.let { put("p_google_books_id", it) }
        }
        json.parseToJsonElement(door.call("upsert_book", known)).jsonPrimitive.content
    }

    override suspend fun shelve(bookId: String, status: String, pages: Int?): String? = door.signedIn {
        val row = buildJsonObject {
            put("book_id", bookId)
            put("status", status)
            put("total_pages", pages)
            if (status == "finished") {
                put("progress_percent", 100)
                put("finished_on", LocalDate.now().toString())
            }
        }
        // Only a row that was really added comes back.
        val added = client.from("user_books").upsert(row) {
            onConflict = "user_id,book_id"
            ignoreDuplicates = true
            select(Columns.raw("id"))
        }.data
        door.rows(added).firstOrNull()?.jsonObject?.getValue("id")?.jsonPrimitive?.content
    }

    @Serializable
    private data class Mended(val checked: Int, val updated: Int, val more: Boolean = false)

    override suspend fun refreshCovers(): Int = door.asked {
        var changed = 0
        // A batch at a time, and never on and on.
        for (batch in 1..12) {
            val mended = json.decodeFromJsonElement<Mended>(website.post("books/refresh-covers", NOTHING))
            changed += mended.updated
            if (!mended.more || mended.checked == 0) break
        }
        changed
    }

    // Discover

    override suspend fun discover(quick: Boolean, genre: String?, length: String?): List<SuggestionRow> = door.asked {
        website.get("discover", *named("quick" to "1".takeIf { quick }, "genre" to genre, "length" to length)).list("rows")
    }

    override suspend fun moreLike(book: MoreLike): List<SuggestionRow> = door.asked {
        val authors = book.authors.take(3).map { "author" to it }
        website.get("discover/more", *named("title" to book.title, "book" to book.bookId, "ol" to book.openLibraryId), *authors.toTypedArray()).list("rows")
    }

    override suspend fun dismiss(item: Suggestion, why: Dismissal) = door.signedIn {
        client.from("discovery_dismissals").upsert(buildJsonObject {
            put("item_key", item.key)
            put("title", item.candidate.title)
            put("authors", names(item.candidate.authors))
            put("until", if (why.later) Instant.now().plus(A_MONTH).toString() else null)
            put("reason", why.reason)
            put("genres", names(item.genres.filter { Genres.label(it) != null }.take(6)))
            put("pages", item.pageCount.takeIf { why == Dismissal.TooLong })
        }) { onConflict = "user_id,item_key" }
        Unit
    }

    override suspend fun bringBack(key: String) = door.signedIn {
        client.from("discovery_dismissals").delete { filter { eq("item_key", key) } }
        Unit
    }

    override suspend fun taste(): Taste = door.signedIn { me ->
        door.rows(client.from("reader_tastes").select(Columns.raw("genres, avoid_genres, max_pages, loved")) { filter { eq("user_id", me) } }.data)
            .firstOrNull()?.let { json.decodeFromJsonElement<Taste>(it) } ?: Taste()
    }

    override suspend fun saveTaste(taste: Taste) = door.signedIn {
        client.from("reader_tastes").upsert(buildJsonObject {
            put("genres", names(taste.genres))
            put("avoid_genres", names(taste.avoid))
            put("max_pages", taste.maxPages)
            put("loved", JsonArray(taste.loved.map(::kept)))
        }) { onConflict = "user_id" }
        Unit
    }

    /** A loved book as it's kept: what the catalog knows of it, and nothing about you. */
    private fun kept(book: FoundBook): JsonObject {
        val known = json.encodeToJsonElement(book.copy(shelf = null, knownReaders = 0, bookId = null)).jsonObject
        return JsonObject(known + mapOf("title" to JsonPrimitive(book.title), "authors" to names(book.authors)))
    }

    // Awards

    override suspend fun awards(): List<AwardSummary> = door.asked { website.get("awards").list("awards") }

    override suspend fun award(slug: String, category: String?, winners: Boolean, decade: Int?): AwardAnswer = door.asked {
        json.decodeFromJsonElement(website.get("awards/$slug", *named("view" to if (winners) "winners" else "years", "category" to category, "decade" to decade?.toString())))
    }

    // Where to get a copy

    override suspend fun copies(bookId: String, print: Boolean): GetACopy? = door.asked {
        // The US store's answer may carry our code, and says so under the row.
        website.get("books/$bookId/copies", *if (print) arrayOf("print" to "1", "storefront" to "USA") else emptyArray()).jsonObject["card"]?.takeIf { it != JsonNull }?.let { json.decodeFromJsonElement<GetACopy>(it) }
    }

    override suspend fun gift(bookId: String, username: String): BookGift? = door.asked {
        website.find("books/$bookId/gift", "to" to username, "print" to "1", "storefront" to "USA")?.let { json.decodeFromJsonElement<BookGift>(it.jsonObject.getValue("gift")) }
    }

    // Help me pick

    override suspend fun pickVote(): PickVote? = door.signedIn {
        json.parseToJsonElement(door.call("my_pick_vote")).takeIf { it != JsonNull }?.let { json.decodeFromJsonElement<PickVote>(it) }
    }

    override suspend fun startPickVote(books: List<String>, hours: Int): PickVote = inWords {
        json.decodeFromString(door.call("start_pick_vote", buildJsonObject {
            put("p_books", names(books))
            put("p_hours", hours)
        }))
    }

    override suspend fun closePickVote(code: String) = inWords { door.call("close_pick_vote", buildJsonObject { put("p_code", code) }).let {} }

    override suspend fun deletePickVote(code: String) = inWords { door.call("delete_pick_vote", buildJsonObject { put("p_code", code) }).let {} }

    /** The database's refusals of a vote, as sentences. */
    private suspend fun <T> inWords(work: suspend () -> T): T = try {
        door.signedIn { work() }
    } catch (e: BackendError) {
        throw PickVotes.problem(e.message.orEmpty())?.let { BackendError(e.status, e.code, e.message.orEmpty(), forReader = it) } ?: e
    }

    // Comics

    @Serializable
    private data class CollectsRow(val label: String, val total: Int = 0, val read: Int = 0, val gcdId: String? = null)

    @Serializable
    private data class AddedRow(val bookId: String, val pageCount: Int? = null, val collects: CollectsRow? = null)

    override suspend fun addComic(issue: ComicIssue): AddedComic = door.asked {
        val answer = website.post("comics/add", buildJsonObject {
            put("metronId", issue.metronId)
            put("metronSeriesId", issue.metronSeriesId)
            put("seriesName", issue.seriesName)
            put("number", issue.number)
            put("position", issue.position)
            put("title", issue.title)
            put("coverUrl", issue.coverUrl)
            put("publishedYear", issue.publishedYear)
            put("kind", issue.kind)
        })
        json.decodeFromJsonElement<AddedRow>(answer).let { row -> AddedComic(row.bookId, row.pageCount, row.collects?.run { Collects(label, total, read, gcdId) }) }
    }

    override suspend fun comicIssues(series: ComicSeries, page: Int): ComicPage = door.asked {
        val answer = website.get("comics/series/${series.metronSeriesId}", "name" to series.name, "kind" to series.kind, "page" to "$page")
        ComicPage(
            issues = answer.list("issues"),
            hasMore = answer.jsonObject["hasMore"] == JsonPrimitive(true),
            inTrades = (answer.jsonObject["inTrades"] as? JsonObject)?.mapValues { it.value.jsonPrimitive.content }.orEmpty(),
        )
    }

    override suspend fun addSeries(series: ComicSeries, status: String, through: Double?, finishedOn: String?): Int = door.asked {
        val answer = website.post("comics/catch-up", buildJsonObject {
            put("metronSeriesId", series.metronSeriesId)
            put("seriesName", series.name)
            put("kind", series.kind)
            put("status", status)
            through?.let { put("through", it) }
            finishedOn?.let { put("finishedOn", it) }
        })
        answer.jsonObject.getValue("marked").jsonPrimitive.content.toInt()
    }

    // Bringing a library in

    override suspend fun imports(): Imports = door.asked { website.get("imports", within = IMPORT).let { Imports(it.list("imports"), it.list("checks")) } }

    override suspend fun readExport(name: String, file: ByteArray): ReadExport = door.asked {
        val answer = website.post("imports/parse", file, "sources" to "all", "audible" to "1", "name" to name.take(200), within = IMPORT).jsonObject
        ReadExport(
            source = answer.getValue("source").jsonPrimitive.content.let { ImportSource.of(it) ?: throw BackendError(200, "unreadable", "An export from a place this version doesn't know") },
            summary = json.decodeFromJsonElement(answer.getValue("summary")),
            skipped = (answer["skipped"] as? JsonPrimitive)?.content?.toIntOrNull() ?: 0,
            rows = answer.getValue("rows").jsonArray.map { it.jsonObject },
        )
    }

    override suspend fun startImport(source: ImportSource, fileName: String, total: Int): String = door.asked {
        website.post("imports", buildJsonObject {
            put("source", source.key)
            put("fileName", fileName.take(200))
            put("total", total)
        }, within = IMPORT).jsonObject.getValue("id").jsonPrimitive.content
    }

    override suspend fun importRows(importId: String, rows: List<JsonObject>, wantToRead: Boolean, reviews: Boolean): ImportCount = door.asked {
        json.decodeFromJsonElement(website.post("imports/$importId/rows", buildJsonObject {
            put("rows", JsonArray(rows))
            putJsonObject("options") {
                put("wantToRead", wantToRead)
                put("reviews", reviews)
            }
        }, within = IMPORT))
    }

    override suspend fun finishImport(importId: String) = door.asked { website.post("imports/$importId/finish", NOTHING, within = IMPORT).let {} }

    override suspend fun undoImport(importId: String) = door.asked { website.post("imports/$importId/undo", NOTHING, within = IMPORT).let {} }

    override suspend fun resolveCheck(id: String, keep: Boolean) = door.asked {
        website.post("imports/checks/$id", buildJsonObject { put("action", if (keep) "confirm" else "original") }, within = IMPORT).let {}
    }

    private fun names(all: List<String>) = buildJsonArray { all.forEach { add(it) } }

    /** Only the ones there's something to say for. */
    private fun named(vararg all: Pair<String, String?>): Array<Pair<String, String>> = all.mapNotNull { (name, value) -> value?.let { name to it } }.toTypedArray()

    private companion object {
        val NOTHING = JsonObject(emptyMap())
        val A_MONTH: Duration = Duration.ofDays(30)

        /** The website matches each book of a batch before it answers. */
        val IMPORT = 120.seconds
    }
}
