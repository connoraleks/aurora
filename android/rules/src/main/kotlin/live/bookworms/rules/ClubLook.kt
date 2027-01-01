package live.bookworms.rules

import kotlinx.serialization.SerialName
import kotlinx.serialization.Serializable
import kotlinx.serialization.json.JsonElement
import kotlinx.serialization.json.JsonNull
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive

/** What somebody is to a club. */
@Serializable
enum class ClubRole(/** Said beside a name, and nothing for most. */ val label: String?) {
    @SerialName("owner") Owner("Owner"),
    @SerialName("admin") Admin("Admin"),
    @SerialName("member") Member(null);

    /** Whether they run it. */
    val isAdmin: Boolean get() = this != Member

    // As the database has it (src/domain/club-roles.ts).

    /** The owner hands it over first, or deletes it. */
    val canLeave: Boolean get() = this != Owner

    fun canRemove(them: ClubRole): Boolean = them != Owner && (this == Owner || this == Admin && them == Member)

    /** Makes somebody an admin, or a member again. */
    fun canChangeRole(them: ClubRole): Boolean = this == Owner && them != Owner
}

/** How a club looks (src/domain/club-look.ts): an emblem, which is a bookplate, a motto printed in its ink, and the [color] of its pages, "#rrggbb". */
@Serializable
data class ClubLook(val emblem: Bookplate? = null, /** Empty for none. */ val motto: String = "", val color: String? = null) {
    /** What the emblem and the motto are printed in. */
    val ink: PlateInk get() = emblem?.ink ?: PlateInk.Charcoal

    /** The color it picked, or else its emblem's ink. Null for a club with neither. */
    val shownColor: String? get() = color ?: emblem?.ink?.color

    /** What its pages wear. Null for the app's own look. */
    val theme: PageTheme? get() = shownColor?.let { PageTheme(backdrop = "custom", backdropColor = it, accent = "custom", accentColor = it) }

    /** Each in its column, as the club keeps them, and null for what it doesn't have. */
    val stored: JsonObject get() = JsonObject(mapOf("emblem" to (emblem?.stored ?: JsonNull), "motto" to JsonPrimitive(cleanMotto(motto).ifEmpty { null }), "color" to JsonPrimitive(cleanColor(color))))

    /** As it's stored: the motto on one line. */
    val clean: ClubLook get() = copy(motto = cleanMotto(motto))

    /** What's different here from how it [was], on a look as it's [now]: somebody else may have picked the rest meanwhile. */
    fun on(now: ClubLook, was: ClubLook) = ClubLook(if (emblem == was.emblem) now.emblem else emblem, if (motto == was.motto) now.motto else motto, if (color == was.color) now.color else color)

    /** What's read out for the emblem. */
    fun emblemLabel(club: String? = null): String {
        val parts = listOfNotNull(emblem?.motif?.label?.lowercase(), emblem?.initials?.takeIf(String::isNotEmpty)?.let { "initials ${it.toList().joinToString(" ")}" })
        return "${club?.let { "${Words.possessive(it)} emblem" } ?: "Club emblem"}: ${parts.joinToString()}"
    }

    companion object {
        const val MOST_MOTTO = 60
        private val color = Regex("#?([0-9a-f]{6})")
        private val gaps = Regex("\\s+")

        /** From what's kept, without what this app can't draw. */
        fun of(emblem: JsonElement?, motto: JsonElement?, color: JsonElement?) = ClubLook(
            Bookplate.of(emblem), cleanMotto(motto.text.orEmpty()), cleanColor(color.text),
        )

        private fun cleanColor(said: String?): String? = said?.trim()?.lowercase()?.let(color::matchEntire)?.let { "#${it.groupValues[1]}" }

        fun oneLine(typed: String) = typed.replace(gaps, " ").trim()

        /** On one line, and no longer than the database takes it. */
        fun cleanMotto(typed: String): String {
            val line = oneLine(typed)
            return line.substring(0, line.offsetByCodePoints(0, minOf(MOST_MOTTO, line.codePointCount(0, line.length)))).trimEnd()
        }
    }
}
