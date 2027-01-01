package live.bookworms.rules

import kotlinx.serialization.json.JsonElement
import kotlinx.serialization.json.JsonPrimitive

/** A friendly title a club hands out. Only firsts get one, and never for doing least (src/domain/club-superlatives.ts). */
enum class Superlative(internal val key: String, val title: String) {
    Talker("talker", "Conversation starter"),
    Regular("regular", "Meeting regular"),
    Finisher("finisher", "Sees books through"),
    PageTurner("page_turner", "Page turner"),
    Tastemaker("tastemaker", "Tastemaker"),
}

/** Who holds it: one member, or two who share it, for the [amount] each of them did. */
data class HeldTitle(val which: Superlative, val amount: Int, val holders: List<String>) {
    val reason: String get() = when (which) {
        Superlative.Talker -> Words.counted(amount, "comment")
        Superlative.Regular -> "Going to ${Words.counted(amount, "meeting")}"
        Superlative.Finisher -> "Finished ${Words.counted(amount, "club book")}"
        Superlative.PageTurner -> "Read ${Words.counted(amount, "page")}"
        Superlative.Tastemaker -> Words.counted(amount, "pick the club voted in", "picks the club voted in")
    } + if (holders.size > 1) " each" else ""
}

/** The titles of a club's last [DAYS] days, once those who run it switched them [on]. */
data class Superlatives(val on: Boolean = false, val members: Int = 0, val titles: List<HeldTitle> = emptyList()) {
    /** What's said while there are none. */
    val note: String? get() = when {
        titles.isNotEmpty() -> null
        members < MEMBERS_NEEDED -> SMALL
        else -> "No titles yet. They show up as the club talks, meets and reads."
    }

    /** What [userId] is called. */
    fun of(userId: String): String? = titles.takeIf { on }?.find { userId in it.holders }?.which?.title

    companion object {
        const val DAYS = 90
        const val MEMBERS_NEEDED = 3
        const val SMALL = "Titles start once the club has $MEMBERS_NEEDED members."
        private const val MOST_HOLDERS = 2

        /** From what the database answers, which is nothing for who isn't in the club. What this version doesn't know is left out. */
        fun of(stored: JsonElement?): Superlatives? {
            val all = stored.parts ?: return null
            val titles = all["titles"].items.mapNotNull { row ->
                val title = row.parts ?: return@mapNotNull null
                val which = Superlative.entries.find { it.key == title["key"].text } ?: return@mapNotNull null
                val holders = title["holders"].items.mapNotNull { it.text }.take(MOST_HOLDERS)
                title["amount"].whole()?.takeIf { holders.isNotEmpty() }?.let { HeldTitle(which, it, holders) }
            }
            return Superlatives(all["enabled"].yes, all["members"].whole() ?: 0, titles.distinctBy { it.which }.sortedBy { it.which })
        }

        /** Null for none. A count can come as text. */
        private fun JsonElement?.whole(): Int? = (this as? JsonPrimitive)?.content?.toDoubleOrNull()?.takeIf { it.isFinite() && it > 0 }?.toInt()
    }
}
