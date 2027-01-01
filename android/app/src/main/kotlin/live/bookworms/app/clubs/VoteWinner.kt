package live.bookworms.app.clubs

import androidx.compose.foundation.combinedClickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.width
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.clearAndSetSemantics
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.semantics.role
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.dp
import java.time.ZoneId
import kotlin.math.round
import live.bookworms.app.data.Club
import live.bookworms.app.data.ClubBook
import live.bookworms.app.data.Nomination
import live.bookworms.app.data.RoundDetail
import live.bookworms.app.design.Beside
import live.bookworms.app.design.BookCover
import live.bookworms.app.design.GlassPanel
import live.bookworms.app.design.OpenRow
import live.bookworms.app.design.PillButton
import live.bookworms.app.design.PillKind
import live.bookworms.app.design.RowDivider
import live.bookworms.app.design.SmallPill
import live.bookworms.app.design.Theme
import live.bookworms.app.library.Held
import live.bookworms.app.library.label
import live.bookworms.app.library.says
import live.bookworms.rules.BookVote
import live.bookworms.rules.ClubBooks
import live.bookworms.rules.VoteStatus

/** What the last round [chosen] is to the club now: its [book] waits or is being read, or neither once it's off its books. */
internal class WonBook(val detail: RoundDetail, val chosen: Nomination, val club: Club, val at: AtClub, val today: String, val zone: ZoneId) {
    val book: ClubBook? = club.books.find { it.book.id == chosen.book.id }
    val ballots = detail.results.firstOrNull()?.ballots ?: 0

    /** How many are through with what the club reads, unless nobody could say. */
    val done: Int? = at.places?.count { it.finished }
    val count: String? = done?.let { ClubBooks.finishedCount(it, club.members.size) }
}

/**
 * The last of the three steps, while what won is news (VoteWinner on the iPhone): the book and the way
 * on to it, and under that how the vote went. Who runs the club [starts][start] it from here. The two steps before it are there to look back at.
 */
@Composable
internal fun NewWinner(won: WonBook, doors: ClubDoors, moves: BookMoves, starting: Boolean, start: (ClubBook, day: String?) -> Unit) {
    var looking by rememberSaveable { mutableStateOf<Int?>(null) }
    val steps = @Composable { VoteSteps(VoteStatus.Closed, looking) { looking = it } }
    when (looking) {
        0 -> NominatedBefore(won.detail, doors, steps)
        1 -> VotedBefore(won.detail, doors, steps)
        else -> GlassPanel(Modifier.fillMaxWidth()) {
            Column(verticalArrangement = Arrangement.spacedBy(20.dp)) {
                steps()
                Won(won, doors)
                won.book?.let { book ->
                    if (book.current) Read(won, book, doors, moves)
                    else if (won.club.role.isAdmin) StartWinner(won, book, doors, starting) { start(book, it) }
                    else WaitsFor(won, doors)
                }
                if (won.ballots > 0) {
                    RowDivider()
                    Column(verticalArrangement = Arrangement.spacedBy(12.dp)) {
                        Text("How the vote went", Modifier.semantics { heading() }, color = Theme.colors.inkMuted, style = Theme.footnote.copy(fontWeight = FontWeight.SemiBold))
                        RoundResults(won.detail, doors, named = true)
                    }
                }
            }
        }
    }
}

@Composable
private fun Won(won: WonBook, doors: ClubDoors) = Column(Modifier.fillMaxWidth(), verticalArrangement = Arrangement.spacedBy(20.dp), horizontalAlignment = Alignment.CenterHorizontally) {
    val book = won.chosen.book
    val started = won.book?.takeIf { it.current }?.let { ClubBooks.startedLine(it.startedAt, it.finishBy, won.today, won.zone) }.orEmpty()
    Column(verticalArrangement = Arrangement.spacedBy(4.dp), horizontalAlignment = Alignment.CenterHorizontally) {
        Text(BookVote.winnerTitle(book.title, won.ballots, won.club.placeOf(book.id)), Modifier.semantics { heading() }, textAlign = TextAlign.Center, style = Theme.display(26))
        // Where it is has a place of its own under this.
        Text(
            started.ifEmpty { "${won.detail.round.title}. ${BookVote.winnerLine(won.ballots, won.detail.nominations.size, null)}" },
            color = Theme.colors.inkMuted, textAlign = TextAlign.Center, style = Theme.footnote,
        )
    }
    Held(book.id) { hold ->
        Box(Modifier.combinedClickable(role = Role.Button, onLongClickLabel = hold?.says, onLongClick = hold?.act) { doors.book(book.id) }.semantics { contentDescription = book.title }) {
            Box(Modifier.clearAndSetSemantics {}) { BookCover(book.title, book.authors.firstOrNull(), book.coverUrl, Modifier.width(140.dp), lit = true) }
        }
    }
}

@Composable
private fun Read(won: WonBook, book: ClubBook, doors: ClubDoors, moves: BookMoves) = Beside(Modifier.fillMaxWidth(), equal = true) {
    moves.next(book.book, won.at.mine, won.at.books != null)?.let { PillButton(it.label, it.run, enabled = it.enabled) }
    PillButton("Discussion", { doors.talk(won.club.id, book.id) }, kind = PillKind.Secondary)
}

/** What the club still reads over the way to start it, and then the question in its place. */
@Composable
private fun StartWinner(won: WonBook, book: ClubBook, doors: ClubDoors, starting: Boolean, start: (String?) -> Unit) {
    var asking by rememberSaveable(book.id) { mutableStateOf(false) }
    if (asking) return StartQuestion(book, won.club.current, won.today, starting, start) { asking = false }
    SunkenPanel {
        won.club.current?.let { StillReading(won, it, doors) }
        PillButton("Start ${book.book.title}", { asking = true }, Modifier.fillMaxWidth(), enabled = !starting)
        Text(ClubBooks.waitsUntilStarted(book.book.title), Modifier.fillMaxWidth(), color = Theme.colors.inkMuted, textAlign = TextAlign.Center, style = Theme.footnote)
    }
}

@Composable
private fun StillReading(won: WonBook, current: ClubBook, doors: ClubDoors) = Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
    val book = current.book
    OpenRow("You're still reading ${book.title}", listOfNotNull(won.count), { doors.books(won.club.id) }, chevron = false) { BookCover(book.title, book.authors.firstOrNull(), book.coverUrl, Modifier.width(38.dp), small = true) }
    FinishedPieces(won)
}

@Composable
private fun WaitsFor(won: WonBook, doors: ClubDoors) = SunkenPanel {
    Column(Modifier.semantics(mergeDescendants = true) {}, verticalArrangement = Arrangement.spacedBy(4.dp)) {
        Text("It's up next", style = Theme.callout.copy(fontWeight = FontWeight.SemiBold))
        Text(ClubBooks.startsWhen(won.club.current?.book?.title, won.count), color = Theme.colors.inkMuted, style = Theme.footnote)
    }
    if (won.club.current != null) FinishedPieces(won)
    SmallPill("Get a copy", { doors.book(won.chosen.book.id) })
}

/** One for each member, lit for who has finished. */
@Composable
private fun FinishedPieces(won: WonBook) {
    won.done?.let { Pieces(it, won.club.members.size, most = 24, height = 6.dp, off = Theme.colors.ink.copy(alpha = 0.1f)) }
}
