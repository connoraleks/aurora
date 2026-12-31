package live.bookworms.rules

import java.time.ZoneId
import kotlinx.serialization.SerialName
import kotlinx.serialization.Serializable
import kotlinx.serialization.json.JsonElement
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Test

/** How a club looks, what it says and who is where in its book, as the website has it. */
class ClubsTest {
    @Serializable
    private data class Stored(val emblem: JsonElement? = null, val motto: JsonElement? = null, val color: JsonElement? = null)

    @Serializable
    private data class Look(val emblem: Bookplate?, val motto: String, val color: String?, val ink: PlateInk, val shown: String?, val theme: Wears?) {
        @Serializable
        data class Wears(val backdrop: String?, val accent: String?)
    }

    @Test fun `reads a club's look like the website`() = replay<Stored, Look>("club-look") { stored ->
        val look = ClubLook.of(stored.emblem, stored.motto, stored.color)
        Look(look.emblem, look.motto, look.color, look.ink, look.shownColor, look.theme?.let {
            assertEquals("custom custom", "${it.backdrop} ${it.accent}")
            Look.Wears(it.backdropColor, it.accentColor)
        })
    }

    @Serializable
    private data class Emblem(val emblem: JsonElement, val club: String?)

    @Test fun `reads an emblem out like the website`() = replay<Emblem, String>("club-emblem") { ClubLook.of(it.emblem, null, null).emblemLabel(it.club) }

    @Serializable
    private data class Card(val mine: Double?, val average: Double?, val readers: Int, val comments: Int, val nominations: Int)

    @Serializable
    private data class CardWords(val mine: String, val average: String?, val comments: String, val voting: String, val nominating: String)

    @Test fun `says on a card what the website says`() = replay<Card, CardWords>("club-card-words") {
        CardWords(ClubWords.yours(it.mine), ClubWords.average(it.average, it.readers), ClubWords.newComments(it.comments), ClubWords.round(true, it.nominations), ClubWords.round(false, it.nominations))
    }

    @Serializable
    private data class Invited(val inviter: String?, val members: Int, val book: String?, val club: String)

    @Serializable
    private data class InviteWords(val line: String, val declined: String)

    @Test fun `says who invited you like the website`() = replay<Invited, InviteWords>("club-invite-words") {
        InviteWords(ClubWords.invitation(it.inviter, it.members, it.book), ClubWords.declined(it.club))
    }

    @Serializable
    private data class Standing(val rows: List<At>, val me: String?) {
        @Serializable
        data class At(@SerialName("user_id") val userId: String, @SerialName("progress_percent") val percent: Double)
    }

    @Test fun `says where you stand like the website`() {
        val names = mapOf("me" to "Me Myself", "ana" to "Ana", "ben" to "Ben")
        replay<Standing, String>("club-standing") { asked -> ClubWords.standing(asked.rows.map { ClubPlace(it.userId, it.percent) }, asked.me, names::getValue) }
    }

    @Serializable
    private data class Room(val stored: JsonElement, val clubBooks: Int)

    @Serializable
    private data class Read(val since: String, val founder: String?, val booksRead: Int, val members: Map<String, MemberReading>, val sharedCount: Int, val shared: List<Shared>, val stats: List<RoomStat>) {
        @Serializable
        data class Shared(val id: String, val readers: List<String>)
    }

    @Test fun `reads what a club has read like the website`() = replay<Room, Read?>("club-room") { asked ->
        ClubRoom.of(asked.stored)?.run { Read(since, founder, booksRead, members, sharedCount, shared.map { Read.Shared(it.book.id, it.readers) }, stats(asked.clubBooks, "2027-01-04", ZoneId.of("America/New_York"))) }
    }

    @Serializable
    private data class Line(val current: String?, val percent: Double?, val finished: Boolean, val thisYear: Int?, val allTime: Int?)

    @Test fun `says of a member what the website says`() = replay<Line, String>("club-member-line") {
        ClubRoom.memberLine(it.current, it.percent?.let { at -> ClubPlace("ana", at, it.finished) }, it.thisYear?.let { year -> MemberReading(year, it.allTime!!) }, "2026-12-05T01:30:00.123+00:00")
    }

