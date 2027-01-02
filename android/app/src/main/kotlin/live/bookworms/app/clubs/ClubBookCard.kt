package live.bookworms.app.clubs

import androidx.compose.foundation.clickable
import androidx.compose.foundation.combinedClickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.BoxWithConstraints
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.FlowRow
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.width
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.clearAndSetSemantics
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.style.TextDecoration
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import live.bookworms.app.data.Club
import live.bookworms.app.data.ClubBook
import live.bookworms.app.data.ShelfRow
import live.bookworms.app.design.Beside
import live.bookworms.app.design.BookCover
import live.bookworms.app.design.Chevron
import live.bookworms.app.design.Fresh
import live.bookworms.app.design.GlassPanel
import live.bookworms.app.design.Hint
import live.bookworms.app.design.Saving
import live.bookworms.app.design.SheetAction
import live.bookworms.app.design.SmallPill
import live.bookworms.app.design.Theme
import live.bookworms.app.design.reaching
import live.bookworms.app.design.seen
import live.bookworms.app.library.Held
import live.bookworms.app.library.LocalBookMenu
import live.bookworms.app.library.label
import live.bookworms.rules.ClubBooks
import live.bookworms.rules.ClubPlace
import live.bookworms.rules.ClubWords
import live.bookworms.rules.Race
import live.bookworms.rules.SpaceBook

/** What you can do about a club's book: log how far you are, or start it. [starting] while that's on its way. */
internal class BookMoves(val open: (bookId: String) -> Unit, val log: ((ShelfRow) -> Unit)?, val start: (SpaceBook) -> Unit, val starting: Boolean) {
    /** What's yours to do next. Nothing while your library isn't in ([known]), as nobody knows which it would be, nor for a book you finished. */
    fun next(book: SpaceBook, mine: ShelfRow?, known: Boolean): SheetAction? = when {
        !known || mine?.status == "finished" -> null
        mine == null -> SheetAction("Start reading", enabled = !starting) { start(book) }
        else -> log?.let { SheetAction("Log progress") { it(mine) } }
    }
}

/** [adding] is what puts a book in your library. */
@Composable
internal fun bookMoves(doors: ClubDoors, adding: Saving): BookMoves {
    val menu = LocalBookMenu.current
    return BookMoves(doors.book, menu?.let { { row -> it.logging(row).pick() } }, { adding.run { doors.read(it) } }, adding.busy)
}

/**
 * The book the club reads, everyone's place in it, and what to do about it (ClubBookCard on the
 * iPhone). [places] are null when nobody could be asked, and [fresh] is how much is new about each of its books. [mine] is your copy, once your library is [in][known].
 * Who runs the club picks the [day][date] to finish it by here. When the club meets and what won its vote is [under] it.
 */
@Composable
internal fun ClubBookCard(club: Club, places: List<ClubPlace>?, me: String, mine: ShelfRow?, known: Boolean, fresh: Map<String, Int>, today: String, moves: BookMoves, doors: ClubDoors, under: @Composable () -> Unit = {}, date: (ClubBook) -> Unit) = GlassPanel(Modifier.fillMaxWidth(), corner = 28.dp, padding = 18.dp, edge = Theme.colors.accent.copy(alpha = 0.45f)) {
    Column(verticalArrangement = Arrangement.spacedBy(16.dp)) {
        Reads(club, places, me, mine, known, fresh, today, moves, doors, date)
        under()
    }
}

@Composable
private fun Reads(club: Club, places: List<ClubPlace>?, me: String, mine: ShelfRow?, known: Boolean, fresh: Map<String, Int>, today: String, moves: BookMoves, doors: ClubDoors, date: (ClubBook) -> Unit) {
    val finished = club.newOnFinished(fresh)
    val current = club.current ?: return Column(verticalArrangement = Arrangement.spacedBy(14.dp)) {
        NoBookPicked(club)
        Beside(Modifier.fillMaxWidth()) {
            WayTo(ClubBooks.status(club.upNext.firstOrNull()?.book?.title, club.finished.size), "Show its books", finished) { doors.books(club.id) }
            if (club.role.isAdmin) SmallPill("Choose a book", { doors.choose(club.id, true) }, strong = true)
        }
    }
    val book = current.book
    val title = @Composable { room: Modifier -> ClubTitle(book, moves.open, room) { FinishByLine(current, today, if (club.role.isAdmin) ({ date(current) }) else null) } }
    BoxWithConstraints {
        val wide = maxWidth >= 484.dp
        val under = @Composable {
            val who = club.members.associateBy { it.userId }
            val name = { id: String -> who[id]?.name ?: "Former member" }
            val rows = places.orEmpty().map { Race.Row(it.userId, it.percent, finished = it.finished) }
            Column(verticalArrangement = Arrangement.spacedBy(6.dp)) {
                if (rows.isNotEmpty()) RaceLine(rows, me, Race.spoken(rows, me) { if (it == me) "You" else name(it) }, { RacingFace(who[it], yours = it == me) })
                Beside(Modifier.fillMaxWidth()) {
                    if (places != null) WayTo(ClubWords.standing(places, me, name), "Show where everyone is", finished) { doors.books(club.id) }
                    FlowRow(horizontalArrangement = Arrangement.spacedBy(8.dp), verticalArrangement = Arrangement.spacedBy(16.dp)) {
                        SmallPill("Discussion", { doors.talk(club.id, current.id) }, fresh = fresh[current.id] ?: 0, strong = true)
                        NextMove(book, mine, known, moves)
                    }
                }
            }
        }
        when {
            Theme.largeText -> Column(verticalArrangement = Arrangement.spacedBy(12.dp)) {
                ClubCover(book, mine, 84.dp, moves.open)
                title(Modifier)
                under()
            }
            // With room to spare everything stands beside the cover. On a phone everyone's place gets the card's whole width.
            wide -> Row(horizontalArrangement = Arrangement.spacedBy(20.dp)) {
                ClubCover(book, mine, 112.dp, moves.open)
                Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(10.dp)) {
                    title(Modifier)
                    under()
                }
            }
            else -> Column(verticalArrangement = Arrangement.spacedBy(12.dp)) {
                Row(horizontalArrangement = Arrangement.spacedBy(14.dp)) {
                    ClubCover(book, mine, 84.dp, moves.open)
                    title(Modifier.weight(1f))
                }
                under()
            }
        }
    }
}

