package live.bookworms.app.data

import java.time.ZoneId
import kotlinx.serialization.SerialName
import kotlinx.serialization.Serializable
import kotlinx.serialization.json.JsonElement
import live.bookworms.rules.Bookplate
import live.bookworms.rules.FriendBook
import live.bookworms.rules.GivenCheer
import live.bookworms.rules.GoalChoice
import live.bookworms.rules.GoalUnit
import live.bookworms.rules.Person
import live.bookworms.rules.ProfileBookcase
import live.bookworms.rules.ProfileSpace
import live.bookworms.rules.PublicPage
import live.bookworms.rules.ReaderPortrait
import live.bookworms.rules.ReportReason
import live.bookworms.rules.ShelfLook
import live.bookworms.rules.SpaceBook
import live.bookworms.rules.SuggestionReason
import live.bookworms.rules.Words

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
data class ReadingNow(val person: Person, val book: FriendBook, val startedAt: String, val updatedAt: String, val fromLog: Boolean) {
    val userId: String get() = person.id
}

/** Where a friend said they are, by the [id] of what they logged. */
@Serializable
data class FriendLog(val userId: String, val book: FriendBook, val percent: Double, val at: String, val id: Long, val cheers: List<GivenCheer> = emptyList())

/** A club you're both in. */
@Serializable
data class SharedClub(val id: String, val name: String)

/** Somebody's page: what they say of themselves, and what they let you see and do. */
@Serializable
data class Someone(
    val person: Person,
    val bio: String? = null,
    val seesShelf: Boolean = false,
    /** Whether they let you ask to be friends. */
    val takesRequests: Boolean = false,
    /** The clubs you're both in. */
    val clubs: List<SharedClub> = emptyList(),
    /** Their favorite genres, in their words. */
    val genres: List<String> = emptyList(),
    /** What they put on their page. */
    val space: ProfileSpace = ProfileSpace(),
    /** What anybody may open of it. Null when you see more than that, and when they keep it closed. */
    val open: PublicPage? = null,
    /** Null for none, and for one this app can't draw. */
    val bookplate: Bookplate? = null,
)

/** A passage they saved, with its book. */
@Serializable
data class PageQuote(val quote: SavedQuote, val book: SpaceBook)

/** The last passages they saved that you may read, pinned ones first. [locked] are further on in books you're reading. */
@Serializable
data class TheirQuotes(val quotes: List<PageQuote> = emptyList(), val total: Int = 0, val locked: Int = 0)

/** A note in somebody's guestbook. Without its [author] when they aren't there for you, and with the [plate] that signs it if they made one. */
@Serializable
data class GuestbookNote(val id: String, val body: String, val at: String, val author: Person? = null, val plate: Bookplate? = null)

/** What somebody lets you see of their reading: their books, the last changed first, their own shelves in their order, and their stacks' names by their ids. */
@Serializable
data class TheirReading(
    val books: List<ShelfRow> = emptyList(),
    val shelves: List<MyShelf> = emptyList(),
    val stacks: Map<String, String> = emptyMap(),
    val bookcase: TheirBookcase = TheirBookcase(),
    val summary: ReaderSummary? = null,
    /** That [year]'s. */
    val goal: TheirGoal? = null,
    val year: Int = 0,
    val portrait: ReaderPortrait? = null,
    val quotes: TheirQuotes = TheirQuotes(),
)

/** How somebody's bookcase stands and is built, as the database sends it. */
@Serializable
data class TheirBookcase(
    val arrange: String? = null,
    @SerialName("stack_series") val stackSeries: Boolean? = null,
    @SerialName("show_dates") val showDates: Boolean? = null,
    val pinned: List<String>? = null,
    val shelf: String? = null,
    val back: String? = null,
    val edge: String? = null,
    val keepsakes: JsonElement? = null,
    @SerialName("keepsake_spots") val spots: JsonElement? = null,
) {
    val arranged: ProfileBookcase by lazy { ProfileBookcase.of(arrange, stackSeries, showDates, pinned) }
    val look: ShelfLook by lazy { ShelfLook.of(shelf, back, edge, keepsakes, spots) }

    /** Built the same, but arranged like this. */
    fun arranged(now: ProfileBookcase) = copy(arrange = now.arrange.key, stackSeries = now.stackSeries, showDates = now.showDates, pinned = now.storedPins)
}

@Serializable
data class ReaderSummary(
    @SerialName("books_this_year") val thisYear: Int,
    @SerialName("books_all_time") val allTime: Int,
    /** In days. */
    val streak: Int,
    @SerialName("days_this_week") val daysThisWeek: Int,
)

/** A year's goal of theirs, and how much of it is done. */
@Serializable
data class TheirGoal(val unit: String, val target: Int, val done: Int) {
    /** "12 of 30 books" */
    val count: String get() = "${Words.formatCount(done)} of ${GoalChoice(unit, target).text}"

    /** Rounded down, as how far you are in a book is. */
    val percent: Int get() = (done * 100L / target.coerceAtLeast(1)).coerceIn(0, 100).toInt()

    /** What fits in a small ring: a count of books, or how far along pages and hours are. */
    val ring: String get() = if (unit == GoalUnit.Books.key) "$done" else "$percent%"
}

/** Other readers. Whom you see, and what of them, the database decides each time. */
interface PeopleBackend {
    suspend fun friendships(): Friendships

    /** Whom you blocked, the last first. */
    suspend fun blockedPeople(): List<Person>
    suspend fun suggestedFriends(): List<SuggestedFriend>

    /** By the start of a username or anything in a name, ten at most, and never you. Nobody under two letters. */
    suspend fun findPeople(words: String): List<Person>

    /** Which of these read now, by what was said in the last quarter of an hour. With null, everybody whose reading you may see. */
    suspend fun readingNow(userIds: List<String>?): List<ReadingNow>

    /** The last places these logged, the newest first. */
    suspend fun friendLogs(userIds: List<String>): List<FriendLog>

    /** When each of these was last around, as the database writes it, for those who let you know. */
    suspend fun lastActive(userIds: List<String>): Map<String, String>

    /** Null when there's nobody by that name, or nobody you may see. */
    suspend fun someone(username: String): Someone?

    /** All of what somebody lets you see of their reading, or it fails: a part that's missing would say something false. Days are those of the [zone]. */
    suspend fun reading(userId: String, year: Int, zone: ZoneId): TheirReading

    /** The last notes on somebody's page that you may read, the newest first. Yours are always among them. */
    suspend fun guestbook(userId: String): List<GuestbookNote>

    /** Leaves a note on a friend's page. */
    suspend fun signGuestbook(userId: String, words: String)

    /** Takes down a note of yours, or anybody's on your page. */
    suspend fun removeNote(id: String)
    suspend fun reportNote(id: String, reason: ReportReason, details: String?)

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
