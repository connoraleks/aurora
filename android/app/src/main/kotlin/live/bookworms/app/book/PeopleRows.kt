package live.bookworms.app.book

import java.time.Instant
import java.time.ZoneId
import live.bookworms.app.clubs.withYours
import live.bookworms.app.data.BookMeeting
import live.bookworms.app.data.Cheered
import live.bookworms.app.data.ClubCard
import live.bookworms.app.data.ReviewCard
import live.bookworms.app.data.ShelfRow
import live.bookworms.app.friends.Cheering
import live.bookworms.app.friends.without
import live.bookworms.rules.BookPeople
import live.bookworms.rules.BookPerson
import live.bookworms.rules.Days
import live.bookworms.rules.Estimates
import live.bookworms.rules.FinishEstimate
import live.bookworms.rules.FinishTime
import live.bookworms.rules.FinishTimes
import live.bookworms.rules.MeetingTimes
import live.bookworms.rules.Person
import live.bookworms.rules.Race
import live.bookworms.rules.Reviews

/** What the database said of your people and a book, asked for [at] that time (Ticks). */
data class BookReaders(val people: List<BookPerson>, val cards: List<ReviewCard>, val times: List<FinishTime>, val clubs: List<ClubOnBook>, val at: Long)

/** Your people as a book's page shows them (BookPeopleCard on the iPhone). */
internal data class PeopleRows(
    /** Yours, once somebody cheered or answered it. */
    val mine: ReviewCard?,
    /** One review in view, or somebody alone. */
    val shown: List<Row>,
    /** Everybody else, folded into one line. */
    val folded: List<Row>,
    val times: List<FinishTime>,
    /** Your clubs that have the book, those on it now first. */
    val clubs: List<Club> = emptyList(),
) {
    /** A club, what it has to do with the book, where everyone is in it when that's more than one, and how many comments are [fresh] to you. [people] are those on its line who can be named. */
    data class Club(val id: String, val clubBookId: String, val name: String, val line: String, val race: List<Race.Row>, val fresh: Int, val people: Map<String, Person>, val meets: Meets? = null)

    /** When a club meets about it, in words. */
    data class Meets(val id: String, val line: String)

    /** Somebody, with where they are and what they made of it. */
    data class Row(val person: Person, val status: String, val line: String, val note: String? = null, val didntFinish: Boolean = false, val rating: Int? = null, val card: ReviewCard? = null)

    val isEmpty: Boolean get() = mine == null && shown.isEmpty() && folded.isEmpty() && times.isEmpty() && clubs.isEmpty()

    companion object {
        /** Without anything of whoever is [blocked], and with the cheers you gave since. Your own place is your copy's to say ([mine]), and what's new is the cards' of your [clubs]. A club that isn't among [yours] anymore is left out, once those are known. How far you'll be when the first of them meets goes by your pace ([estimate]), in your time [zone]. */
        fun of(readers: BookReaders, me: String, blocked: Set<String>, cheering: Cheering, mine: ShelfRow?, clubs: Map<String, ClubCard>, yours: Set<String>?, estimate: FinishEstimate? = null, today: String = "", zone: String = ZoneId.systemDefault().id): PeopleRows {
            val cards = readers.cards.filter { it.user.id !in blocked }.map { it.copy(cheers = cheering.over(Cheered.Review(it.id), it.cheers, readers.at)).without(blocked) }.associateBy { it.user.id }
            val people = readers.people.filter { it.id !in blocked && it.id != me }
            // Somebody whose shelves everybody may see left stars or words, and is no friend of yours.
            val others = cards - people.mapTo(HashSet(setOf(me))) { it.id }
            val rows = people.map { of(it, cards[it.id]) } + others.values.filter { it.saysSomething }.map(::of)
            val featured = rows.firstOrNull { it.card?.words != null } ?: rows.singleOrNull()
            val on = readers.clubs.filter { yours == null || it.read.clubId in yours }
            val first = on.mapNotNull { it.meeting }.minByOrNull { MeetingTimes.moment(it.at) ?: Instant.MAX }
            fun meets(meeting: BookMeeting): Meets? {
                val day = MeetingTimes.day(meeting.at, zone) ?: return null
                val pace = if (meeting != first || mine?.status != "reading" || estimate == null) null else Estimates.byThen(estimate, mine.percent, today, Days.dayKey(meeting.at, zone))
                return Meets(meeting.id, listOfNotNull("Meets $day", pace).joinToString(" · "))
            }
            return PeopleRows(cards[me]?.takeIf { it.cheers.isNotEmpty() || it.replies > 0 }, listOfNotNull(featured), rows.filter { it !== featured }, FinishTimes.shown(readers.times.filter { it.id !in blocked }, me), on.map { on ->
                val places = on.places.filter { it.userId !in blocked }.withYours(me, mine)
                val race = places.map { Race.Row(it.userId, if (it.finished) 100.0 else it.percent, it.weekAgo, it.finished) }.sortedByDescending { it.percent }.takeIf { it.size > 1 }.orEmpty()
                Club(on.read.clubId, on.read.clubBookId, on.read.clubName, BookPeople.clubLine(on.read.status), race, clubs[on.read.clubId]?.takeIf { it.clubBookId == on.read.clubBookId }?.newComments ?: 0, people.associate { it.id to it.person }, on.meeting?.let(::meets))
            })
        }

        private fun of(person: BookPerson, card: ReviewCard?): Row {
            val stopped = person.status == "did_not_finish"
            // They may have given up on one edition and be reading another.
            return Row(person.person, person.status, BookPeople.line(person.status, person.percent), BookPeople.note(person.status, person.format), !stopped && card?.status == "did_not_finish", person.rating ?: card?.rating, card)
        }

        private fun of(card: ReviewCard) = Row(card.user, card.status, Reviews.line(card.status, card.words != null), rating = card.rating, card = card)

        /** Somebody who only finished it says nothing about it. */
        private val ReviewCard.saysSomething get() = waits || rating != null || words != null || moods.isNotEmpty() || pace != null
    }
}
