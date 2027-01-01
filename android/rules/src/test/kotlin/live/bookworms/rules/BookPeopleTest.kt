package live.bookworms.rules

import kotlinx.serialization.SerialName
import kotlinx.serialization.Serializable
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.boolean
import kotlinx.serialization.json.double
import kotlinx.serialization.json.intOrNull
import org.junit.Assert.assertEquals
import org.junit.Test

/** Your people on a book's page, as the website and the iPhone say it. */
class BookPeopleTest {
    private fun person(id: String, status: String = "reading", percent: Double = 0.0, rating: Int? = null, friend: Boolean = true, updated: String = "") = BookPerson(id, id, id, null, status, percent, "ebook", rating, friend, updated)

    @Test fun `who stands first`() = replay<List<List<JsonPrimitive>>, List<String>>("book-people-order") { rows ->
        BookPeople.sorted(rows.map { (id, status, percent, rating, friend, updated) -> person(id.content, status.content, percent.double, rating.intOrNull, friend.boolean, updated.content) }).map { it.id }
    }

    private operator fun <T> List<T>.component6() = this[5]

    @Serializable
    private data class Where(val status: String, val percent: Double)

    @Test fun `where they are with it`() = replay<Where, String>("book-person-line") { BookPeople.line(it.status, it.percent) }

    @Test fun `how they read it`() = replay<Map<String, String>, String?>("book-person-note") { BookPeople.note(it.getValue("status"), it["format"]) }

    @Test fun `what a club has to do with it`() {
        assertEquals(listOf("is reading this", "read this", "has this lined up"), listOf("current", "finished", "upcoming").map(BookPeople::clubLine))
    }

    @Test fun `all of them in one line`() = replay<List<List<String>>, String?>("book-people-fold") { people -> BookPeople.fold(people.map { (name, status) -> name to status }) }

    @Test fun `a status nobody knows yet is somebody who has it`() {
        assertEquals("has it", BookPeople.line("paused", 40.0))
        assertEquals(listOf("a", "b"), BookPeople.sorted(listOf(person("b", "paused"), person("a", "did_not_finish"))).map { it.id })
    }

    @Serializable
    private data class Pace(val text: String, val who: String)

    private fun time(id: String, name: String = id, days: Int? = null, place: Int? = null) = FinishTime(id, id, name, place = place, days = days)

    @Test fun `how quickly the others got through it`() = replay<List<List<JsonPrimitive>>, Pace?>("finish-pace") { rows ->
        FinishTimes.pace(rows.map { (id, name, days) -> time(id.content, name.content, days.intOrNull) }, "me")?.let { Pace(it.text, it.who.id) }
    }

    @Serializable
    private data class Reading(val day: Int?, @SerialName("progress_percent") val percent: Double?)

    @Test fun `who's still at it`() = replay<Reading, String>("finish-reading") { FinishTimes.reading(it.day, it.percent) }

    @Test fun `how it was read`() = replay<String?, String?>("finish-format", FinishTimes::format)

    @Test fun `finish times are for more than one`() {
        val (you, ana, leo) = listOf(time("me", days = 9, place = 2), time("ana", days = 7, place = 1), time("leo"))
        assertEquals(emptyList<FinishTime>(), FinishTimes.shown(listOf(you), "me"))
        assertEquals(listOf(ana, you, leo), FinishTimes.shown(listOf(ana, you, leo), "me"))
        assertEquals("You see where you are yourself above", listOf(leo), FinishTimes.stillReading(listOf(leo, time("me")), "me"))
        assertEquals(listOf(ana, you), FinishTimes.done(listOf(ana, you, leo)))
    }
}
