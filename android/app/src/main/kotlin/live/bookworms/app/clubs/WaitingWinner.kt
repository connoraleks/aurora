package live.bookworms.app.clubs

import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.width
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Modifier
import androidx.compose.ui.semantics.role
import androidx.compose.ui.unit.dp
import live.bookworms.app.data.Club
import live.bookworms.app.data.ClubBook
import live.bookworms.app.data.LastPick
import live.bookworms.app.design.BookCover
import live.bookworms.app.design.OpenRow
import live.bookworms.app.design.RowDivider
import live.bookworms.app.design.SmallPill
import live.bookworms.rules.ClubBooks

/** What won the club's last vote, under the book it reads, as long as it waits (WaitingWinnerRow on the iPhone). It leads to how the vote went, and who runs the club [starts][start] it here. */
@Composable
internal fun WaitingWinner(club: Club, book: ClubBook, pick: LastPick, today: String, starting: Boolean, doors: ClubDoors, start: (day: String?) -> Unit) = Column(Modifier.fillMaxWidth(), verticalArrangement = Arrangement.spacedBy(12.dp)) {
    var asking by rememberSaveable(book.id) { mutableStateOf(false) }
    val its = book.book
    val (title, when_) = ClubBooks.winnerRow(its.title, pick.nominations, club.role.isAdmin, club.current?.book?.title)
    RowDivider()
    Ending(if (club.role.isAdmin && !asking) ({ SmallPill("Start", { asking = true }, says = "Start ${its.title}", strong = true, enabled = !starting) }) else null) { modifier ->
        OpenRow(title, listOf(when_), { doors.vote(club.id) }, modifier, chevron = false) { BookCover(its.title, its.authors.firstOrNull(), its.coverUrl, Modifier.width(40.dp), small = true) }
    }
    if (asking && club.role.isAdmin) StartQuestion(book, club.current, today, starting, start) { asking = false }
}
