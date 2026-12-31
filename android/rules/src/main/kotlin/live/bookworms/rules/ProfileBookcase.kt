package live.bookworms.rules

import kotlinx.serialization.Serializable

/** How somebody's bookcase stands on their page, which they set once for all who see it (src/domain/profile-bookcase.ts). */
data class ProfileBookcase(
    val arrange: GroupBy = GroupBy.Status,
    val stackSeries: Boolean = false,
    /** Whether they show when they read each book. */
    val showDates: Boolean = true,
    /** The keys of the shelves that come first, in this order. */
    val pinned: List<String> = emptyList(),
) {
    /** The years are the dates, so with those hidden what they've read is one shelf. */
    val arrangement: LibraryArrangement
        get() {
            val by = if (arrange == GroupBy.Year && !showDates) GroupBy.Status else arrange
            return LibraryArrangement(by, if (by == GroupBy.Shelves) InsideOrder.Mine else InsideOrder.Recent, stackSeries)
        }

    /** The rest keep their order. A pin of a shelf that isn't there does nothing. */
    fun pinnedFirst(sections: List<ShelfSection>): List<ShelfSection> {
        val first = pinned.mapNotNull { pin -> sections.find { it.key.asPin() == pin } }.distinct()
        return first + (sections - first.toSet())
    }

    /** The years are the dates, so they can't be picked while those are hidden. */
    fun grouped(by: GroupBy): ProfileBookcase = if (by == GroupBy.Year && !showDates) this else copy(arrange = by)

    fun showingDates(on: Boolean): ProfileBookcase = copy(showDates = on, arrange = if (!on && arrange == GroupBy.Year) GroupBy.Status else arrange)

    /** The groups among [sections] that can be pinned, the pinned ones first. */
    fun choices(sections: List<ShelfSection>): List<PinChoice> = pinnedFirst(sections).map { PinChoice(it.key.asPin(), it.title, it.key.asPin() in pinned) }.filter { canBePinned(it.key) }

    /** With the group by this [key] pinned, or not. When there's no room, pins of groups that aren't [showing] anymore go first. */
    fun pinning(key: String, on: Boolean, showing: List<String>): Pinned {
        val next = (pinned - key).toMutableList()
        if (on) {
            if (!canBePinned(key)) return Pinned.Refused("That group can't be pinned.")
            next += key
            while (next.size > MAX_PINS) {
                val away = next.indexOfFirst { it !in showing }
                if (away < 0) return Pinned.Refused("You can pin $MAX_PINS groups. Unpin one first.")
                next.removeAt(away)
            }
        }
        return Pinned.Done(copy(pinned = next))
    }

    /** The pins as they're kept. */
    val storedPins: List<String> get() = clean(pinned).filter(::canBePinned)

    companion object {
        /** As many as fit at the top of a page. */
        private const val MAX_PINS = 12
        private const val LONGEST_PIN = 200

        /** What can't be read is as a page starts. */
        fun of(arrange: String?, stackSeries: Boolean?, showDates: Boolean?, pinned: List<String>?) = ProfileBookcase(
            GroupBy.entries.find { it.key == arrange } ?: GroupBy.Status, stackSeries == true, showDates != false,
            clean(pinned.orEmpty()),
        )

        private fun clean(pins: List<String>) = pins.filter { it.isNotEmpty() && it.length <= LONGEST_PIN }.distinct().take(MAX_PINS)

        /** A group, and not a status or a year. */
        private fun canBePinned(key: String) = key.startsWith("shelf-") || key.startsWith("series-") || key.startsWith("author-") && key != "author-single" || key.startsWith("genre-") && key != "genre-none"

        /** The iPhone app writes a shelf's id in capitals, and pins it in small letters. */
        private fun String.asPin() = if (startsWith("shelf-")) lowercase() else this
    }
}

/** A group that can be pinned to the top. */
@Serializable
data class PinChoice(val key: String, val title: String, val pinned: Boolean)

/** What became of a pin. */
sealed interface Pinned {
    data class Done(val bookcase: ProfileBookcase) : Pinned
    data class Refused(val words: String) : Pinned
}

/** One of the numbers under a name (headerNumbers in src/domain/favorite-books.ts), and the books it [opens]. */
data class BigNumber(val value: Int, val label: String, val opens: Opens?) {
    enum class Opens { Books, Year, Reading, Trophies }

    companion object {
        /** Books [read], those of [thisYear], those they're [reading], and their [trophies]. A zero is left out, and this year's books can't be listed without the dates. */
        fun header(read: Int, thisYear: Int, reading: Int, trophies: Int, datesShown: Boolean): List<BigNumber> = listOf(
            BigNumber(read, if (read == 1) "book read" else "books read", Opens.Books),
            BigNumber(thisYear, "this year", Opens.Year.takeIf { datesShown }),
            BigNumber(reading, "reading now", Opens.Reading),
            BigNumber(trophies, if (trophies == 1) "trophy" else "trophies", Opens.Trophies),
        ).filter { it.value > 0 }
    }
}
