package live.bookworms.app.clubs

import androidx.annotation.DrawableRes
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.BoxWithConstraints
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.FlowRow
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.Icon
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.res.painterResource
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import java.time.Instant
import java.time.ZoneId
import kotlinx.coroutines.coroutineScope
import kotlinx.coroutines.launch
import live.bookworms.app.R
import live.bookworms.app.data.Club
import live.bookworms.app.data.ClubBook
import live.bookworms.app.design.Beside
import live.bookworms.app.design.BookCover
import live.bookworms.app.design.CardAction
import live.bookworms.app.design.Choice
import live.bookworms.app.design.ChoiceMenu
import live.bookworms.app.design.Hint
import live.bookworms.app.design.Lines
import live.bookworms.app.design.OpenRow
import live.bookworms.app.design.Problem
import live.bookworms.app.design.ProgressLine
import live.bookworms.app.design.Question
import live.bookworms.app.design.SmallPill
import live.bookworms.app.design.Theme
import live.bookworms.app.design.TitledCard
import live.bookworms.app.design.keptAsText
import live.bookworms.app.design.reaching
import live.bookworms.app.design.rememberSaving
import live.bookworms.app.library.Held
import live.bookworms.app.library.MoreButton
import live.bookworms.app.library.OutOfDate
import live.bookworms.app.library.Outcome
import live.bookworms.app.library.ShelfModel
import live.bookworms.app.share.PictureStudio
import live.bookworms.app.share.SharePictureSheet
import live.bookworms.app.shell.SubPage
import live.bookworms.rules.ClubBooks
import live.bookworms.rules.ClubPlace
import live.bookworms.rules.Moment
import live.bookworms.rules.Percent
import live.bookworms.rules.Race
import live.bookworms.rules.Words

/** What's open over the page, about one of the club's books by its [id] there, or none of them. */
private enum class Over { Replace, Finish, Remove, Day }

/** What you can do about the club's books. Those of who runs it do nothing for anybody else. */
private class ClubBookMoves(val doors: ClubDoors, val own: BookMoves, val busy: Boolean, val share: (Moment) -> Unit, val ask: (Over, ClubBook) -> Unit, val start: (ClubBook) -> Unit, val change: (ClubBook) -> Unit)

/**
 * A club's books (ClubBooksView on the iPhone): the one it reads, with where everyone is, what's
 * next, and all it has read. Who runs it chooses, starts, finishes and removes them here. With the
 * room for it what's next stands beside what's now.
 */
