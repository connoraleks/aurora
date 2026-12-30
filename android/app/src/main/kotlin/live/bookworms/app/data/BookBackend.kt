package live.bookworms.app.data

import java.time.ZoneId
import kotlinx.serialization.json.JsonElement
import live.bookworms.rules.ReportReason

/**
 * Everything the app asks and saves about a book. A copy is one book in your library
 * ([ShelfRow.id]); a book is the catalog's, which everybody shares ([ShelfRow.bookId]).
 *
 * Whatever goes wrong comes out as a [BackendError]. "Not there" is null or an empty list, and is
 * never what a failure looks like.
 */
interface BookBackend {
    suspend fun book(bookId: String): BookRow?

    /** Its description, genres and length, which the website looks up the first time anybody opens the book. */
    suspend fun details(bookId: String): BookDetails?
    suspend fun ratings(bookId: String): BookRatings

    /** When you'll finish what you're reading, by the days of [zone]. */
    suspend fun stats(zone: ZoneId): ReadingStats
    suspend fun chapters(bookId: String): ChapterLists

    /** What a comic's volume collects, or null for every other book. */
    suspend fun collects(bookId: String): Collects?

    /** What others you can see made of a book, the latest first. */
    suspend fun readerReviews(bookId: String): List<ReaderReview>

    /** Tells the people who run Book Worms about a person, for a [reason] of [ReportReason]. Twice is the same as once. */
    suspend fun report(userId: String, reason: ReportReason, details: String?)

    /** Your copies only you can see. */
    suspend fun privateIds(): Set<String>

    /** Your latest 50 entries for a copy, the latest first. */
    suspend fun log(shelfId: String): List<LogEvent>
    suspend fun saveLog(shelfId: String, log: NewLog)
    suspend fun deleteLog(id: Long)

    /** How a copy stands now, to go back to with [undo]. Ask before the change. */
    suspend fun undoPoint(shelfId: String): JsonElement?
    suspend fun undo(shelfId: String, point: JsonElement)

    suspend fun setStatus(shelfId: String, status: String)

    /** Read before today: on [day] (YYYY-MM-DD), or on a day you don't remember. Counts no reading time. */
    suspend fun finishEarlier(shelfId: String, day: String?)
    suspend fun saveCopy(shelfId: String, changes: List<CopyChange>)
    suspend fun setPrivate(shelfId: String, on: Boolean)
    suspend fun removeCopy(shelfId: String)

    suspend fun addedByMe(bookId: String): Boolean
    suspend fun setComicKind(bookId: String, kind: String)

    /** Audible's editions for some words, or for a link to one. */
    suspend fun findAudible(bookId: String, words: String): List<AudibleEdition>

    /** Keeps an edition's chapter times with the book, for everybody. */
    suspend fun useAudible(bookId: String, asin: String)

    /** Keeps a typed list, one chapter a line. An empty one clears it. Answers how many there are. */
    suspend fun saveChapters(bookId: String, kind: ChapterKind, lines: String, totalPages: Int?, audioLength: String?): Int

    /** Every edition's cover for a book, best first. */
    suspend fun coverOptions(bookId: String): List<CoverOption>

    /** What your copy shows from now on, or null for the book's own cover. */
    suspend fun chooseCover(bookId: String, coverUrl: String?)

    /** Keeps a picture of yours and answers its address. Your copy doesn't show it until it's chosen. */
    suspend fun uploadCover(bookId: String, jpeg: ByteArray): String

    /** Removes the pictures of yours that no book of yours shows. */
    suspend fun tidyCovers()

    suspend fun timer(): RunningTimer?
    suspend fun startTimer(shelfId: String)
    suspend fun pauseTimer()
    suspend fun resumeTimer()
    suspend fun discardTimer()

    /** The key of the FinishMoment you chose, or null before you did. */
    suspend fun finishMoment(): String?
    suspend fun saveFinishMoment(key: String)
}
