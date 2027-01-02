package live.bookworms.app.clubs

import androidx.compose.runtime.Composable
import java.time.ZoneId
import live.bookworms.app.R
import live.bookworms.app.data.Club
import live.bookworms.app.data.ClubBook
import live.bookworms.app.data.Meeting
import live.bookworms.app.push.PushAskCard
import live.bookworms.rules.ClubTabs
import live.bookworms.rules.ClubWords
import live.bookworms.rules.Coming
import live.bookworms.rules.MeetingTimes
import live.bookworms.rules.PushAsk
import live.bookworms.rules.Words

/** What the club is on: its book with when it meets and what won its vote, and the pages where something waits. [said] is what was said last in its chat, as far as that's known. Who runs the club starts that one ([start]) and picks the day to finish by ([date]) here. */
@Composable
internal fun ReadingTab(
    at: AtClub, club: Club, me: String, coming: List<Meeting>?, today: String, zone: ZoneId, said: String?, moves: BookMoves, starting: Boolean, doors: ClubDoors,
    answer: (Meeting, Coming?) -> Unit, start: (ClubBook, day: String?) -> Unit, date: (ClubBook) -> Unit,
) = Halves({
    ClubBookCard(club, at.places, me, at.mine, at.books != null, at.known.fresh, today, moves, doors, {
        coming?.firstOrNull()?.let { next -> NextMeeting(next, me, { answer(next, it) }) { doors.meeting(club.id, next.id) } }
        at.known.pick?.let { pick -> club.upNext.find { it.book.id == pick.bookId }?.let { book -> WaitingWinner(club, book, pick, today, starting, doors) { start(book, it) } } }
    }, date)
    // Where joining a club leads.
    PushAskCard(PushAsk.Place.Club)
}) { ClubRows(rows(at, club, coming, zone, said, doors)) }

private fun rows(at: AtClub, club: Club, coming: List<Meeting>?, zone: ZoneId, said: String?, doors: ClubDoors): List<ClubRow> {
    val known = at.known
    val vote = known.numbers.vote
    val chat = known.numbers.chat?.chat
    val (books, where) = ClubTabs.booksRow(club.upNext.firstOrNull()?.book?.title, club.finished.size)
    // The line in the book's card says what's new about those it finished. Without anybody's place there's no line.
    val fresh = if (club.current != null && at.places == null) club.newOnFinished(known.fresh) else 0
    return listOfNotNull(
        // They wait for who runs the club. Those that were looked at are in its settings.
        if (known.reports > 0) ClubRow("Reports", R.drawable.flag, ClubWords.reports(known.reports), RowBadge(Words.upTo99(known.reports), spoken = false)) { doors.reports(club.id) } else null,
        // Nobody could say yet, or it's on.
        if (known.numbers.chat == null || chat != null) ClubRow("Chat", R.drawable.comment, said, chat?.waits?.takeIf { it > 0 }?.let { RowBadge(Words.fresh(it)) }) { doors.chat(club.id, chat?.id) } else null,
        ClubRow("Vote", R.drawable.vote, vote?.let { ClubWords.vote(it.open) }, if (vote?.open?.yours == true) RowBadge("Your turn") else null) { doors.vote(club.id) },
        ClubRow(books, R.drawable.book, where, if (fresh > 0) RowBadge(Words.fresh(fresh)) else null) { doors.books(club.id) },
        ClubRow("Meetings", R.drawable.calendar, coming?.let { all -> all.firstOrNull()?.let { MeetingTimes.short(it.at, zone.id) } ?: "None yet" }) { doors.meetings(club.id) },
        ClubRow("Polls", R.drawable.chart, known.numbers.openPolls?.let(ClubWords::polls)) { doors.polls(club.id) },
    )
}

/** How much is new about the books it finished. */
internal fun Club.newOnFinished(fresh: Map<String, Int>): Int = finished.sumOf { fresh[it.id] ?: 0 }