@Composable
fun ClubBooksPage(model: ClubModel, showing: ShowingModel, reads: ClubReads, shelf: ShelfModel, studio: PictureStudio, me: String, doors: ClubDoors, now: () -> Instant = Instant::now, back: () -> Unit) {
    val zone = ZoneId.systemDefault()
    val today = now().atZone(zone).toLocalDate().toString()
    val busy by reads.busy.collectAsStateWithLifecycle()
    val adding = rememberSaving("start the club's book")
    val own = bookMoves(doors, adding)
    val changing = rememberSaving("change the club's books")
    var picture by rememberSaveable(stateSaver = keptAsText<Moment?>()) { mutableStateOf(null) }
    var over by rememberSaveable { mutableStateOf<Over?>(null) }
    var about by rememberSaveable { mutableStateOf<String?>(null) }
    /** One it has read, which who runs it says more about. As it was then, so the sheet stays when it goes meanwhile. */
    var shelved by rememberSaveable(stateSaver = keptAsText<ClubBook?>()) { mutableStateOf(null) }
    /** The one that's asked about in its place. */
    var starting by rememberSaveable { mutableStateOf<String?>(null) }
    InTheClub(model, shelf, me, {
        coroutineScope {
            launch { showing.load() }
            model.load()
        }
    }) { at ->
        val club = at.known.club
        val share = sharing(showing, club?.name, onVote = false, club?.upNext?.isNotEmpty(), studio)
        SubPage(back, "Books", width = 1080.dp, glow = at.light, again = {
            coroutineScope {
                launch { showing.load() }
                shelf.load(force = true)
                model.load()
            }
        }) {
            if (club == null) return@SubPage NoClub(at.known, model::again)
            // Started, by you or another admin, or gone. Should it wait again, that's nobody's question anymore.
            LaunchedEffect(club.upNext) { if (club.upNext.none { it.id == starting }) starting = null }
            val moves = ClubBookMoves(
                doors, own, busy != null, { picture = it },
                { what, book ->
                    over = what
                    about = book.id
                },
                { starting = it.id },
            ) { shelved = it }
            at.known.old?.let { OutOfDate(it, what = "club", whose = "this") }
            BoxWithConstraints {
                val now = @Composable { ReadingNow(club, at, me, today, zone, moves) }
                val others = @Composable {
                    UpNext(club, starting, moves, share) { book ->
                        StartQuestion(book, club.current, today, changing.busy, { day -> changing.run { reads.start(book, club.current?.id, day) } }) { starting = null }
                    }
                    if (club.finished.isNotEmpty() || club.role.isAdmin) Finished(club, at.known.fresh, moves)
                }
                if (maxWidth >= 720.dp && !Theme.largeText) Row(horizontalArrangement = Arrangement.spacedBy(20.dp)) {
                    Column(Modifier.weight(1f)) { now() }
                    Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(16.dp)) { others() }
                } else Column(verticalArrangement = Arrangement.spacedBy(16.dp)) {
                    now()
                    others()
                }
            }
        }
        // About the one it reads, or one that waits. Should another admin have settled it meanwhile, it's nobody's question anymore.
        val book = club?.let { if (over == Over.Remove) it.upNext else listOfNotNull(it.current) }?.find { it.id == about }
        LaunchedEffect(club == null, book == null) { if (club != null && book == null) over = null }
        if (book != null) Overs(over, club, book, today, reads, doors, { changing.run(it) }) { over = null }
        shelved?.let { ClubShelfBookSheet(it, reads, today) { shelved = null } }
        picture?.let { SharePictureSheet(it, studio) { picture = null } }
    }
    for (saving in listOf(adding, changing)) (saving.answer as? Outcome.Failed)?.let { Problem(it.words) { saving.told() } }
}

/** What's asked before something changes for the whole club, and the sheet with its day. */
@Composable
private fun Overs(over: Over?, club: Club, book: ClubBook, today: String, reads: ClubReads, doors: ClubDoors, change: (suspend () -> Outcome) -> Unit, close: () -> Unit) {
    val title = book.book.title
    when (over) {
        Over.Replace -> Question(
            "Replace $title?", "Choose a new book", { doors.choose(club.id, true) }, "The book you pick becomes the club's current read, and $title moves to finished books.",
            other = "Add to Up next instead" to { doors.choose(club.id, false) }, danger = false, close = close,
        )
        Over.Finish -> Question("Mark $title finished?", "Mark finished", { change { reads.finish(book) } }, "It moves to the club's finished books for everyone.", danger = false, close = close)
        Over.Remove -> Question("Remove $title from Up next?", "Remove", { change { reads.drop(book) } }, close = close)
        Over.Day -> ClubFinishDaySheet(book, reads, today, close)
        null -> {}
    }
}

@Composable
private fun ReadingNow(club: Club, at: AtClub, me: String, today: String, zone: ZoneId, moves: ClubBookMoves) {
    val current = club.current
    TitledCard(if (current == null) "Pick a book" else "Reading now", end = if (!club.role.isAdmin) null else ({ if (current == null) CardAction("Choose a book", Modifier.reaching()) { moves.doors.choose(club.id, true) } else ChooseAnother(club, current, moves) })) {
        Column(verticalArrangement = Arrangement.spacedBy(18.dp)) {
            if (current == null) NoBookPicked(club) else NowReading(club, current, at, me, today, zone, moves)
            at.known.quests?.let { QuestBars(it) }
        }
    }
}

