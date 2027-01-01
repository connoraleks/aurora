package live.bookworms.app.clubs

import live.bookworms.app.data.FakeBackend
import live.bookworms.app.data.Meeting
import live.bookworms.app.data.Rsvp
import live.bookworms.rules.Coming
import live.bookworms.rules.SpaceBook

/** When Tidewater meets next, in a week at 2 PM in New York. Ana comes and Leo may. */
fun FakeBackend.chapters() = Meeting(
    "m-1", "tide", "Chapters 1 to 9", "2027-01-07T19:00:00+00:00", "2027-01-07T20:30:00+00:00", "America/New_York", "The Anchor, back room", "https://meet.example/abc", "Bring cake, and your favorite line.", "cb-salt", ROAD.copy(authors = emptyList()),
    listOf(Rsvp("ana", Coming.Going, somebody("ana")), Rsvp("leo", Coming.Maybe, somebody("leo"))),
)

/** The one after that, about nothing in particular, and two that are over. */
fun FakeBackend.withMeetings() = apply {
    withClubs()
    meetings = meetings + Meeting("m-2", "tide", "Book club", "2027-02-04T19:00:00+00:00", zone = "America/New_York") +
        Meeting("m-old", "tide", "Emma, all of it", "2026-12-10T19:00:00+00:00", "2026-12-10T20:30:00+00:00", "America/New_York", clubBookId = "cb-Emma", book = SpaceBook("b-Emma", "Emma"), rsvps = listOf(Rsvp("ana", Coming.Going, somebody("ana")), Rsvp("leo", Coming.No, somebody("leo")))) +
        Meeting("m-older", "tide", "First meeting", "2026-11-12T19:00:00+00:00", zone = "America/New_York")
}
