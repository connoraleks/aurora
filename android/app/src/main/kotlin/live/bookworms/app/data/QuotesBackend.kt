package live.bookworms.app.data

import kotlinx.serialization.SerialName
import kotlinx.serialization.Serializable
import live.bookworms.rules.QuotePlace
import live.bookworms.rules.ReportReason

/** A passage somebody saved from a book. */
@Serializable
data class SavedQuote(
    val id: String,
    @SerialName("user_id") val userId: String,
    val body: String,
    /** Their own words about it. */
    val note: String? = null,
    val percent: Double? = null,
    @SerialName("place_label") val placeLabel: String? = null,
    val visibility: String = "shelf",
    val pinned: Boolean = false,
    val mine: Boolean = false,
    /** Somebody else's from a book you haven't started: said to be there, not shown. */
    val covered: Boolean = false,
    val username: String? = null,
    @SerialName("display_name") val displayName: String? = null,
    @SerialName("avatar_url") val avatarUrl: String? = null,
) {
    val onlyMe: Boolean get() = visibility == "private"
    val place: QuotePlace get() = QuotePlace(percent, placeLabel)
}

/** Yours first, then those of friends and clubmates that you have read as far as. The rest is only counted. */
@Serializable
data class BookQuotes(
    val quotes: List<SavedQuote> = emptyList(),
    @SerialName("locked_count") val lockedCount: Int = 0,
    @SerialName("next_locked_percent") val nextLockedPercent: Double? = null,
)

/** What a quote is saved as: the passage tidied, and its place there unless it's only yours. */
@Serializable
data class NewQuote(val body: String, val note: String?, val place: QuotePlace, val onlyMe: Boolean)

/** A club of yours that has the book: "current", "finished" or "upcoming". */
@Serializable
data class ClubRead(val clubBookId: String, val clubName: String, val status: String, val clubId: String)

/** The passages saved from a book. Who sees which is the database's to say. */
interface QuotesBackend {
    suspend fun quotes(bookId: String): BookQuotes
    suspend fun addQuote(bookId: String, quote: NewQuote)

    /** [BackendError.GONE] when it isn't there anymore, as with [pinQuote]. */
    suspend fun changeQuote(id: String, quote: NewQuote)

    /** At the top of your profile, where there's room for three. */
    suspend fun pinQuote(id: String, pinned: Boolean)
    suspend fun deleteQuote(id: String)
    suspend fun reportQuote(id: String, reason: ReportReason, details: String?)

    suspend fun clubsReading(bookId: String): List<ClubRead>

    /** Into the club's discussion of the book, at a place in it. */
    suspend fun postQuote(clubBookId: String, words: String, percent: Double, label: String?)

    /** Whether you have said just that at that place there. */
    suspend fun hasPosted(clubBookId: String, words: String, percent: Double): Boolean
}