@Composable
private fun NowReading(club: Club, current: ClubBook, at: AtClub, me: String, today: String, zone: ZoneId, moves: ClubBookMoves) {
    val words = @Composable { room: Modifier ->
        Column(room, verticalArrangement = Arrangement.spacedBy(10.dp)) {
            Column(verticalArrangement = Arrangement.spacedBy(4.dp)) {
                ClubTitle(current.book, moves.doors.book, size = 22)
                ClubBooks.readingSince(current.startedAt, today, zone)?.let { Text(it, color = Theme.colors.inkMuted, style = Theme.footnote) }
            }
            FlowRow(horizontalArrangement = Arrangement.spacedBy(8.dp), verticalArrangement = Arrangement.spacedBy(10.dp)) {
                SmallPill("Discussion", { moves.doors.talk(club.id, current.id) }, fresh = at.known.fresh[current.id] ?: 0, strong = true)
                NextMove(current.book, at.mine, at.books != null, moves.own)
                if (club.role.isAdmin) SmallPill("Mark finished", { moves.ask(Over.Finish, current) }, enabled = !moves.busy)
            }
        }
    }
    if (Theme.largeText) {
        ClubCover(current.book, at.mine, 84.dp, moves.doors.book)
        words(Modifier)
    } else Row(horizontalArrangement = Arrangement.spacedBy(16.dp)) {
        ClubCover(current.book, at.mine, 84.dp, moves.doors.book)
        words(Modifier.weight(1f))
    }
    if (club.role.isAdmin || current.finishBy != null) FinishBy(current, today, club.role.isAdmin) { moves.ask(Over.Day, current) }
    SmallPill("Share as picture", { moves.share(club.pick(current)) }, icon = R.drawable.share)
    at.places?.let { WhereEveryoneIs(club, it, me, moves.doors.person) }
}

/** In the middle of a book both ways are spelled out. */
@Composable
private fun ChooseAnother(club: Club, current: ClubBook, moves: ClubBookMoves) = Box {
    var open by remember { mutableStateOf(false) }
    SmallPill("Choose a book", { open = true }, after = R.drawable.down, says = "Choose a book: add one up next, or replace the current book")
    ChoiceMenu(open, { open = false }, listOf(
        Choice("Add to Up next", R.drawable.plus) { moves.doors.choose(club.id, false) },
        Choice("Replace ${current.book.title}…", R.drawable.update) { moves.ask(Over.Replace, current) },
    ))
}

@Composable
private fun FinishBy(book: ClubBook, today: String, change: Boolean, edit: () -> Unit) = Beside(Modifier.fillMaxWidth()) {
    val none = book.finishBy == null
    Column(Modifier.semantics(mergeDescendants = true) {}) {
        Text("Finish by", color = Theme.colors.inkMuted, style = Theme.footnote.copy(fontWeight = FontWeight.SemiBold))
        Text(ClubBooks.finishBy(book.finishBy, today), color = if (none) Theme.colors.inkMuted else Theme.colors.ink, style = if (none) Theme.footnote else Theme.callout.copy(fontWeight = FontWeight.SemiBold))
    }
    if (change) SmallPill(if (none) "Set a date" else "Change", edit, says = if (none) "Set a date to finish ${book.book.title} by" else "Change the finish date for ${book.book.title}")
}