    @Serializable
    private data class Badge(val role: ClubRole, val founder: String?)

    @Test fun `gives a member the website's badge`() = replay<Badge, String?>("club-member-badge") { ClubRoom.memberBadge("me", it.role, it.founder) }

    @Serializable
    private data class Running(val rows: List<Runner>, val me: String?, val gap: Double = 0.0) {
        @Serializable
        data class Runner(@SerialName("user_id") val userId: String, val percent: Double, @SerialName("week_ago_percent") val weekAgo: Double, val finished: Boolean)

        fun race() = rows.map { Race.Row(it.userId, it.percent, it.weekAgo, it.finished) }
    }

    @Serializable
    private data class Spot(@SerialName("user_ids") val userIds: List<String>, val position: Double)

    @Test fun `puts readers on the line like the website`() = replay<Running, List<Spot>>("race-spots") { asked -> Race.spots(asked.race(), asked.me).map { Spot(it.userIds, it.position) } }

    @Test fun `keeps their faces apart like the website`() = replay<Running, List<Double>>("race-places") { asked ->
        Race.places(Race.spots(asked.race(), asked.me), 100.0, asked.gap).map { Math.round(it * 1000) / 1000.0 }
    }

    @Test fun `faces that wouldn't all fit stand closer`() {
        val spots = List(5) { Race.Spot(listOf("$it"), 100.0 - it) }
        assertEquals(listOf(100.0, 75.0, 50.0, 25.0, 0.0), Race.places(spots, 100.0, 40.0))
        assertEquals("alone there's nobody to make room for", listOf(50.0), Race.places(listOf(Race.Spot(listOf("me"), 50.0)), 100.0, 400.0))
    }

    @Test fun `knows who passed you like the website`() = replay<Running, List<String>>("race-passed") { Race.passedYou(it.race(), it.me) }

    @Test fun `reads the line out`() {
        val rows = listOf(Race.Row("me", 42.9), Race.Row("ana", 12.0, finished = true), Race.Row("ben", 71.2))
        assertEquals("ana finished, ben 71%, You 42%", Race.spoken(rows, "me") { if (it == "me") "You" else it })
        val crowd = List(6) { Race.Row("$it", 10.0) }
        assertEquals("nobody is left out", 6, Race.spoken(crowd, null) { it }.split(", ").size)
    }

    @Serializable
    private data class Week(@SerialName("user_id") val userId: String, @SerialName("days_this_week") val days: Int, @SerialName("books_this_year") val books: Int, val streak: Int)

    @Test fun `ranks a week like the website`() = replay<List<Week>, List<String>>("race-board") { weeks -> Race.ranked(weeks.map { Race.Week(it.userId, it.days, it.books, it.streak) }).map { it.userId } }

    @Serializable
    private data class Code(val code: String, val shown: String, val whole: Boolean)

    @Test fun `reads a code like the website`() = replay<String, Code>("invite-codes") { Code(InviteCodes.normalize(it), InviteCodes.format(it), InviteCodes.isWhole(it)) }

    @Test fun `finds the code in what was pasted`() {
        for (pasted in listOf("https://bookworms.live/join/N7J9Z83NQA", " https://bookworms.live/join/n7j9z-83nqa?from=ana ", "Join us! https://bookworms.live/join/N7J9Z83NQA/", "n7j9z 83nqa")) assertEquals(pasted, "N7J9Z83NQA", InviteCodes.extract(pasted))
        assertEquals("", InviteCodes.extract("  "))
    }

    @Serializable
    private data class Meeting(val at: String, val zone: String, val named: Boolean)

    @Test fun `says when a club meets like the website`() = replay<Meeting, String>("meeting-time") { MeetingTimes.text(it.at, it.zone, it.named).replace('\u00A0', ' ') }

    @Test fun `a meeting's day and time stay whole when the line breaks`() {
        assertEquals("Mon, Jan\u00A04, 7:30\u00A0PM\u00A0EST", MeetingTimes.text("2027-01-05T00:30:00Z", "America/New_York", withZone = true))
    }

    @Test fun `only who runs it is an admin`() {
        assertEquals(listOf(true, true, false), ClubRole.entries.map { it.isAdmin })
        assertNull(ClubRole.Member.label)
    }
}
