package live.bookworms.app.data

import kotlinx.serialization.Serializable
import kotlinx.serialization.json.JsonElement
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import live.bookworms.rules.PageTheme
import live.bookworms.rules.ThemeChoices

/**
 * What you wear: the theme on your page, whether the app has it too, and the book that sums you up
 * with a line about it. [look] is Night or Paper and the glow, which only you see; null when it isn't known.
 */
@Serializable
data class Worn(
    val theme: PageTheme = PageTheme(),
    val appWide: Boolean = true,
    val book: GlowBook? = null,
    val note: String = "",
    val look: Look? = null,
)

/** That, with what your page says you're up to while it's fresh, and your Top 8. */
@Serializable
data class MyTheme(val worn: Worn, val status: String = "", val top: List<GlowBook> = emptyList())

/** Your look: how the app opens in it, and Theme and colors, where you pick it. */
interface ThemeBackend {
    suspend fun look(): Look
    suspend fun pageTheme(): SavedTheme?

    /** What a theme glows with: its theme book first, then the Top 8. */
    suspend fun glowBooks(userId: String): List<GlowBook>
    suspend fun myTheme(userId: String): MyTheme

    /** Sends only what differs, so what was picked elsewhere since stays. [Worn.look] isn't on your page: that's [saveLook]. */
    suspend fun saveTheme(from: Worn, to: Worn)
    suspend fun saveLook(from: Look, to: Look)
}

/** The theme on your page as a row has it. */
val SavedTheme.page: PageTheme get() = PageTheme.parse(backdrop, accent, font, accentColor, backdropColor, cards, cardColor)

/** As a row has it. */
fun PageTheme.saved(appWide: Boolean) = SavedTheme(backdrop, accent, font, accentColor, backdropColor, cards, cardColor, appWide)

/** The note as it's kept, for the book there is. */
internal val Worn.line: String get() = if (book == null) "" else ThemeChoices.cleanLine(note, ThemeChoices.NOTE_MAX)

/** What [to] has different, by its column. A choice goes with its color, because the database checks them together, and a book with its note. */
internal fun Worn.changes(to: Worn): JsonObject = changes(columns(), to.columns())

internal fun Look.changes(to: Look): JsonObject = changes(columns(), to.columns())

internal fun changes(from: List<Map<String, JsonElement>>, to: List<Map<String, JsonElement>>) =
    JsonObject(from.zip(to).filter { (was, now) -> was != now }.flatMap { it.second.entries }.associate { it.key to it.value })

private fun Worn.columns() = with(theme) {
    listOf(
        mapOf("backdrop" to JsonPrimitive(backdrop), "backdrop_color" to JsonPrimitive(backdropColor.takeIf { backdrop == ThemeChoices.OWN })),
        mapOf("accent" to JsonPrimitive(accent), "accent_color" to JsonPrimitive(accentColor.takeIf { accent == ThemeChoices.OWN })),
        mapOf("heading_font" to JsonPrimitive(font)),
        mapOf("card_style" to JsonPrimitive(cards), "card_color" to JsonPrimitive(cardColor.takeIf { cards == ThemeChoices.OWN })),
        mapOf("app_wide" to JsonPrimitive(appWide)),
        mapOf("theme_book_id" to JsonPrimitive(book?.id), "theme_note" to JsonPrimitive(line.ifEmpty { null })),
    )
}

private fun Look.columns() = listOf(
    mapOf("theme" to JsonPrimitive(theme)),
    mapOf("backdrop_style" to JsonPrimitive(backdropStyle)),
    mapOf("backdrop_intensity" to JsonPrimitive(backdropIntensity)),
)