/** The line, who got past you on it, and everyone with how far they are. */
@Composable
private fun WhereEveryoneIs(club: Club, places: List<ClubPlace>, me: String, open: (username: String) -> Unit) = Column(verticalArrangement = Arrangement.spacedBy(10.dp)) {
    val who = remember(club) { club.members.associateBy { it.userId } }
    val name = { id: String -> if (id == me) "You" else who[id]?.name ?: "Former member" }
    val rows = places.map { Race.Row(it.userId, if (it.finished) 100.0 else it.percent, it.weekAgo, it.finished) }.sortedByDescending { it.percent }
    Text("Where everyone is", Modifier.semantics { heading() }, color = Theme.colors.inkMuted, style = Theme.footnote.copy(fontWeight = FontWeight.SemiBold))
    if (rows.isEmpty()) return@Column Text("Nobody has logged progress yet.", color = Theme.colors.inkMuted, style = Theme.footnote)
    RaceLine(rows, me, Race.spoken(rows, me, name), { RacingFace(who[it], yours = it == me) })
    PassedYou(rows, me) { who[it]?.person?.displayName }
    Column { for (row in rows) Place(name(row.userId), row, who[row.userId]?.person?.let { { open(it.username) } }) }
}

/** Somebody's place. The whole line leads to them, if they're still there. */
@Composable
private fun Place(name: String, row: Race.Row, open: (() -> Unit)?) {
    val at = @Composable { room: Modifier -> Text(if (row.finished) "Finished" else Percent.text(row.percent), room, color = Theme.colors.inkMuted, textAlign = TextAlign.End, style = Theme.footnote.copy(fontFeatureSettings = "tnum")) }
    val leads = if (open == null) Modifier.semantics(mergeDescendants = true) {} else Modifier.clickable(role = Role.Button, onClick = open)
    Box(Modifier.fillMaxWidth().clip(RoundedCornerShape(12.dp)).then(leads).heightIn(min = 48.dp), contentAlignment = Alignment.CenterStart) {
        // A column for the names couldn't hold one at the largest sizes.
        if (Theme.largeText) Column(Modifier.padding(vertical = 6.dp), verticalArrangement = Arrangement.spacedBy(6.dp)) {
            Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                Text(name, Modifier.weight(1f), maxLines = 2, overflow = TextOverflow.Ellipsis, style = Theme.callout)
                at(Modifier)
            }
            ProgressLine(row.percent, height = 6.dp)
        } else Row(horizontalArrangement = Arrangement.spacedBy(12.dp), verticalAlignment = Alignment.CenterVertically) {
            Text(name, Modifier.width(wide(96)), maxLines = 1, overflow = TextOverflow.Ellipsis, style = Theme.callout)
            ProgressLine(row.percent, Modifier.weight(1f), height = 6.dp)
            at(Modifier.widthIn(min = wide(56)))
        }
    }
}

/** So much room at the usual size of text, and more with larger. */
@Composable
private fun wide(size: Int): Dp = with(LocalDensity.current) { size.sp.toDp() }

@Composable
private fun UpNext(club: Club, starting: String?, moves: ClubBookMoves, share: (@Composable () -> Unit)?, question: @Composable (ClubBook) -> Unit) =
    TitledCard("Up next", end = if (!club.role.isAdmin) share else ({
        FlowRow(horizontalArrangement = Arrangement.spacedBy(8.dp), verticalArrangement = Arrangement.spacedBy(10.dp), itemVerticalAlignment = Alignment.CenterVertically) {
            share?.invoke()
            CardAction("Add a book", Modifier.reaching()) { moves.doors.choose(club.id, false) }
        }
    })) {
        if (club.upNext.isEmpty()) return@TitledCard Hint(if (club.role.isAdmin) "Nothing lined up. Add a book, or let the club vote on one." else "Nothing lined up yet. The club's vote picks what's next.")
        Lines(club.upNext, { it.id }) { book ->
            Column {
                Row(horizontalArrangement = Arrangement.spacedBy(4.dp), verticalAlignment = Alignment.CenterVertically) {
                    BookRow(book, moves.doors.book, Modifier.weight(1f))
                    val title = book.book.title
                    if (club.role.isAdmin) MoreButton("Options for $title") {
                        listOf(
                            Choice("Share as picture", R.drawable.share) { moves.share(club.pick(book)) },
                            Choice("Start reading it now", R.drawable.play, enabled = !moves.busy) { moves.start(book) },
                            Choice("Remove", R.drawable.remove, danger = true, enabled = !moves.busy) { moves.ask(Over.Remove, book) },
                        )
                    } else IconTap(R.drawable.share, "Share $title as a picture") { moves.share(club.pick(book)) }
                }
                if (starting == book.id && club.role.isAdmin) Box(Modifier.padding(top = 4.dp, bottom = 12.dp)) { question(book) }
            }
        }
    }

