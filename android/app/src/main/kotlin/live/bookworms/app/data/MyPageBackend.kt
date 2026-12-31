package live.bookworms.app.data

import kotlinx.serialization.Serializable
import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.JsonElement
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import live.bookworms.rules.Bookplate
import live.bookworms.rules.Favorites
import live.bookworms.rules.FavoriteGenres
import live.bookworms.rules.PagePanels
import live.bookworms.rules.ProfileBookcase
import live.bookworms.rules.ProfileShowcase
import live.bookworms.rules.PromptAnswer
import live.bookworms.rules.SpaceBook
import live.bookworms.rules.StatusLine

/**
 * Your page as you wrote it, besides its theme. Others see less of it: a [status] stops showing after
 * a week, and a review whose words are gone stays the one you picked ([reviewId], your copy of the book).
 */
@Serializable
data class MyPage(
    val status: String = "",
    /** When you last changed it, as the database writes it. */
    val statusAt: String? = null,
    val pinned: Boolean = false,
    val top: List<SpaceBook> = emptyList(),
    val favorites: Favorites = Favorites(),
    val genres: List<String> = emptyList(),
    val answers: List<PromptAnswer> = emptyList(),
    val reviewId: String? = null,
    val shelfId: String? = null,
    val panels: PagePanels = PagePanels(),
    /** Null for none, and for one this app can't draw. */
    val bookplate: Bookplate? = null,
    /** Your name, which a new bookplate has the initials of. */
    val name: String = "",
) {
    /** As it's kept. */
    fun tidied(): MyPage {
        val line = StatusLine.clean(status)
        return copy(
            status = line, pinned = pinned && line.isNotEmpty(), genres = FavoriteGenres.of(genres), answers = ProfileShowcase.cleanAnswers(answers), bookplate = Bookplate.of(bookplate?.stored),
            favorites = Favorites(ProfileShowcase.cleanNames(favorites.authors), ProfileShowcase.cleanNames(favorites.series)),
        )
    }
}

/** Your page, for changing it. */
interface MyPageBackend {
    suspend fun myPage(): MyPage

    /** Sends only what differs of the page itself. The Top 8 is [saveTop], and genres and the bookplate are of your profile. */
    suspend fun savePage(from: MyPage, to: MyPage)

    /** Null takes it away. */
    suspend fun saveBookplate(plate: Bookplate?)

    /** All of them, in this order. */
    suspend fun saveTop(bookIds: List<String>)

    /** How others see your bookcase. */
    suspend fun pageBookcase(): ProfileBookcase
    suspend fun savePageBookcase(from: ProfileBookcase, to: ProfileBookcase)
}

/** What [to] has different, by its column. A status goes with its pin, and the order with what's hidden. */
internal fun MyPage.changes(to: MyPage): JsonObject = changes(columns(), to.columns())

internal fun ProfileBookcase.changes(to: ProfileBookcase): JsonObject = changes(columns(), to.columns())

private fun texts(all: List<String>) = JsonArray(all.map(::JsonPrimitive))

private fun MyPage.columns(): List<Map<String, JsonElement>> = listOf(
    mapOf("status_text" to JsonPrimitive(status.ifEmpty { null }), "status_pinned" to JsonPrimitive(pinned)),
    panels.stored.let { (order, hidden) -> mapOf("panel_order" to texts(order), "panels_hidden" to texts(hidden)) },
    mapOf("favorite_authors" to texts(favorites.authors)),
    mapOf("favorite_series" to texts(favorites.series)),
    mapOf("prompts" to JsonArray(answers.map { JsonObject(mapOf("key" to JsonPrimitive(it.prompt.key), "answer" to JsonPrimitive(it.answer))) })),
    mapOf("featured_review_id" to JsonPrimitive(reviewId)),
    mapOf("featured_collection_id" to JsonPrimitive(shelfId)),
)

private fun ProfileBookcase.columns(): List<Map<String, JsonElement>> = listOf(
    mapOf("bookcase_arrange" to JsonPrimitive(arrange.key)),
    mapOf("bookcase_stack_series" to JsonPrimitive(stackSeries)),
    mapOf("bookcase_show_dates" to JsonPrimitive(showDates)),
    mapOf("bookcase_pinned" to texts(storedPins)),
)
