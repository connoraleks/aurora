package live.bookworms.app.data

import live.bookworms.rules.ClubPastBooks
import live.bookworms.rules.ReadWhen

/** One of the library that a club read before it came here. */
data class PastBook(val bookId: String, val read: ReadWhen)

/** What a club reads, for who looks after it. A change that isn't yours to make is [ClubCareBackend.NOT_YOURS]. Days are as the database writes them. */
interface ClubBooksBackend {
    /** It's what the club reads now, to be finished [finishBy] that day, and the one before it is finished. Nothing happens to one it reads already. */
    suspend fun startClubBook(clubBookId: String, finishBy: String?)

    suspend fun finishClubBook(clubId: String, clubBookId: String)

    /** One of the library is the club's too: what it reads [now], or up next. Up next never takes what it reads now off its place. */
    suspend fun chooseClubBook(clubId: String, bookId: String, now: Boolean)

    /** Takes one off that's up next. */
    suspend fun dropClubBook(clubId: String, clubBookId: String)

    suspend fun setClubFinishDay(clubBookId: String, day: String?)

    /** Null also when the club has no such book anymore. */
    suspend fun clubFinishDay(clubBookId: String): String?

    /** Puts these of the library on the shelf of what it read, at most [ClubPastBooks.AT_ONCE], and tells nobody. One the club has in any edition stays as it is, but one that's up next moves over. So asking twice is harmless. Says how many weren't there yet. */
    suspend fun addPastBooks(clubId: String, books: List<PastBook>): Int

    /** When it read one it finished. */
    suspend fun setReadWhen(clubId: String, clubBookId: String, read: ReadWhen)

    /** One it finished is its favorite, in place of the one before. Or [on] no longer. */
    suspend fun setFavorite(clubBookId: String, on: Boolean)

    /** Takes one off that it finished, with its discussion. */
    suspend fun removeFinished(clubId: String, clubBookId: String)
}
