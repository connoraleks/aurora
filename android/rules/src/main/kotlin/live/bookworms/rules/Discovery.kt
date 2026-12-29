package live.bookworms.rules

import java.util.Locale
import kotlinx.serialization.Serializable

@Serializable
data class OutsideRating(val average: Double, val count: Int, val source: String)

/** One book Discover suggests, or one on an award's list (`Suggestion` in src/domain/discovery.ts). */
@Serializable
data class Suggestion(
    /** What "Not for me" keeps: one book across its editions. */
    val key: String,
    val bookId: String? = null,
    val candidate: FoundBook,
    /** Why it's here. Empty when the row's title says it all. */
    val reason: String = "",
    val rating: OutsideRating? = null,
    val pages: Int? = null,
    val moods: List<String> = emptyList(),
    val genres: List<String> = emptyList(),
    /** Friends who want or loved it. */
    val social: String? = null,
    /** On your Want to read already. */
    val onShelf: Boolean = false,
    /** Where you have it, on a page that shows your own books too. */
    val shelf: String? = null,
    /** Part of a list that stays whole, such as an award's year: nothing to turn down. */
    val whole: Boolean = false,
    /** Up for an award without winning it. */
    val runnerUp: Boolean = false,
) {
    val pageCount: Int? get() = pages ?: candidate.pageCount

    /** "4.2★ · 320 pages" */
    val meta: String? get() = listOfNotNull(
        rating?.let { String.format(Locale.US, "%.1f★", it.average) },
        pageCount?.let { "$it pages" },
    ).joinToString(" · ").ifEmpty { null }

    /** "Read", for a book past Want to read. */
    val shelfLabel: String? get() = if (onShelf) null else shelf?.let(SearchMatch::statusLabel)
}

@Serializable
data class SuggestionRow(val id: String, val title: String, val note: String? = null, val items: List<Suggestion> = emptyList()) {
    /** Two "Because you loved" rows share an id, so the title keeps them apart. */
    val key: String get() = "$id|$title"
}

/** Why a book isn't for you, and what Discover does about it. */
enum class Dismissal(val reason: String?, val later: Boolean = false) {
    NotInterested(null), NotMyKind("genre"), TooLong("length"), NotThisAuthor("author"), NotNow(null, later = true);

    /** Said after it, with Undo beside it. */
    fun note(pages: Int?, author: String?): String = when {
        later -> "Hidden for a month."
        this == NotMyKind -> "Fewer books like this from now on."
        this == TooLong && pages != null && pages > 0 -> "Under $pages pages from now on."
        this == NotThisAuthor && !author.isNullOrEmpty() -> "Nothing more by $author."
        else -> "It won't be suggested again."
    }
}

/** The small rules of Discover (src/domain/discovery.ts, DiscoverAPI.swift). */
object Discovery {
    data class Length(val key: String, val label: String, val note: String)

    val LENGTHS = listOf(
        Length("short", "Short", "under 250 pages"),
        Length("medium", "Medium", "250 to 450 pages"),
        Length("long", "Long", "450+ pages"),
    )

    /** [item] back where it stood in [before], in the rows as they are [now]: others may have gone, or come, since. */
    fun puttingBack(item: Suggestion, now: List<SuggestionRow>, before: List<SuggestionRow>): List<SuggestionRow> {
        val rows = now.toMutableList()
        before.forEachIndexed { place, row ->
            val spot = row.items.indexOfFirst { it.key == item.key }
            if (spot < 0) return@forEachIndexed
            val at = rows.indexOfFirst { it.key == row.key }
            if (at < 0) {
                // It was the last one in its row.
                rows.add(minOf(place, rows.size), row.copy(items = listOf(item)))
            } else if (rows[at].items.none { it.key == item.key }) {
                val items = rows[at].items
                rows[at] = rows[at].copy(items = items.take(spot) + item + items.drop(spot))
            }
        }
        return rows
    }
}

/** src/domain/awards.ts */
object Awards {
    /** "You've read 12 of 98 winners" */
    fun readLine(read: Int, total: Int): String = "You've read $read of ${Words.counted(total, "winner")}"
}
