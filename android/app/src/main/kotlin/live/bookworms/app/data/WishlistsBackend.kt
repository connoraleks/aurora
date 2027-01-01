package live.bookworms.app.data

import live.bookworms.rules.SpaceBook
import live.bookworms.rules.SuggestionRow

/** Somebody brought a list to the club: a shelf of theirs, or what they want to read when [collectionId] is null. */
data class BroughtList(val userId: String, val collectionId: String? = null)

/** A book on more than one list, whichever editions they have. [book] is one of those. */
data class Wish(val key: String, val book: SpaceBook, val wantedBy: List<String>, val inClub: Boolean = false, val nominated: Boolean = false)

/** What the others want to read. [note] says why somebody's list isn't there, and [privacy] what the club sees of yours. The website words both. */
data class OthersWishes(val rows: List<SuggestionRow> = emptyList(), val note: String? = null, val privacy: String? = null)

/** The lists a club's members bring. What of a list shows to whom, the database decides. */
interface WishlistsBackend {
    /** Who brought one. Some of them may have left since. */
    suspend fun broughtLists(clubId: String): List<BroughtList>

    /** Fifty at most, the most wanted first. */
    suspend fun wishesInCommon(clubId: String): List<Wish>

    suspend fun othersWishes(clubId: String): OthersWishes

    /** Takes the place of the one you brought before. Null is what you want to read. */
    suspend fun bringList(clubId: String, collectionId: String?)

    suspend fun stopBringing(clubId: String)

    /** When you brought a shelf, your copy of the book goes on it too. */
    suspend fun putOnClubWishlist(clubId: String, bookId: String)
}
