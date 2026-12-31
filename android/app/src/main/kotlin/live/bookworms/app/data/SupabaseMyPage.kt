package live.bookworms.app.data

import io.github.jan.supabase.postgrest.from
import io.github.jan.supabase.postgrest.query.Columns
import io.github.jan.supabase.postgrest.query.Order
import kotlinx.coroutines.async
import kotlinx.coroutines.coroutineScope
import kotlinx.serialization.SerialName
import kotlinx.serialization.Serializable
import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.JsonElement
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import live.bookworms.rules.Favorites
import live.bookworms.rules.PagePanels
import live.bookworms.rules.ProfileBookcase
import live.bookworms.rules.ProfileShowcase
import live.bookworms.rules.Reads
import live.bookworms.rules.SpaceBook

/** Your page as you wrote it, through Supabase (myPageSettings and saveMyPage in ProfileSpaceAPI.swift). */
internal class SupabaseMyPage(private val door: SupabaseDoor) : MyPageBackend {
    private val client = door.client

    @Serializable
    private data class Row(
        @SerialName("status_text") val status: String? = null,
        @SerialName("status_set_at") val statusAt: String? = null,
        @SerialName("status_pinned") val pinned: Boolean = false,
        @SerialName("panel_order") val order: List<String> = emptyList(),
        @SerialName("panels_hidden") val hidden: List<String> = emptyList(),
        @SerialName("favorite_authors") val authors: List<String> = emptyList(),
        @SerialName("favorite_series") val series: List<String> = emptyList(),
        val prompts: JsonElement? = null,
        @SerialName("featured_review_id") val reviewId: String? = null,
        @SerialName("featured_collection_id") val shelfId: String? = null,
    )

    @Serializable
    private data class Genres(@SerialName("favorite_genres") val all: List<String> = emptyList())

    override suspend fun myPage(): MyPage = door.signedIn { me ->
        coroutineScope {
            val page = async { client.from("profile_pages").select(Columns.raw(Reads.MY_PAGE_COLUMNS)) { filter { eq("user_id", me) } }.data }
            val top = async {
                client.from("top_books").select(Columns.raw(Reads.TOP_BOOK_COLUMNS)) {
                    filter { eq("user_id", me) }
                    order("position", Order.ASCENDING)
                }.data
            }
            val genres = async { client.from("profiles").select(Columns.raw("favorite_genres")) { filter { eq("id", me) } }.data }
            // Nobody who never touched their page has a row.
            val row = door.readable<Row>(door.rows(page.await())).firstOrNull() ?: Row()
            MyPage(
                status = row.status.orEmpty(), statusAt = row.statusAt, pinned = row.pinned,
                top = door.rows(top.await()).mapNotNull { SpaceBook.of((it as? JsonObject)?.get("book")) },
                favorites = Favorites(ProfileShowcase.cleanNames(row.authors), ProfileShowcase.cleanNames(row.series)),
                genres = door.readable<Genres>(door.rows(genres.await())).firstOrNull()?.all.orEmpty(),
                answers = ProfileShowcase.answers(row.prompts), reviewId = row.reviewId, shelfId = row.shelfId, panels = PagePanels.of(row.order, row.hidden),
            )
        }
    }

    override suspend fun savePage(from: MyPage, to: MyPage) = save("profile_pages", from.changes(to))

    override suspend fun saveTop(bookIds: List<String>) {
        door.signedIn { door.call("set_top_books", "p_books" to JsonArray(bookIds.map(::JsonPrimitive))) }
    }

    override suspend fun pageBookcase(): ProfileBookcase = door.signedIn { me ->
        door.readable<TheirBookcase>(door.rows(door.call("profile_bookcase", "p_user" to JsonPrimitive(me)))).firstOrNull()?.arranged ?: ProfileBookcase()
    }

    override suspend fun savePageBookcase(from: ProfileBookcase, to: ProfileBookcase) = save("user_settings", from.changes(to))

    private suspend fun save(table: String, changes: JsonObject) {
        if (changes.isEmpty()) return
        door.signedIn { me -> client.from(table).upsert(JsonObject(mapOf("user_id" to JsonPrimitive(me)) + changes)) { onConflict = "user_id" } }
    }
}
