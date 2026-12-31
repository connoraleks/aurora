package live.bookworms.rules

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

    companion object {
        /** As many as fit at the top of a page. */
        private const val MAX_PINS = 12
        private const val LONGEST_PIN = 200

        /** What can't be read is as a page starts. */
        fun of(arrange: String?, stackSeries: Boolean?, showDates: Boolean?, pinned: List<String>?) = ProfileBookcase(
            GroupBy.entries.find { it.key == arrange } ?: GroupBy.Status, stackSeries == true, showDates != false,
            pinned.orEmpty().filter { it.isNotEmpty() && it.length <= LONGEST_PIN }.distinct().take(MAX_PINS),
        )

        /** The iPhone app writes a shelf's id in capitals, and pins it in small letters. */
        private fun String.asPin() = if (startsWith("shelf-")) lowercase() else this
    }
}

/** One of the numbers under a name (headerNumbers in src/domain/favorite-books.ts), and the books it [opens]. */
data class BigNumber(val value: Int, val label: String, val opens: Opens?) {
    enum class Opens { Books, Year, Reading }

    companion object {
        /** Books [read], those of [thisYear], and those they're [reading]. A zero is left out, and this year's books can't be listed without the dates. */
        fun header(read: Int, thisYear: Int, reading: Int, datesShown: Boolean): List<BigNumber> = listOf(
            BigNumber(read, if (read == 1) "book read" else "books read", Opens.Books),
            BigNumber(thisYear, "this year", Opens.Year.takeIf { datesShown }),
            BigNumber(reading, "reading now", Opens.Reading),
        ).filter { it.value > 0 }
    }
}
