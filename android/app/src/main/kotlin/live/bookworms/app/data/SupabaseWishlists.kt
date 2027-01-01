package live.bookworms.app.data

import io.github.jan.supabase.postgrest.from
import io.github.jan.supabase.postgrest.query.Columns
import kotlinx.serialization.SerialName
import kotlinx.serialization.Serializable
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.buildJsonObject
import kotlinx.serialization.json.jsonArray
import kotlinx.serialization.json.jsonObject
import kotlinx.serialization.json.jsonPrimitive
import kotlinx.serialization.json.contentOrNull
import kotlinx.serialization.json.put
import live.bookworms.rules.SpaceBook

@Serializable
private data class Shared(
    @SerialName("match_key") val key: String,
    @SerialName("book_id") val bookId: String,
    val title: String,
    val authors: List<String> = emptyList(),
    @SerialName("cover_url") val coverUrl: String? = null,
    @SerialName("wanted_by") val wantedBy: List<String>,
    @SerialName("in_club") val inClub: Boolean = false,
    val nominated: Boolean = false,
)

/** Books that members of a club want, as its functions [answer] them. */
internal fun SupabaseDoor.wishes(answer: String): List<Wish> = readable<Shared>(rows(answer)).map { Wish(it.key, SpaceBook(it.bookId, it.title, it.authors, it.coverUrl), it.wantedBy, it.inClub, it.nominated) }

/** Clubs' wishlists: who brought one and what they share from the database, and what suits you from the website, as the iPhone app asks. */
internal class SupabaseWishlists(private val door: SupabaseDoor, private val website: Website) : WishlistsBackend {
    private val lists get() = door.client.from("club_wishlists")

    @Serializable
    private data class Brought(@SerialName("user_id") val userId: String, @SerialName("collection_id") val collectionId: String? = null)

    override suspend fun broughtLists(clubId: String): List<BroughtList> = door.signedIn {
        door.readable<Brought>(door.rows(lists.select(Columns.list("user_id", "collection_id")) { filter { eq("club_id", clubId) } }.data)).map { BroughtList(it.userId, it.collectionId) }
    }

    override suspend fun wishesInCommon(clubId: String): List<Wish> = door.signedIn {
        door.wishes(door.call("club_wishlist_overlap", "p_club" to JsonPrimitive(clubId), "p_limit" to JsonPrimitive(MOST)))
    }

    override suspend fun othersWishes(clubId: String): OthersWishes = door.asked {
        website.get("clubs/$clubId/wishlists").jsonObject.let { page ->
            fun words(name: String) = page[name]?.jsonPrimitive?.contentOrNull
            OthersWishes(door.readable(page.getValue("rows").jsonArray), words("note"), words("privacy"))
        }
    }

    override suspend fun bringList(clubId: String, collectionId: String?) = door.signedIn { me ->
        lists.upsert(buildJsonObject {
            put("club_id", clubId)
            put("user_id", me)
            put("collection_id", collectionId)
        }) { onConflict = "club_id,user_id" }
        Unit
    }

    override suspend fun stopBringing(clubId: String) = door.signedIn { me ->
        lists.delete {
            filter {
                eq("club_id", clubId)
                eq("user_id", me)
            }
        }
        Unit
    }

    override suspend fun putOnClubWishlist(clubId: String, bookId: String) = door.signedIn {
        door.call("put_on_club_wishlist", "p_club" to JsonPrimitive(clubId), "p_book" to JsonPrimitive(bookId))
        Unit
    }

    private companion object {
        // The iPhone app's.
        const val MOST = 50
    }
}
