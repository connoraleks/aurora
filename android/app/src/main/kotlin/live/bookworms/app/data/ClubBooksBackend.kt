package live.bookworms.app.data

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
}
