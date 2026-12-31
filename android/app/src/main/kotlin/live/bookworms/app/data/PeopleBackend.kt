package live.bookworms.app.data

import kotlinx.serialization.Serializable
import live.bookworms.rules.FriendBook
import live.bookworms.rules.Person
import live.bookworms.rules.ReportReason
import live.bookworms.rules.SuggestionReason

/** Your friends, those who asked you, and those you asked, the newest first. Nobody a block hides. */
@Serializable
data class Friendships(val friends: List<Friendship> = emptyList(), val incoming: List<Friendship> = emptyList(), val outgoing: List<Friendship> = emptyList())

/** You and one other, by the [id] it has at the database. */
@Serializable
data class Friendship(val id: String, val person: Person)

@Serializable
data class SuggestedFriend(val person: Person, val reason: SuggestionReason, val club: String? = null, val mutual: Int = 0) {
    val label: String get() = reason.label(club, mutual)
}

/** Somebody who has a book open, or just said where they are in it ([fromLog]). Times are as the database writes them. */
data class ReadingNow(val userId: String, val book: FriendBook, val startedAt: String, val updatedAt: String, val fromLog: Boolean)

/** Where a friend said they are. */
@Serializable
data class FriendLog(val userId: String, val book: FriendBook, val percent: Double, val at: String)

/** Somebody's page: what they say of themselves, and what they let you see and do. */
@Serializable
data class Someone(
    val person: Person,
    val bio: String? = null,
    val seesShelf: Boolean = false,
    /** Whether they let you ask to be friends. */
    val takesRequests: Boolean = false,
    /** The clubs you're both in. */
    val clubs: List<String> = emptyList(),
)

/** Other readers. Whom you see, and what of them, the database decides each time. */
interface PeopleBackend {
    suspend fun friendships(): Friendships

    /** Whom you blocked, the last first. */
    suspend fun blockedPeople(): List<Person>
    suspend fun suggestedFriends(): List<SuggestedFriend>

    /** By the start of a username or anything in a name, ten at most, and never you. Nobody under two letters. */
    suspend fun findPeople(words: String): List<Person>

    /** Which of these read now, by what was said in the last quarter of an hour. */
    suspend fun readingNow(userIds: List<String>): List<ReadingNow>

    /** The last places these logged, the newest first. */
    suspend fun friendLogs(userIds: List<String>): List<FriendLog>

    /** When each of these was last around, as the database writes it, for those who let you know. */
    suspend fun lastActive(userIds: List<String>): Map<String, String>

    /** Null when there's nobody by that name, or nobody you may see. */
    suspend fun someone(username: String): Someone?

    /** Asks, or accepts if they asked already. True when it was asked. */
    suspend fun addFriend(userId: String): Boolean
    suspend fun acceptFriend(friendshipId: String)

    /** Ends a friendship, or takes back or turns down a request. One that's gone is fine. */
    suspend fun endFriendship(friendshipId: String)

    /** Neither of you sees the other from then on, and a friendship ends. */
    suspend fun block(userId: String)
    suspend fun unblock(userId: String)

    /** Tells the people who run Book Worms about somebody. Twice is the same as once. */
    suspend fun report(userId: String, reason: ReportReason, details: String?)

    /** Says that you're here. */
    suspend fun active()
}
