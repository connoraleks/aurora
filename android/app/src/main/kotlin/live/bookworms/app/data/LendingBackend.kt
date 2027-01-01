package live.bookworms.app.data

import live.bookworms.rules.Borrowing
import live.bookworms.rules.FreeToSend
import live.bookworms.rules.FriendCopy
import live.bookworms.rules.MyCopy

/**
 * Paper books and comics friends lend each other. The database decides who sees which copy, who gets it next and
 * whose progress shows. Its no comes with words for the reader.
 */
interface LendingBackend {
    /** Your copies on the lending shelf or out with a friend, with who waits for each. */
    suspend fun myLending(): List<MyCopy>

    /** Friends' books you have, and the ones you've asked for. */
    suspend fun myBorrowing(): List<Borrowing>

    /** What your friends would lend you: all of it, or the copies of one book, in any edition. */
    suspend fun friendsLending(bookId: String?): List<FriendCopy>

    /** Books out of copyright with a free edition, those in your library first. */
    suspend fun freeToShare(): List<FreeToSend>

    /** Puts a copy of yours on the lending shelf, changes how it's lent, or takes it off, and with it whoever waits. No days is no date. */
    suspend fun setLending(copyId: String, on: Boolean, remindDays: Int?, note: String?)

    /** You had it back for yourself, and friends can ask for it again. */
    suspend fun readyToLend(copyId: String)

    /** Hands it to somebody who asked, or tells them not now. */
    suspend fun answerLoan(requestId: String, lend: Boolean)

    /** After "Not now" they're back where they were in line. Within ten minutes. */
    suspend fun undoNotNow(requestId: String)

    /** Once for each loan. It's yours until you lend it again. */
    suspend fun askForBack(loanId: String, note: String?)

    /** Either of the two says it went back. */
    suspend fun returnLoan(loanId: String)

    /** Two more weeks, in the last one. */
    suspend fun keepLonger(loanId: String)

    /** Asks a friend for their copy, or joins its waitlist. Gives the request's id. */
    suspend fun askToBorrow(copyId: String, message: String?): String

    /** Takes your request back, or leaves the waitlist. One that's gone already is no matter. */
    suspend fun cancelLoan(requestId: String)
}
