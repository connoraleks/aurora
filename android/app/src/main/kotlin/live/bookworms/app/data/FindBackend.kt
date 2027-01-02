package live.bookworms.app.data

import kotlinx.serialization.json.JsonObject
import live.bookworms.rules.Author
import live.bookworms.rules.BookGift
import live.bookworms.rules.BookSeries
import live.bookworms.rules.ComicIssue
import live.bookworms.rules.ComicSeries
import live.bookworms.rules.Dismissal
import live.bookworms.rules.FoundBook
import live.bookworms.rules.GetACopy
import live.bookworms.rules.Suggestion
import live.bookworms.rules.SuggestionRow

/**
 * Everything the app asks to find books and put them in your library. The website answers for the
 * outside catalogs, so both apps find and suggest the same ones.
 *
 * Whatever goes wrong comes out as a [BackendError]. A catalog that isn't answering is one of those,
 * and never an empty list.
 */
interface FindBackend {
    /** [quick] asks only for what's known at once, to show until the whole answer is there. */
    suspend fun searchBooks(query: String, quick: Boolean = false): List<FoundBook>
    suspend fun searchAuthors(query: String): List<Author>

    /** The address of a photo of each, null when there's none. One it can't tell now is left out. */
    suspend fun authorPhotos(names: List<String>): Map<String, String?>
    suspend fun searchComics(query: String): FoundComics

    /** Series of books that fit. A catalog that isn't answering makes it shorter. */
    suspend fun searchSeries(query: String): List<BookSeries>
    suspend fun seriesBooks(name: String, author: String?): SeriesAnswer

    suspend fun authorPage(name: String, key: String?): AuthorAnswer
    suspend fun setFavoriteAuthor(name: String, favorite: Boolean)

    /** Finds or makes the book's place in the catalog everybody shares. Answers its id. */
    suspend fun addToCatalog(book: FoundBook): String

    /** Puts a book in your library and answers its copy's id. One that's there already is left as it is, and that's null. */
    suspend fun shelve(bookId: String, status: String, pages: Int?): String?

    /** Mends the covers of your books nobody looked at yet, such as an imported one's. Answers how many changed. */
    suspend fun refreshCovers(): Int

    /** [quick] is the short answer Home shows. */
    suspend fun discover(quick: Boolean = false, genre: String? = null, length: String? = null): List<SuggestionRow>
    suspend fun moreLike(book: MoreLike): List<SuggestionRow>
    suspend fun dismiss(item: Suggestion, why: Dismissal)

    /** Undo after [dismiss]: it may come back, and Discover learns nothing from it. */
    suspend fun bringBack(key: String)
    suspend fun taste(): Taste
    suspend fun saveTaste(taste: Taste)

    suspend fun awards(): List<AwardSummary>

    /** Left out, [category] and [decade] are the website's first choice. */
    suspend fun award(slug: String, category: String? = null, winners: Boolean = false, decade: Int? = null): AwardAnswer

    /** Null for a book there's nothing to say about, such as a comic. With [print], also where a printed edition is sold in the US. */
    suspend fun copies(bookId: String, print: Boolean = false): GetACopy?

    /** How to send a friend the printed edition of a book they want. Null when it isn't on their list, or you aren't friends. An error when nobody could say. */
    suspend fun gift(bookId: String, username: String): BookGift?

    /** Your latest vote, open or over. Null when you never asked. */
    suspend fun pickVote(): PickVote?
    suspend fun startPickVote(books: List<String>, hours: Int): PickVote
    suspend fun closePickVote(code: String)
    suspend fun deletePickVote(code: String)

    /** Finds or makes an issue's place in the catalog, with its details. */
    suspend fun addComic(issue: ComicIssue): AddedComic

    /** [page] starts at 1. */
    suspend fun comicIssues(series: ComicSeries, page: Int): ComicPage

    /** Adds a run's issues, all of them or up to [through], and answers how many changed. */
    suspend fun addSeries(series: ComicSeries, status: String, through: Double? = null, finishedOn: String? = null): Int

    suspend fun imports(): Imports
    suspend fun readExport(name: String, file: ByteArray): ReadExport
    suspend fun startImport(source: ImportSource, fileName: String, total: Int): String

    /** At most 25 rows at a time. The same rows twice add nothing twice. */
    suspend fun importRows(importId: String, rows: List<JsonObject>, wantToRead: Boolean, reviews: Boolean): ImportCount
    suspend fun finishImport(importId: String)
    suspend fun undoImport(importId: String)

    /** Keeps the match, or uses the export's own details instead. */
    suspend fun resolveCheck(id: String, keep: Boolean)
}
