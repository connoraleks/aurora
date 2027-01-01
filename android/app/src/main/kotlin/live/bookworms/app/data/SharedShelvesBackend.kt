package live.bookworms.app.data

import live.bookworms.rules.ReportReason
import live.bookworms.rules.SharedShelf

/** A shelf's own page, and what friends say to it. Who may open one, answer it, suggest for it or copy it, the database decides each time. */
interface SharedShelvesBackend {
    /** Null when it's gone, or isn't yours to open. */
    suspend fun sharedShelf(id: String): SharedShelf?

    /** What these friends shared in the last two weeks, the newest first, each with its first books. */
    suspend fun shelfFeed(userIds: List<String>): List<SharedShelf>

    /** Puts it in friends' Activity, once. Fails with the reason to show when the database refuses it. */
    suspend fun shareShelf(id: String)

    /** Why that book is on it. Null takes the note off. */
    suspend fun noteOnShelf(id: String, copyId: String, note: String?)

    /** Fails with the reason to show when the database refuses it. */
    suspend fun answerShelf(id: String, words: String)

    /** Your own, or anybody's under your shelf. */
    suspend fun removeShelfReply(id: String)

    /** Whose shelf it is decides. A refusal's name is in the message, for [live.bookworms.rules.SharedShelves.suggestionError]. */
    suspend fun suggestForShelf(id: String, bookId: String, note: String?)

    /** While it waits for its answer. */
    suspend fun takeBackSuggestion(id: String)

    /** Yes puts the book on your shelf, and in your library when it's new there. */
    suspend fun decideSuggestion(id: String, add: Boolean)

    /** What you don't have of it goes on your Want to read. Answers how many that were. */
    suspend fun addShelfToList(id: String): Int

    /** A shelf of your own with the same books. Answers its id. Fails with the reason to show when the database refuses it. */
    suspend fun copyShelf(id: String): String

    /** Tells the people who run Book Worms. Twice is the same as once. */
    suspend fun reportShelf(id: String, reason: ReportReason, details: String?)
    suspend fun reportShelfReply(id: String, reason: ReportReason, details: String?)
}
