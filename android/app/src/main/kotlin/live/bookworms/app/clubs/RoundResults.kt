package live.bookworms.app.clubs

import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.FlowRow
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.layout.widthIn
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.key
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.semantics.clearAndSetSemantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import kotlin.math.round
import live.bookworms.app.data.Club
import live.bookworms.app.data.Nomination
import live.bookworms.app.data.RoundDetail
import live.bookworms.app.data.RoundResult
import live.bookworms.app.design.BookCover
import live.bookworms.app.design.Hint
import live.bookworms.app.design.OpenRow
import live.bookworms.app.design.ProgressLine
import live.bookworms.app.design.Theme
import live.bookworms.app.design.TouchRow
import live.bookworms.app.discover.SmallPrint
import live.bookworms.app.library.Held
import live.bookworms.app.library.upNext
import live.bookworms.app.search.authors
import live.bookworms.rules.BookVote
import live.bookworms.rules.SpaceBook
import live.bookworms.rules.TiedBook
import live.bookworms.rules.Words

/** How the count went (RoundResults on the iPhone), in the database's order, which settles a tie as well. [named] when what won stands over it already. */
@Composable
internal fun RoundResults(detail: RoundDetail, doors: ClubDoors, named: Boolean = false) = Column(Modifier.fillMaxWidth(), verticalArrangement = Arrangement.spacedBy(10.dp)) {
    val books = detail.nominations.associate { it.id to it.book }
    val top = detail.results.maxOfOrNull { it.points }?.coerceAtLeast(1) ?: return@Column
    detail.results.forEachIndexed { at, its -> books[its.nominationId]?.let { book -> key(its.nominationId) { Counted(at, book, its, its.points * 100.0 / top, at == 0 && !named, doors) } } }
    // The database doesn't show everybody every book.
    if (detail.results.take(2).all { it.nominationId in books }) BookVote.tieLine(detail.results.map { TiedBook(books[it.nominationId]?.title.orEmpty(), it.points, it.lowest, it.firsts) })?.let { Hint(it) }
    SmallPrint("${Words.counted(detail.results.first().ballots, "ballot")}. Ranked choice: with N books, a 1st place is worth N points, 2nd N−1, and so on.")
}

@Composable
private fun Counted(at: Int, book: SpaceBook, its: RoundResult, share: Double, won: Boolean, doors: ClubDoors) = Held(book.id) { hold ->
    TouchRow({ doors.book(book.id) }, hold = hold, gap = 10.dp, inset = 2.dp) {
        Text("${at + 1}", Modifier.widthIn(min = with(LocalDensity.current) { 16.sp.toDp() }), color = Theme.colors.inkMuted, style = Theme.footnote.copy(fontFeatureSettings = "tnum"))
        Box(Modifier.clearAndSetSemantics {}) { BookCover(book.title, book.authors.firstOrNull(), book.coverUrl, Modifier.width(30.dp), small = true) }
        Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(4.dp)) {
            Text(book.title, maxLines = 2, overflow = TextOverflow.Ellipsis, style = Theme.callout.copy(fontWeight = FontWeight.SemiBold))
            ProgressLine(share, height = 5.dp)
            FlowRow(horizontalArrangement = Arrangement.spacedBy(6.dp), verticalArrangement = Arrangement.spacedBy(4.dp), itemVerticalAlignment = Alignment.CenterVertically) {
                if (won) ClubTag("Winner", strong = true)
                Text(BookVote.pointsLine(its.points, its.firsts), color = Theme.colors.inkMuted, style = Theme.footnote.copy(fontFeatureSettings = "tnum"))
            }
        }
    }
}

/** The round that ended last, once it isn't news anymore or the next one is open: what won, how, and where it went (LastRound on the iPhone). */
@Composable
internal fun LastRound(detail: RoundDetail, club: Club, doors: ClubDoors) {
    val won = detail.round.winner
    val chosen = detail.chosen
    val title = "Last round: ${detail.round.title}"
    if (won == null) return VoteCard(title, "No votes were cast.") {}
    VoteCard(title, BookVote.winnerLine(detail.results.firstOrNull()?.ballots ?: 0, detail.nominations.size, club.placeOf(won))) {
        if (detail.results.isNotEmpty()) RoundResults(detail, doors)
        else if (chosen != null) NominatedBook(chosen.book, doors)
    }
}

@Composable
private fun NominatedBook(book: SpaceBook, doors: ClubDoors) = Held(book.id) { hold ->
    OpenRow(book.title, listOf(book.authors.joinToString()), { doors.book(book.id) }, chevron = false, hold = hold) { BookCover(book.title, book.authors.firstOrNull(), book.coverUrl, Modifier.width(40.dp), small = true) }
}

/** How you ranked the books of a round that's over, as its second step shows it (VotedBefore on the iPhone). */
@Composable
internal fun VotedBefore(detail: RoundDetail, doors: ClubDoors, steps: @Composable () -> Unit) {
    val books = detail.nominations.associate { it.id to it.book }
    val order = BookVote.ballotOrder(null, detail.ballot, books.keys.toList()).mapNotNull { books[it] }
    VoteCard(detail.round.title, BookVote.howYouVoted(order.firstOrNull()?.title), steps) { if (order.isNotEmpty()) VotePodium(order, doors.book) }
}

/** What won it, unless its nomination was taken away since. */
internal val RoundDetail.chosen: Nomination? get() = nominations.find { it.book.id == round.winner }

/** Where a book is among those it reads or will: "current", "upcoming", or nowhere. */
internal fun Club.placeOf(bookId: String): String? = when {
    current?.book?.id == bookId -> "current"
    upNext.any { it.book.id == bookId } -> "upcoming"
    else -> null
}
