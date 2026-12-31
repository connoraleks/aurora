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
    private data class Counts(val read: Int, val year: Int, val reading: Int, val trophies: Int, val dates: Boolean)

    @Serializable
    private data class Number(val value: Int, val label: String, val opens: String?)

    @Test fun `the numbers under their name`() = replay<Counts, List<Number>>("profile-numbers") { (read, year, reading, trophies, dates) ->
        BigNumber.header(read, year, reading, trophies, dates).map { Number(it.value, it.label, it.opens?.name?.lowercase()) }
    }

    @Serializable
    private data class Choice(val arrange: String? = null, val stackSeries: Boolean? = null, val showDates: Boolean? = null, val pinned: List<String>? = null) {
        val made get() = ProfileBookcase.of(arrange, stackSeries, showDates, pinned)
    }

    @Serializable
    private data class Change(val from: Choice, val change: Choice)

    @Test fun `the years need their dates`() = replay<Change, Choice>("page-bookcase-change") { (from, change) ->
        val was = from.made
        val now = when {
            change.arrange != null -> was.grouped(change.made.arrange)
            change.showDates != null -> was.showingDates(change.showDates)
            else -> was.copy(stackSeries = change.stackSeries == true)
        }
        Choice(now.arrange.key, now.stackSeries, now.showDates, now.pinned)
    }

    @Serializable
    private data class Pinning(val pinned: List<String>, val key: String, val on: Boolean, val showing: List<String>)

    @Serializable
    private data class Answer(val pinned: List<String>? = null, val error: String? = null)

    @Test fun `a group is pinned while there's room, and only a group`() = replay<Pinning, Answer>("page-bookcase-pin") { (pinned, key, on, showing) ->
        when (val answer = ProfileBookcase(pinned = pinned).pinning(key, on, showing)) {
            is Pinned.Done -> Answer(answer.bookcase.pinned)
            is Pinned.Refused -> Answer(error = answer.words)
        }
    }

    @Test fun `the groups that can be pinned, the pinned ones first`() = replay<List<String>, List<PinChoice>>("page-bookcase-pins") { pinned ->
        ProfileBookcase(pinned = pinned).choices(listOf("reading", "author-a", "author-b", "author-c", "author-single").map { ShelfSection(it, it.uppercase(), emptyList()) })
    }

    @Test fun `only what can be pinned is kept`() = replay<List<String>, List<String>>("page-bookcase-stored") { ProfileBookcase(pinned = it).storedPins }

    @Test fun `a shelf's pin is found and taken off however its id is written`() {
        val pinned = ProfileBookcase(pinned = listOf("shelf-0a-b"))
        val choice = pinned.choices(listOf(ShelfSection("shelf-0A-B", "Beach", emptyList()))).single()
        assertEquals(PinChoice("shelf-0a-b", "Beach", true), choice)
        assertEquals(Pinned.Done(ProfileBookcase()), pinned.pinning(choice.key, false, emptyList()))
    }

    @Test fun `a shelf is pinned whichever way its id is written`() {
        val shelf = ShelfSection("shelf-0A-B", "Beach", emptyList())
        assertEquals(listOf(shelf), ProfileBookcase(pinned = listOf("shelf-0a-b")).pinnedFirst(listOf(shelf)))
    }
}
