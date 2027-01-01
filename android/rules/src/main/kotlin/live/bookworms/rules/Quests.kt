package live.bookworms.rules

import kotlinx.serialization.Serializable

/**
 * Something a club does together, which leaves a seal once it's [earned] (src/domain/competition.ts):
 * so many [pages] in a [month] ("2026-12-01"), or else everyone past halfway in a book by the meeting.
 */
@Serializable
data class Quest(val id: String, val pages: Boolean, val month: String?, val bookTitle: String?, val target: Int, val earned: Boolean) {
    val title: String get() = if (pages) "Read ${Words.formatCount(target)} pages together${month?.let { " in ${Days.text(it, "MMMM")}" }.orEmpty()}" else "Everyone past halfway in ${bookTitle ?: "the club read"} by the meeting"

    /** What it's remembered as. */
    val seal: String get() = if (pages) "${month?.let { "${Days.text(it, "MMMM yyyy")}: " }.orEmpty()}${Words.formatCount(target)} pages together" else "Halfway together: ${bookTitle ?: "a club read"}"

    /** What its seal is called. */
    val says: String get() = if (earned) seal else "Not yet: $title"
}

/** How many seals a club has [earned], the ones its page shows, and what's next (src/domain/club-room.ts). */
data class Trophies(val earned: Int, val seals: List<Quest>, val next: String?) {
    companion object {
        private const val MOST = 6

        fun of(quests: List<Quest>): Trophies {
            val (earned, open) = quests.partition(Quest::earned)
            // There's always room for one to earn.
            return Trophies(earned.size, earned.take(MOST) + open.take((MOST - earned.size).coerceAtLeast(1)), open.firstOrNull()?.title?.let { "Next: ${it.replaceFirstChar(Char::lowercase)}" })
        }
    }
}
