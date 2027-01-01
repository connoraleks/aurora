package live.bookworms.app.data

import live.bookworms.rules.BuddyRead
import live.bookworms.rules.BuddyWeek

/**
 * Reading a book together with friends. The database decides who sees whose place and rating, and who may change
 * what. Its no comes with words for the reader.
 */
interface BuddyReadsBackend {
    /** Those you're in or invited to that haven't ended: invitations, then the newest. */
    suspend fun buddyReads(): List<BuddyRead>

    /** One of them, ended or not. Null when it isn't, or isn't anymore, open to you. */
    suspend fun buddyRead(id: String): BuddyRead?

    /** Begins one and invites them, or does neither. Gives its id. */
    suspend fun startBuddyRead(bookId: String, friends: List<String>, starts: String?, ends: String?): String

    /** Somebody a host took out stays out, and nothing says so. */
    suspend fun inviteToBuddyRead(id: String, friends: List<String>)

    suspend fun answerBuddyRead(id: String, join: Boolean)

    suspend fun leaveBuddyRead(id: String)

    /** All of it at once: what isn't given is cleared. */
    suspend fun setBuddySchedule(id: String, starts: String?, ends: String?, weeks: List<BuddyWeek>)

    suspend fun setBuddyCohost(id: String, userId: String, cohost: Boolean)

    /** Or takes their invitation back. They can't be invited to it again. */
    suspend fun removeFromBuddyRead(id: String, userId: String)

    /** How many pages a book has, when that's known. */
    suspend fun bookPages(bookId: String): Int?
}
