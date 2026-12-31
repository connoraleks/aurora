package live.bookworms.app.clubs

import live.bookworms.app.data.ClubCard
import live.bookworms.app.data.ClubInvitation
import live.bookworms.app.data.FakeBackend
import live.bookworms.app.data.InvitedBook
import live.bookworms.app.data.MyClub
import live.bookworms.app.data.NextMeeting
import live.bookworms.app.friends.withPeople
import live.bookworms.rules.ClubRole
import live.bookworms.rules.SpaceBook

val ROAD = SpaceBook("salt", "The Salt Road", listOf("Ines Duarte"))

/** You own Tidewater, which reads The Salt Road and meets in January, and are in Quiet Pages, which has no book. Leo asked you into Moss & Ink. */
fun FakeBackend.withClubs() = apply {
    withPeople()
    clubs = listOf(MyClub("tide", "Tidewater", ClubRole.Owner, 4, "Sea stories, once a month."), MyClub("quiet", "Quiet Pages", ClubRole.Member, 2))
    clubCards = mapOf(
        "tide" to ClubCard("tide", ROAD, "cb-salt", mine = 41.0, average = 51.4, readers = 3, newComments = 3, meeting = NextMeeting("m-1", "2027-01-07T19:00:00+00:00", "America/New_York")),
        "quiet" to ClubCard("quiet"),
    )
    invitations = listOf(ClubInvitation("i-moss", "moss", "Moss & Ink", 5, "Gothic, mostly.", InvitedBook("Rebecca"), "Leo Park"))
}