/** What can be done about a line, at its end. */
@Composable
private fun IconTap(@DrawableRes icon: Int, says: String, tap: () -> Unit) = Box(
    Modifier.size(48.dp).clip(CircleShape).clickable(role = Role.Button, onClick = tap).semantics { contentDescription = says }, contentAlignment = Alignment.Center,
) { Icon(painterResource(icon), null, Modifier.size(22.dp), tint = Theme.colors.inkMuted) }

/** A book in a list. Held it has the menu of your own copy, or what gets you one. */
@Composable
private fun BookRow(book: ClubBook, open: (String) -> Unit, modifier: Modifier = Modifier) = Held(book.book, modifier) { hold ->
    OpenRow(book.book.title, listOf(book.book.authors.joinToString()), { open(book.book.id) }, chevron = false, hold = hold, under = { ClubBookWhen(book) }) { BookCover(book.book.title, book.book.authors.firstOrNull(), book.book.coverUrl, Modifier.width(36.dp), small = true) }
}

/** All it has read, each with what the club says of it. What's new there comes first. */
@Composable
private fun Finished(club: Club, fresh: Map<String, Int>, moves: ClubBookMoves) = TitledCard("Finished", end = {
    FlowRow(horizontalArrangement = Arrangement.spacedBy(12.dp), verticalArrangement = Arrangement.spacedBy(10.dp), itemVerticalAlignment = Alignment.CenterVertically) {
        if (club.finished.isNotEmpty()) Text(Words.counted(club.finished.size, "book"), color = Theme.colors.inkMuted, style = Theme.footnote)
        if (club.role.isAdmin) CardAction("Add past books", Modifier.reaching()) { moves.doors.past(club.id) }
    }
}) {
    val latest = club.finished.firstOrNull() ?: return@TitledCard Hint("Nothing yet. Add what the club read before Book Worms, and it goes on the club's shelf.")
    Lines(club.finished.sortedBy { (fresh[it.id] ?: 0) == 0 }, { it.id }) { book ->
        val new = fresh[book.id] ?: 0
        val title = book.book.title
        val talk = @Composable { SmallPill("Discussion", { moves.doors.talk(club.id, book.id) }, says = "Discussion for $title" + if (new > 0) ", ${Words.fresh(new)}" else "", fresh = new, strong = new > 0) }
        val change = @Composable { if (club.role.isAdmin) IconTap(R.drawable.edit, "Change $title") { moves.change(book) } }
        // Under a title it would squeeze, the button lines up with it. The largest text needs all of the line.
        if (Theme.largeText) Column {
            Row(verticalAlignment = Alignment.CenterVertically) {
                BookRow(book, moves.doors.book, Modifier.weight(1f))
                change()
            }
            talk()
        } else Row(verticalAlignment = Alignment.CenterVertically) {
            Beside(Modifier.weight(1f), under = 0.dp, inset = 48.dp) {
                BookRow(book, moves.doors.book)
                talk()
            }
            change()
        }
    }
    SmallPill("Share how we rated ${latest.book.title}", { moves.share(Moment.ClubFinish(latest.id, latest.book.id, club.name)) }, icon = R.drawable.share)
}

private fun Club.pick(book: ClubBook) = Moment.ClubPick(book.id, book.book.id, name, book.book.title)
