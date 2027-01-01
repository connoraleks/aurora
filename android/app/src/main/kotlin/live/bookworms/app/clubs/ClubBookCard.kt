package live.bookworms.app.clubs

import androidx.compose.foundation.clickable
import androidx.compose.foundation.combinedClickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.BoxWithConstraints
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.width
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.semantics.clearAndSetSemantics
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import live.bookworms.app.data.Club
import live.bookworms.app.data.ShelfRow
import live.bookworms.app.design.Beside
import live.bookworms.app.design.BookCover
import live.bookworms.app.design.Chevron
import live.bookworms.app.design.GlassPanel
import live.bookworms.app.design.Hint
import live.bookworms.app.design.SmallPill
import live.bookworms.app.design.Theme
import live.bookworms.app.design.reaching
import live.bookworms.app.design.seen
import live.bookworms.app.library.Held
import live.bookworms.rules.ClubPlace
import live.bookworms.rules.ClubWords
import live.bookworms.rules.Race
import live.bookworms.rules.SpaceBook

/** What you can do about a club's book: log how far you are, or start it. [starting] while that's on its way. */
internal class BookMoves(val open: (bookId: String) -> Unit, val log: ((ShelfRow) -> Unit)?, val start: (SpaceBook) -> Unit, val starting: Boolean)

/**
 * The book the club reads, everyone's place in it, and what to do about it (ClubBookCard on the
 * iPhone). [places] are null when nobody could be asked. [mine] is your copy, once your library is [in][known].
 */
@Composable
internal fun ClubBookCard(club: Club, places: List<ClubPlace>?, me: String, mine: ShelfRow?, known: Boolean, moves: BookMoves) = GlassPanel(Modifier.fillMaxWidth(), corner = 28.dp, padding = 18.dp, edge = Theme.colors.accent.copy(alpha = 0.45f)) {
    val book = club.current?.book ?: return@GlassPanel NoBookPicked(club)
    BoxWithConstraints {
        val wide = maxWidth >= 484.dp
        val under = @Composable {
            val who = club.members.associateBy { it.userId }
            val name = { id: String -> who[id]?.name ?: "Former member" }
            val rows = places.orEmpty().map { Race.Row(it.userId, it.percent, finished = it.finished) }
            Column(verticalArrangement = Arrangement.spacedBy(6.dp)) {
                if (rows.isNotEmpty()) RaceLine(rows, me, Race.spoken(rows, me) { if (it == me) "You" else name(it) }, { RacingFace(who[it], yours = it == me) })
                Beside(Modifier.fillMaxWidth()) {
                    if (places != null) Text(ClubWords.standing(places, me, name), color = Theme.colors.inkMuted, style = Theme.footnote)
                    NextMove(book, mine, known, moves)
                }
            }
        }
        when {
            Theme.largeText -> Column(verticalArrangement = Arrangement.spacedBy(12.dp)) {
                ClubCover(book, mine, 84.dp, moves.open)
                ClubTitle(book, moves.open)
                under()
            }
            // With room to spare everything stands beside the cover. On a phone everyone's place gets the card's whole width.
            wide -> Row(horizontalArrangement = Arrangement.spacedBy(20.dp)) {
                ClubCover(book, mine, 112.dp, moves.open)
                Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(10.dp)) {
                    ClubTitle(book, moves.open)
                    under()
                }
            }
            else -> Column(verticalArrangement = Arrangement.spacedBy(12.dp)) {
                Row(horizontalArrangement = Arrangement.spacedBy(14.dp)) {
                    ClubCover(book, mine, 84.dp, moves.open)
                    ClubTitle(book, moves.open, Modifier.weight(1f))
                }
                under()
            }
        }
    }
}

/** The name beside it leads to the same page, and is where TalkBack stops. */
@Composable
internal fun ClubCover(book: SpaceBook, mine: ShelfRow?, width: Dp, open: (String) -> Unit) = Held(mine, Modifier.clearAndSetSemantics {}) { hold ->
    Box(Modifier.combinedClickable(onLongClick = hold?.act) { open(book.id) }) { BookCover(book.title, book.authors.firstOrNull(), book.coverUrl, Modifier.width(width), lit = true) }
}

@Composable
internal fun ClubTitle(book: SpaceBook, open: (String) -> Unit, modifier: Modifier = Modifier, size: Int = 24) = Column(modifier, verticalArrangement = Arrangement.spacedBy(4.dp)) {
    Box(Modifier.reaching().clickable(onClickLabel = "Open the book") { open(book.id) }.heightIn(min = 48.dp).semantics { heading() }, contentAlignment = Alignment.CenterStart) {
        Row(Modifier.seen(), horizontalArrangement = Arrangement.spacedBy(4.dp), verticalAlignment = Alignment.CenterVertically) {
            Text(book.title, Modifier.weight(1f, fill = false), style = Theme.display(size))
            Chevron()
        }
    }
    if (book.authors.isNotEmpty()) Hint(book.authors.joinToString())
}

/** Nothing while your library isn't in, as nobody knows which it would be, nor for a book you finished. */
@Composable
internal fun NextMove(book: SpaceBook, mine: ShelfRow?, known: Boolean, moves: BookMoves) {
    if (!known || mine?.status == "finished") return
    if (mine == null) SmallPill("Start reading", { moves.start(book) }, enabled = !moves.starting)
    else if (moves.log != null) SmallPill("Log progress", { moves.log(mine) })
}

@Composable
internal fun NoBookPicked(club: Club) = Column(verticalArrangement = Arrangement.spacedBy(6.dp)) {
    Text("No book picked yet", Modifier.semantics { heading() }, style = Theme.display(20))
    Hint(if (club.role.isAdmin) "Choose the club's next read, or put a few up next." else "An admin will pick the next read.")
}
