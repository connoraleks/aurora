package live.bookworms.rules

import kotlinx.serialization.SerialName
import kotlinx.serialization.Serializable
import org.junit.Assert.assertEquals
import org.junit.Test

/** The words about a book some friends read together. */
class BuddyReadsTest {
    private fun someone(name: String, percent: Double? = null, joined: Boolean = true, rating: Int? = null) =
        BuddyMember(Person(name, name.lowercase(), name), joined, BuddyRole.Reader, percent, rating != null, rating)

    private fun read(
        joined: Boolean = true, role: BuddyRole = BuddyRole.Reader, ended: Boolean = false, invitedBy: String? = null,
        starts: String? = null, ends: String? = null, weeks: List<BuddyWeek> = emptyList(), members: List<BuddyMember> = emptyList(),
    ) = BuddyRead("r", ended, starts, ends, joined, role, invitedBy, SpaceBook("salt", "The Salt Road"), weeks, members)

    @Serializable
    private data class Summary(val joined: Boolean, @SerialName("invited_by") val invitedBy: String?, val names: List<String>)

    @Test fun `who it's with`() = replay<Summary, String>("buddy-summaries") { (joined, invitedBy, names) ->
        BuddyReads.with(read(joined = joined, invitedBy = invitedBy, members = (listOf("Me") + names).map { someone(it) }), me = "Me")
    }

    @Serializable
    private data class Line(val weeks: List<BuddyWeek>, @SerialName("starts_on") val starts: String?, @SerialName("ends_on") val ends: String?, val today: String)

    @Test fun `what this week asks`() = replay<Line, String?>("buddy-week-lines") { BuddyReads.week(read(starts = it.starts, ends = it.ends, weeks = it.weeks), it.today) }

    @Serializable
    private data class Reader(val name: String, val status: String, val percent: Double?)

    @Test fun `furthest first`() = replay<List<Reader>, List<String>>("buddy-standings") { all ->
        BuddyReads.standings(read(members = all.map { someone(it.name, it.percent, it.status == "joined") })).map { it.person.displayName }
    }

    @Test fun `where somebody is`() {
        assertEquals("Invited", BuddyReads.standing(someone("Ana", joined = false)))
        assertEquals("Not started", BuddyReads.standing(someone("Ana")))
        assertEquals("0%", BuddyReads.standing(someone("Ana", 0.0)))
        assertEquals("40%", BuddyReads.standing(someone("Ana", 40.9)))
        assertEquals("99%", BuddyReads.standing(someone("Ana", 99.9)))
        assertEquals("Finished", BuddyReads.standing(someone("Ana", 100.0)))
        assertEquals("Finished · 4.5★", BuddyReads.standing(someone("Ana", 100.0, rating = 9)))
        assertEquals("Finished · 4★", BuddyReads.standing(someone("Ana", 100.0, rating = 8)))
        assertEquals("Finished · 0.5★", BuddyReads.standing(someone("Ana", 100.0, rating = 1)))
    }

    @Test fun `who may change it`() {
        assertEquals(listOf(true, true, false), BuddyRole.entries.map { read(role = it).hosting })
        assertEquals(false, read(role = BuddyRole.Host, ended = true).hosting)
        assertEquals(false, read(role = BuddyRole.CoHost, joined = false).hosting)
    }

    @Test fun `a role nobody here knows is a reader`() {
        assertEquals(BuddyRole.CoHost, BuddyRole.of("cohost"))
        assertEquals(BuddyRole.Reader, BuddyRole.of("captain"))
        assertEquals(BuddyRole.Reader, BuddyRole.of(null))
        assertEquals(listOf("Host", "Co-host", null), BuddyRole.entries.map { it.label })
    }
}
