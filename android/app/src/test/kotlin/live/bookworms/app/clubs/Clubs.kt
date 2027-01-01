package live.bookworms.app.clubs

import live.bookworms.app.data.Club
import live.bookworms.app.data.ClubBook
import live.bookworms.app.data.ClubCard
import live.bookworms.app.data.ClubInvitation
import live.bookworms.app.data.ClubMember
import live.bookworms.app.data.FakeBackend
import live.bookworms.app.data.InviteLink
import live.bookworms.app.data.InviteOption
import live.bookworms.app.data.InvitedBook
import live.bookworms.app.data.ME
import live.bookworms.app.data.MyClub
import live.bookworms.app.data.NextMeeting
import live.bookworms.app.data.PendingInvite
import live.bookworms.app.friends.withPeople
import live.bookworms.rules.ClubPlace
import live.bookworms.rules.ClubRole
import live.bookworms.rules.ClubRoom
import live.bookworms.rules.InviteState
import live.bookworms.rules.MemberReading
import live.bookworms.rules.Race
import live.bookworms.rules.SharedBook
import live.bookworms.rules.SpaceBook

/** What Tidewater's members have in common, those most of them read first. */
private val common = listOf("Middlemarch" to listOf(ME, "ana", "leo"), "Dune" to listOf(ME, "ana", "somebody"), "Rebecca" to listOf("ana", "leo"), "Kindred" to listOf(ME, "leo"), "Beloved" to listOf(ME, "ana"), "Circe" to listOf("ana", "leo"))
    .map { (title, readers) -> SharedBook(SpaceBook("b-$title", title), readers) }

val ROAD = SpaceBook("salt", "The Salt Road", listOf("Ines Duarte"))

/** You own Tidewater, which reads The Salt Road, where Ana leads, and meets in January, with Ana, Leo and somebody who isn't there anymore; and you are in Quiet Pages, which has no book. Leo asked you into Moss & Ink. */
fun FakeBackend.withClubs() = apply {
    withPeople()
    clubs = listOf(MyClub("tide", "Tidewater", ClubRole.Owner, 4, "Sea stories, once a month."), MyClub("quiet", "Quiet Pages", ClubRole.Member, 2))
    clubCards = mapOf(
        "tide" to ClubCard("tide", ROAD, "cb-salt", mine = 41.0, average = 51.4, readers = 3, newComments = 3, meeting = NextMeeting("m-1", "2027-01-07T19:00:00+00:00", "America/New_York")),
        "quiet" to ClubCard("quiet"),
    )
    invitations = listOf(ClubInvitation("i-moss", "moss", "Moss & Ink", 5, "Gothic, mostly.", InvitedBook("Rebecca"), "Leo Park"))
    clubPages = mapOf("tide" to Club(
        "tide", "Tidewater", ClubRole.Owner, "Sea stories, once a month.",
        members = listOf(ClubMember(ME, ClubRole.Owner, "2026-12-14T10:00:00+00:00", you), ClubMember("ana", ClubRole.Admin, "2026-12-14T11:00:00+00:00", somebody("ana")), ClubMember("leo", ClubRole.Member, "2026-12-15T10:00:00+00:00", somebody("leo")), ClubMember("left", ClubRole.Member, "2026-12-16T10:00:00+00:00")),
        books = listOf(ClubBook("cb-salt", ROAD, current = true)), finished = listOf("Persuasion", "Ulysses", "Emma").map { ClubBook("cb-$it", SpaceBook("b-$it", it), current = false) },
    ))
    places = mapOf("cb-salt" to listOf(ClubPlace(ME, 41.0), ClubPlace("ana", 71.4), ClubPlace("leo", 12.0)))
    meetings = listOf(chapters())
    rooms = mapOf("tide" to ClubRoom("2026-12-14T10:00:00+00:00", ME, 124, mapOf(ME to MemberReading(9, 40), "ana" to MemberReading(31, 1_204), "leo" to MemberReading(0, 8)), 21, common))
    askable = mapOf("tide" to listOf(
        InviteOption(somebody("ana"), friend = true, InviteState.Member), InviteOption(somebody("ines"), friend = true, InviteState.Declined), InviteOption(somebody("priya"), friend = true, InviteState.CanInvite),
        InviteOption(somebody("tom"), friend = false, InviteState.CanInvite), InviteOption(somebody("quiet"), friend = false, InviteState.Unavailable),
    ))
    pending = mapOf("tide" to listOf(PendingInvite("p-tom", somebody("tom"))))
    links = mapOf("tide" to listOf(InviteLink("l-1", "ABCDE23456", ClubRole.Member, "2027-01-07T12:00:00+00:00", null, 2, false), InviteLink("l-2", "FGHJK23456", ClubRole.Admin, "2027-01-30T12:00:00+00:00", 5, 1, false)))
    weeks = mapOf("tide" to listOf(Race.Week("leo", 0, 0, 0), Race.Week(ME, 3, 1, 1), Race.Week("ana", 5, 31, 12)))
}