/** The name beside it leads to the same page, and is where TalkBack stops. */
@Composable
internal fun ClubCover(book: SpaceBook, mine: ShelfRow?, width: Dp, open: (String) -> Unit) = Held(book, Modifier.clearAndSetSemantics {}, mine) { hold ->
    Box(Modifier.combinedClickable(onLongClick = hold?.act) { open(book.id) }) { BookCover(book.title, book.authors.firstOrNull(), book.coverUrl, Modifier.width(width), lit = true) }
}

@Composable
internal fun ClubTitle(book: SpaceBook, open: (String) -> Unit, modifier: Modifier = Modifier, size: Int = 24, authors: @Composable () -> Unit = { if (book.authors.isNotEmpty()) Hint(book.authors.joinToString()) }, under: @Composable () -> Unit = {}) = Column(modifier, verticalArrangement = Arrangement.spacedBy(4.dp)) {
    Box(Modifier.reaching().clickable(onClickLabel = "Open the book") { open(book.id) }.heightIn(min = 48.dp).semantics { heading() }, contentAlignment = Alignment.CenterStart) {
        Row(Modifier.seen(), horizontalArrangement = Arrangement.spacedBy(4.dp), verticalAlignment = Alignment.CenterVertically) {
            Text(book.title, Modifier.weight(1f, fill = false), style = Theme.display(size))
            Chevron()
        }
    }
    authors()
    under()
}

/** "by Jan 8 · 12 days left". For who can [change] it that's the way to do so. */
@Composable
private fun FinishByLine(book: ClubBook, today: String, change: (() -> Unit)?) {
    val line = ClubBooks.finishByShort(book.finishBy, today)
    val title = book.book.title
    if (change == null) line?.let { Hint(it) }
    else Box(
        Modifier.reaching().clickable(role = Role.Button, onClick = change).heightIn(min = 48.dp).semantics { contentDescription = if (line == null) "Set a date to finish $title by" else "Finish $title $line. Change the date" },
        contentAlignment = Alignment.CenterStart,
    ) { Text(line ?: "Set a date", Modifier.seen(), color = Theme.colors.inkMuted, style = Theme.footnote.copy(textDecoration = TextDecoration.Underline)) }
}

/** A quiet [line] that leads to a page which has all of it. [fresh] is how much is new there. */
@Composable
internal fun WayTo(line: String, does: String, fresh: Int = 0, open: () -> Unit) = Box(Modifier.reaching().clickable(onClickLabel = does, role = Role.Button, onClick = open).heightIn(min = 48.dp), contentAlignment = Alignment.CenterStart) {
    Row(Modifier.seen(), horizontalArrangement = Arrangement.spacedBy(4.dp), verticalAlignment = Alignment.CenterVertically) {
        Text(line, Modifier.weight(1f, fill = false), color = Theme.colors.inkMuted, style = Theme.footnote)
        if (fresh > 0) Fresh(fresh)
        Chevron()
    }
}

@Composable
internal fun NextMove(book: SpaceBook, mine: ShelfRow?, known: Boolean, moves: BookMoves) {
    moves.next(book, mine, known)?.let { SmallPill(it.label, it.run, enabled = it.enabled) }
}

@Composable
internal fun NoBookPicked(club: Club) = Column(verticalArrangement = Arrangement.spacedBy(6.dp)) {
    Text("No book picked yet", Modifier.semantics { heading() }, style = Theme.display(20))
    Hint(if (club.role.isAdmin) "Choose the club's next read, or put a few up next." else "An admin will pick the next read.")
}
