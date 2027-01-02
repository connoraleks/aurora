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

    @Serializable
    private data class ByThen(val perDay: Double?, val percent: Double, val day: String)

    @Test fun `says how far you'll be by then like the website`() = replay<ByThen, Int?>("meeting-by-then") { Estimates.percentBy(FinishEstimate("", it.perDay), it.percent, "2027-01-04", it.day) }

    @Test fun `a meeting's day and time stay whole when the line breaks`() {
        assertEquals("Mon, Jan\u00A04, 7:30\u00A0PM\u00A0EST", MeetingTimes.text("2027-01-05T00:30:00Z", "America/New_York", withZone = true))
    }

    @Serializable
    private data class Starting(val next: String, val current: String?)

    @Serializable
    private data class StartWords(val question: String, val detail: String?, val tells: String, val notYet: String, val days: Int)

    @Test fun `asks before a book starts like the website`() = replay<Starting, StartWords>("club-start-book") {
        ClubBooks.startQuestion(it.next, it.current).run { StartWords(question, detail, ClubBooks.START_TELLS, ClubBooks.NOT_YET, ClubBooks.FINISH_DAYS) }
    }

    @Serializable
    private data class Since(val at: String?, val zone: String)

    @Test fun `says since when a club reads its book like the website`() = replay<Since, String?>("club-reading-since") { ClubBooks.readingSince(it.at, "2027-01-04", ZoneId.of(it.zone)) }

    @Serializable
    private data class FinishDay(val whole: String, val short: String?)

    @Test fun `says how far off the day is like the website`() = replay<String?, FinishDay>("club-finish-by") { FinishDay(ClubBooks.finishBy(it, "2027-01-04"), ClubBooks.finishByShort(it, "2027-01-04")) }

    @Serializable
    private data class Lined(val next: String?, val finished: Int)

    @Serializable
    private data class Wished(val inCommon: Int, val lists: Int)

    @Test fun `says how many polls are open like the website`() = replay<Int, String>("club-polls-status") { ClubWords.polls(it) }
    @Test fun `says what the wishlists have in common like the website`() = replay<Wished, String>("club-wishlists-status") { ClubWords.wishlists(it.inCommon, it.lists) }
    @Test fun `says what a club's books are like the website`() = replay<Lined, String>("club-books-status") { ClubBooks.status(it.next, it.finished) }

    @Serializable
    private data class On(val clubId: String, val bookId: String?, val clubBookId: String?, val readers: Int, val meeting: Meets?) {
        @Serializable
        data class Meets(val id: String, val title: String, val startsAt: String, val timeZone: String)
    }

    @Test fun `picks the club for the book you're in like the website`() = replay<List<On>, String?>("club-reading") { all ->
        ClubBooks.reading("salt", all.map { ClubOn(it.clubId, it.bookId, it.clubBookId, it.meeting?.startsAt, it.readers) })?.clubId
    }

    @Serializable
    private data class CardLine(val clubName: String, val meetingAt: String?, val finishBy: String?, val today: String, val zone: String)

    @Test fun `says what your club is up to on its book's card like the website`() = replay<CardLine, String>("club-card-line") { ClubBooks.cardLine(it.clubName, it.meetingAt, it.finishBy, it.today, ZoneId.of(it.zone)) }

    @Test fun `a day is picked from the book's own, or four weeks from now`() {
        assertEquals(listOf("2027-02-01", "2027-01-04", "2027-02-01", "2027-03-09"), listOf(null, "2027-01-04", "2027-01-03", "2027-03-09").map { ClubBooks.firstDay(it, "2027-01-04") })
    }

    @Test fun `a moment that can't be read says nothing`() {
        assertNull(ClubBooks.readingSince("infinity", "2027-01-04", ZoneId.of("UTC")))
        assertEquals("With Tidewater", ClubBooks.cardLine("Tidewater", "infinity", null, "2027-01-04", ZoneId.of("UTC")))
    }

    @Test fun `only who runs it is an admin`() {
        assertEquals(listOf(true, true, false), ClubRole.entries.map { it.isAdmin })
        assertNull(ClubRole.Member.label)
    }

    @Serializable
    private data class StoredRoom(@SerialName("room_shelf") val shelf: JsonElement? = null, @SerialName("room_keepsakes") val keepsakes: JsonElement? = null)

    @Serializable
    private data class Decorated(val shelf: String, val keepsakes: List<String>)

    @Test fun `reads how a room is decorated like the website`() = replay<StoredRoom?, Decorated>("room-look") { stored ->
        RoomLook.of(stored?.shelf, stored?.keepsakes).run { Decorated(shelf.key, keepsakes.map { it.key }) }
    }

    @Test fun `knows the same title by the same key as the website`() = replay<String, String>("title-keys", BookTitles::key)

    @Serializable
    private data class Book(val id: String, val title: String, val authors: List<String>, @SerialName("cover_url") val cover: String?, val readers: List<String> = emptyList()) {
        fun known() = SpaceBook(id, title, authors, cover)
        fun shared() = SharedBook(known(), readers)
    }

    @Serializable
    private data class Shelves(val current: Book?, val finished: List<Book>, val favorite: String?)

    @Serializable
    private data class OnShelf(val last: String?, val others: List<String>)

    @Test fun `puts the same books on a room's shelf as the website`() = replay<Shelves, OnShelf>("room-shelf") { asked ->
        RoomBooks.of(asked.current?.known(), asked.finished.map(Book::known), asked.favorite).run { OnShelf(last?.id, others.map { it.id }) }
    }

    @Serializable
    private data class Places(val members: Int, val seals: Int)

    @Serializable
    private data class Shown(val members: Int, val more: Int)

    @Test fun `hangs as many portraits as the website`() = replay<Places, Shown>("room-portraits") { asked ->
        val members = List(asked.members) { it }
        Portraits.of(members, asked.seals).run {
            assertEquals(members.take(this.members.size), this.members)
            Shown(this.members.size, more)
        }
    }

    @Serializable
    private data class InCommon(val books: List<Book>, val members: Int)

    @Serializable
    private data class SharedWords(val empty: String, val line: Top?) {
        @Serializable
        data class Top(val text: String, val book: String)
    }

    @Test fun `says what they have in common like the website`() = replay<InCommon, SharedWords>("shared-books") { asked ->
        SharedWords(SharedBooks.empty(asked.members), SharedBooks.line(asked.books.map(Book::shared), asked.members)?.let { SharedWords.Top(it.text, it.book.id) })
    }

    @Serializable
    private data class WhenWords(val short: String?, val long: String?)

    @Test fun `says when a club read a book like the website`() = replay<ReadWhen, WhenWords>("club-read-when") { WhenWords(it.text(), it.text(long = true)) }

    @Test fun `offers the years of a past book like the website`() = replay<String, List<Int>>("club-past-years", ClubPastBooks::years)

    @Serializable
    private data class MonthsOf(val year: Int, val today: String)

    @Test fun `offers the months of a year like the website`() = replay<MonthsOf, List<Int>>("club-past-months") { ClubPastBooks.months(it.year, it.today) }

    @Serializable
    private data class Ideas(val shared: List<String>, val has: List<String>)

    @Test fun `knows which the club may have read like the website`() = replay<Ideas, List<String>>("club-past-ideas") { asked ->
        val book = { said: String -> SpaceBook(said.substringBefore('|'), said.substringAfter('|'), emptyList()) }
        ClubPastBooks.ideas(asked.shared.map { SharedBook(book(it), emptyList()) }, asked.has.map(book)).map { it.book.id }
    }

    @Serializable
    private data class PastWords(val add: String, val readBy: String)

    @Test fun `counts past books like the website`() = replay<Int, PastWords>("club-past-words") { PastWords(ClubPastBooks.add(it), ClubPastBooks.readBy(it)) }

    @Test fun `a month that hasn't come goes when you pick this year`() {
        assertEquals(ReadWhen(2026, 11), ReadWhen(2027, 11).inYear(2026, "2027-02-10"))
        assertEquals(ReadWhen(2027, 2), ReadWhen(2026, 2).inYear(2027, "2027-02-10"))
        assertEquals(ReadWhen(2027, null), ReadWhen(2026, 3).inYear(2027, "2027-02-10"))
        assertEquals("a month never without a year", ReadWhen(), ReadWhen(2026, 3).inYear(null, "2027-02-10"))
    }

    @Test fun `names who read it like the website`() = replay<List<String>, String>("shared-readers", SharedBooks::readers)

    @Serializable
    private data class Two(val me: ClubRole, val them: ClubRole)

    @Serializable
    private data class May(val leave: Boolean, val edit: Boolean, val remove: Boolean, val role: Boolean)

    @Test fun `lets everybody do what the website does`() = replay<Two, May>("club-roles") { (me, them) -> May(me.canLeave, me.isAdmin, me.canRemove(them), me.canChangeRole(them)) }

    @Test fun `says why somebody can't be invited like the website`() = replay<InviteState, String?>("invite-states") { it.label }

    @Test fun `can't invite somebody for a reason it doesn't know yet`() = assertEquals(listOf(InviteState.Invited, InviteState.Unavailable), listOf(InviteState.of("invited"), InviteState.of("on_holiday")))

    @Serializable
    private data class Refused(val said: String?)

    @Test fun `says why an invite was refused like the website`() = replay<Refused, String>("invite-refusals") { ClubWords.inviteRefused(it.said) }

    @Test fun `counts what was reported like the website`() = replay<Int, String>("club-reports", ClubWords::reports)
}
