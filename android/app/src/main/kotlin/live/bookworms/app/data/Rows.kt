package live.bookworms.app.data

import kotlinx.serialization.SerialName
import kotlinx.serialization.Serializable

/** A copy in your library, as the database sends it (Reads.MY_SHELF_COLUMNS). */
@Serializable
data class ShelfRow(
    val id: String,
    val status: String,
    @SerialName("progress_percent") val percent: Double = 0.0,
    @SerialName("updated_at") val updatedAt: String,
    @SerialName("finished_on") val finishedOn: String? = null,
    /** Half stars: 1 to 10. */
    val rating: Int? = null,
    /** The cover you picked for this copy. */
    @SerialName("cover_url") val ownCoverUrl: String? = null,
    val book: Book,
) {
    @Serializable
    data class Book(
        val id: String,
        val title: String,
        val authors: List<String> = emptyList(),
        @SerialName("cover_url") val coverUrl: String? = null,
    )

    /** Your own pick, else the book's. */
    val coverUrl: String? get() = ownCoverUrl ?: book.coverUrl
}

/** Your name and picture. */
@Serializable
data class Me(
    @SerialName("display_name") val displayName: String,
    val username: String,
    @SerialName("avatar_url") val avatarUrl: String? = null,
)

/** Night, Paper or the phone's own, and the glow behind every page. Somebody who never chose has these. */
@Serializable
data class Look(
    val theme: String = "night",
    @SerialName("backdrop_style") val backdropStyle: String = "cover",
    @SerialName("backdrop_intensity") val backdropIntensity: Int = 100,
)

/** The theme on your page, and whether the app wears it too. */
@Serializable
data class SavedTheme(
    val backdrop: String? = null,
    val accent: String? = null,
    @SerialName("heading_font") val font: String? = null,
    @SerialName("accent_color") val accentColor: String? = null,
    @SerialName("backdrop_color") val backdropColor: String? = null,
    @SerialName("card_style") val cards: String? = null,
    @SerialName("card_color") val cardColor: String? = null,
    @SerialName("app_wide") val appWide: Boolean = true,
)

/** A book a theme glows with. */
@Serializable
data class GlowBook(
    val id: String,
    val title: String,
    @SerialName("cover_url") val coverUrl: String? = null,
)
