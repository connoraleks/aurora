package live.bookworms.rules

import kotlinx.serialization.SerialName
import kotlinx.serialization.Serializable
import org.junit.Assert.assertEquals
import org.junit.Test

/** How somebody's bookcase stands on their page, and the numbers under their name, as the website has them. */
class ProfileBookcaseTest {
    @Serializable
    private data class Row(val arrange: String? = null, @SerialName("stack_series") val stackSeries: Boolean? = null, @SerialName("show_dates") val showDates: Boolean? = null, val pinned: List<String>? = null)

    @Serializable
    private data class Stands(val by: String, val order: String, val stackSeries: Boolean, val showDates: Boolean, val pinned: List<String>)

    @Test fun `it stands as they chose, and by status when that can't be`() = replay<Row?, Stands>("profile-bookcase") { row ->
        val bookcase = row?.run { ProfileBookcase.of(arrange, stackSeries, showDates, pinned) } ?: ProfileBookcase()
        bookcase.arrangement.run { Stands(by.key, order.key, stackSeries, bookcase.showDates, bookcase.pinned) }
    }

    @Serializable
    private data class Pins(val sections: List<String>, val pinned: List<String>)

    @Test fun `what they pinned comes first, in their order`() = replay<Pins, List<String>>("profile-pins") { (sections, pinned) ->
        ProfileBookcase(pinned = pinned).pinnedFirst(sections.map { ShelfSection(it, it, emptyList()) }).map(ShelfSection::key)
    }

    @Serializable
    private data class Counts(val read: Int, val year: Int, val reading: Int, val dates: Boolean)

    @Serializable
    private data class Number(val value: Int, val label: String, val opens: String?)

    @Test fun `the numbers under their name`() = replay<Counts, List<Number>>("profile-numbers") { (read, year, reading, dates) ->
        BigNumber.header(read, year, reading, dates).map { Number(it.value, it.label, it.opens?.name?.lowercase()) }
    }

    @Test fun `a shelf is pinned whichever way its id is written`() {
        val shelf = ShelfSection("shelf-0A-B", "Beach", emptyList())
        assertEquals(listOf(shelf), ProfileBookcase(pinned = listOf("shelf-0a-b")).pinnedFirst(listOf(shelf)))
    }
}
