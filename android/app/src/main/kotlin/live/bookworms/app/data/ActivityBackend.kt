package live.bookworms.app.data

import kotlinx.serialization.Serializable
import live.bookworms.rules.Achievements
import live.bookworms.rules.Cheer
import live.bookworms.rules.FriendBook
import live.bookworms.rules.GivenCheer
import live.bookworms.rules.Person
import live.bookworms.rules.ReceivedCheer
import live.bookworms.rules.ReportReason
import live.bookworms.rules.ReviewPart
import live.bookworms.rules.Reviews
import live.bookworms.rules.StampTone

/** A book somebody finished, rated or reviewed, by the [id] of their copy. */
@Serializable
data class ReviewCard(
    val id: String,
    val user: Person,
    /** With the cover they gave it. */
    val book: FriendBook,
    val status: String,
    /** When it last belonged in the feed, as the database writes it. */
    val at: String,
    /** In half stars. */
    val rating: Int? = null,
    val review: String? = null,
    val spoilers: Boolean = false,
    val moods: List<String> = emptyList(),
    val pace: String? = null,
    val finishedOn: String? = null,
    /** You're reading it together: their stars, words and replies come once you've finished too. */
    val waits: Boolean = false,
    /** Where you are in the same book, while you're reading it with the spoiler shield on. */
    val myPercent: Double? = null,
    val cheers: List<GivenCheer> = emptyList(),
    val replies: Int = 0,
    val last: LastReply? = null,
) {
    /** What there is to read, if anything. */
    val words: String? get() = review?.ifEmpty { null }
    val part: ReviewPart get() = ReviewPart.of(review, rating)
    val verb: String get() = Reviews.verb(status, rating, review, finishedOn, at)
}

/** The newest reply, as it stands in one line under a review. */
@Serializable
data class LastReply(val authorId: String, val authorName: String, val body: String, val at: String)

data class Reply(val id: String, val author: Person, val body: String, val at: String)

/** A review and what's under it, the oldest first. */
data class ReviewThread(val card: ReviewCard, val replies: List<Reply>)

/** A quote somebody saved and lets friends see. Its words stay with them. */
@Serializable
data class QuoteSave(val id: String, val at: String, val user: Person, val book: FriendBook)

/** An achievement a friend earned. A [yearly] one's [level] is the year. */
@Serializable
data class EarnedTrophy(
    val id: Long, val user: Person, val key: String, val level: Int, val levelCount: Int, val yearly: Boolean,
    /** As the database writes it. */
    val at: String,
    val cheers: List<GivenCheer> = emptyList(),
) {
    val title: String get() = Achievements.title(key, level, levelCount, yearly)
    val tone: StampTone get() = if (yearly) StampTone.Gold else Achievements.tone(level, levelCount)
}

/** What a cheer is on. */
sealed interface Cheered {
    data class Log(val id: Long) : Cheered
    data class Review(val copyId: String) : Cheered
    data class Trophy(val id: Long) : Cheered
    data class Shelf(val id: String) : Cheered
}

/** What friends finished, thought and saved, and what you say to it. Whose you see, the database decides each time. */
interface ActivityBackend {
    /** Of the last two weeks, the newest first, one for each friend and book. */
    suspend fun reviewFeed(userIds: List<String>): List<ReviewCard>

    /** Of the last two weeks, the newest first. */
    suspend fun quoteSaves(userIds: List<String>): List<QuoteSave>

    /** What they earned in the last two weeks, the newest first. */
    suspend fun trophyFeed(userIds: List<String>): List<EarnedTrophy>

    /** What others gave you in the last [days], the newest first. One on something that's gone is left out. */
    suspend fun cheersReceived(days: Int, limit: Int): List<ReceivedCheer>

    /** When you last put them away, in any of the apps, as the database writes it. */
    suspend fun cheersCleared(): String?
    suspend fun clearCheers()

    /** Gives one or takes it back. Twice is the same as once. */
    suspend fun cheer(on: Cheered, cheer: Cheer, give: Boolean)

    /** Null when it's gone, or isn't yours to see. */
    suspend fun review(copyId: String): ReviewThread?

    /** Fails with the reason to show when the database refuses it. */
    suspend fun answer(copyId: String, words: String)

    /** Your own, or anybody's under your review. */
    suspend fun removeReply(id: String)

    /** Tells the people who run Book Worms. Twice is the same as once. */
    suspend fun reportReply(id: String, reason: ReportReason, details: String?)
}
