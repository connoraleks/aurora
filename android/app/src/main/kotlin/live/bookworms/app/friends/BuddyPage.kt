package live.bookworms.app.friends

import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.FlowRow
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.key
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.semantics.role
import androidx.compose.ui.unit.dp
import androidx.lifecycle.Lifecycle
import androidx.lifecycle.compose.LocalLifecycleOwner
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import androidx.lifecycle.repeatOnLifecycle
import java.time.Instant
import java.time.ZoneId
import kotlinx.coroutines.coroutineScope
import kotlinx.coroutines.launch
import kotlinx.serialization.json.add
import live.bookworms.app.R
import live.bookworms.app.clubs.BookMoves
import live.bookworms.app.clubs.ClubCover
import live.bookworms.app.clubs.ClubTitle
import live.bookworms.app.clubs.NextMove
import live.bookworms.app.data.BookNotes
import live.bookworms.app.data.GlowBook
import live.bookworms.app.data.ShelfRow
import live.bookworms.app.design.Choice
import live.bookworms.app.design.EmptyNote
import live.bookworms.app.design.Hint
import live.bookworms.app.design.Overline
import live.bookworms.app.design.PillButton
import live.bookworms.app.design.PillKind
import live.bookworms.app.design.Problem
import live.bookworms.app.design.Question
import live.bookworms.app.design.Saving
import live.bookworms.app.design.SmallPill
import live.bookworms.app.design.Theme
import live.bookworms.app.design.TitledCard
import live.bookworms.app.design.Waiting
import live.bookworms.app.design.rememberGlow
import live.bookworms.app.design.rememberSaving
import live.bookworms.app.library.Adding
import live.bookworms.app.library.LocalBookMenu
import live.bookworms.app.library.OutOfDate
import live.bookworms.app.library.Outcome
import live.bookworms.app.library.ShelfModel
import live.bookworms.app.library.WhenSlow
import live.bookworms.app.shell.SubPage
import live.bookworms.rules.BuddyRead
import live.bookworms.rules.BuddyReads
import live.bookworms.rules.BuddyRole
import live.bookworms.rules.BuddySchedule
import live.bookworms.rules.FoundBook
import live.bookworms.rules.NoteKind
import live.bookworms.rules.Person
import live.bookworms.rules.SearchMatch
import live.bookworms.rules.SpaceBook
import live.bookworms.rules.Words

/** What lies over the page. Who's being taken out is kept apart, by their id. */
private enum class OnRead { Schedule, Invite, Leave }

/**
 * A book you read together with friends (BuddyReadView on the iPhone): where everyone is, side by side, and the notes you leave
 * each other along the way, each of which opens when its reader gets there. Or the invitation to it, before you've joined.
 */
@Composable
fun BuddyPage(
    id: String, buddies: BuddyStore, notes: NotesStore, friends: FriendStore, shelf: ShelfModel, adding: Adding, me: String, covers: Boolean,
    doors: PeopleDoors, share: (SharedBook) -> Unit, source: suspend (bookId: String) -> ScheduleSource, now: () -> Instant = Instant::now, back: () -> Unit,
) {
    val known = buddies.opened.collectAsStateWithLifecycle().value[id] ?: KnownBuddyRead()
    val bookId = known.read?.book?.id
    val life = LocalLifecycleOwner.current
    LaunchedEffect(buddies, id, life) {
        life.repeatOnLifecycle(Lifecycle.State.RESUMED) {
            launch { friends.load() }
            launch { shelf.load() }
            buddies.open(id)
        }
    }
    LaunchedEffect(notes, bookId, life) { if (bookId != null) life.repeatOnLifecycle(Lifecycle.State.RESUMED) { notes.loadBook(bookId) } }
    val saving = rememberSaving("the buddy read")
    val leaving = rememberSaving("leave the buddy read")
    LaunchedEffect(leaving.answer) { if (leaving.answer == Outcome.Saved) back() }
    var over by rememberSaveable { mutableStateOf<OnRead?>(null) }
    var removing by rememberSaveable { mutableStateOf<String?>(null) }

    // It isn't "not open to you" in the moment before the page closes.
    var last by remember { mutableStateOf(known.read) }
    if (known.read != null) last = known.read
    val read = known.read ?: last.takeIf { leaving.busy || leaving.answer == Outcome.Saved }
    val free = !saving.busy && !leaving.busy
    val lists by friends.lists.collectAsStateWithLifecycle()
    val others = lists?.friends?.filter { one -> read?.members?.none { it.person.id == one.id } != false }
    val room = BuddyReads.MOST - (read?.members?.size ?: 0)

    SubPage(back, width = 720.dp, glow = rememberGlow(listOfNotNull(read?.book?.let { GlowBook(it.id, it.title, it.coverUrl) })), again = {
        coroutineScope {
            launch { friends.load(force = true) }
            if (bookId != null) launch { notes.loadBook(bookId) }
            buddies.open(id)
        }
    }) {
        when {
            read != null -> {
                known.old?.let { OutOfDate(it, what = "buddy read", whose = "this") }
                val books by shelf.books.collectAsStateWithLifecycle()
                val mine = remember(books, read.book) { books?.copyOf(read.book) }
                BuddyHeading(read, me, mine, doors.book)
                if (!read.joined) Invitation(read, free, { saving.run { buddies.answer(id, true) } }) { leaving.run { buddies.answer(id, false) } }
                val at = read.members.find { it.person.id == me }?.percent
                val today = now().atZone(ZoneId.systemDefault()).toLocalDate().toString()
                if (read.joined && (read.hosting || read.starts != null || read.ends != null || read.weeks.isNotEmpty())) ScheduleCard(read, at, today, if (read.hosting) ({ over = OnRead.Schedule }) else null)
                TitledCard("Where everyone is") {
                    BuddyStandings(read, me, doors.person, if (!read.hosting) null else ({ member ->
                        if (member.person.id == me || member.role == BuddyRole.Host) emptyList() else listOfNotNull(
                            if (!member.joined) null else if (member.role == BuddyRole.CoHost) Choice("Remove as co-host", R.drawable.person_key, enabled = free) { saving.run { buddies.cohost(id, member.person.id, false) } }
                            else Choice("Make co-host", R.drawable.person_key, enabled = free) { saving.run { buddies.cohost(id, member.person.id, true) } },
                            Choice(if (member.joined) "Take out of this buddy read" else "Cancel invitation", R.drawable.no_person, danger = true, apart = member.joined, enabled = free) { removing = member.person.id },
                        )
                    }))
                    if (read.joined) YourPlace(read.book, mine, books != null, rememberLogging(doors.book, saving) { adding.add(read.book.found(), "reading", tell = true) })
                }
                if (read.joined) {
                    Along(read, me, covers, now(), notes, doors.person) {
                        share(SharedBook(read.book.id, read.book.title, at, read.members.filter { it.joined && it.person.id != me }.map { it.person }))
                    }
                    MoreFriends(others, room, friends) { over = OnRead.Invite }
                    SmallPill("Leave this buddy read", { over = OnRead.Leave }, Modifier.align(Alignment.CenterHorizontally), enabled = free)
                }
            }
            known.closed -> EmptyNote("This buddy read isn't open to you")
            known.old != null -> NotLoaded(known.old, "this buddy read") { buddies.open(id) }
            else -> WhenSlow { Waiting("Loading the buddy read") }
        }
    }

    val leaves = known.read?.joined == true
    val out = known.read?.takeIf { it.hosting }?.members?.find { it.person.id == removing && it.role != BuddyRole.Host }
    // What was asked about isn't so anymore.
    LaunchedEffect(leaves, known.closed) { if (known.closed || known.read != null && !leaves) over = null }
    LaunchedEffect(out == null, known.read == null) { if (out == null && (known.closed || known.read != null)) removing = null }
    if (leaves) when (over) {
        OnRead.Schedule -> if (known.read.hosting) ScheduleSheet(known.read, { source(known.read.book.id) }, buddies, now().atZone(ZoneId.systemDefault()).toLocalDate().toString()) { over = null } else LaunchedEffect(Unit) {
            over = null
            buddies.notes.show("Only the hosts can change that.")
        }
        OnRead.Invite -> InviteBuddiesSheet(id, known.read.book.title, others.orEmpty(), room, buddies) { over = null }
        OnRead.Leave -> Question("Leave this buddy read?", "Leave", { leaving.run { buddies.leave(id) } }, "Your buddies stop seeing your progress in this book here.") { over = null }
        null -> {}
    }
    if (out != null) Question(
        if (out.joined) "Take ${out.person.displayName} out of this buddy read?" else "Cancel ${Words.possessive(out.person.displayName)} invitation?", if (out.joined) "Take out" else "Cancel invitation",
        { saving.run { buddies.remove(id, out.person.id) } }, "They can't be invited back to this one.", keep = if (out.joined) "Cancel" else "Keep it",
    ) { removing = null }
    for (one in listOf(saving, leaving)) (one.answer as? Outcome.Failed)?.let { Problem(it.words) { one.told() } }
}

/** Yours of it, in whichever edition. */
private fun List<ShelfRow>.copyOf(book: SpaceBook): ShelfRow? {
    val key = SearchMatch.bookKey(book.title, book.authors.firstOrNull())
    return find { it.bookId == book.id } ?: find { SearchMatch.bookKey(it.book.title, it.book.authors.firstOrNull()) == key }
}

private fun SpaceBook.found() = FoundBook(title, authors = authors, coverUrl = coverUrl, bookId = id)

/** Which book, who with and when. */
@Composable
private fun BuddyHeading(read: BuddyRead, me: String, mine: ShelfRow?, open: (bookId: String) -> Unit) {
    val words = @Composable { room: Modifier ->
        Column(room) {
            Overline("Buddy read")
            ClubTitle(read.book, open, authors = {}) {
                for (line in listOfNotNull(BuddyReads.with(read, me), BuddySchedule.dates(read.starts, read.ends))) Text(line, color = Theme.colors.inkMuted, style = Theme.callout)
            }
        }
    }
    if (Theme.largeText) Column(verticalArrangement = Arrangement.spacedBy(12.dp)) {
        ClubCover(read.book, mine, 84.dp, open)
        words(Modifier)
    } else Row(horizontalArrangement = Arrangement.spacedBy(16.dp), verticalAlignment = Alignment.CenterVertically) {
        ClubCover(read.book, mine, 84.dp, open)
        words(Modifier.weight(1f))
    }
}

@Composable
private fun Invitation(read: BuddyRead, free: Boolean, join: () -> Unit, decline: () -> Unit) = TitledCard("You're invited") {
    Text(
        "Join to read ${read.book.title} together. Everyone who joins sees each other's progress in this one book, whatever their privacy setting, and once you both finish, each other's rating. You can leave each other notes that open when you get there.",
        color = Theme.colors.inkMuted, style = Theme.callout,
    )
    FlowRow(horizontalArrangement = Arrangement.spacedBy(10.dp), verticalArrangement = Arrangement.spacedBy(10.dp)) {
        PillButton("Join", join, enabled = free)
        PillButton("Decline", decline, kind = PillKind.Secondary, enabled = free)
    }
}

/** What's yours to do about the book: log in your copy, or begin one. */
@Composable
private fun rememberLogging(open: (bookId: String) -> Unit, saving: Saving, start: suspend () -> Outcome): BookMoves {
    val menu = LocalBookMenu.current
    return BookMoves(open, menu?.let { { row -> it.logging(row).pick() } }, { saving.run(start) }, saving.busy)
}

@Composable
private fun YourPlace(book: SpaceBook, mine: ShelfRow?, known: Boolean, moves: BookMoves) {
    if (known && mine == null) Hint("Add the book to your library and log your reading to show up here.")
    NextMove(book, mine, known, moves)
}

/** The notes between the people of this one about its book, and the way to leave one where you are. */
@Composable
private fun Along(read: BuddyRead, me: String, covers: Boolean, now: Instant, store: NotesStore, person: (username: String) -> Unit, write: () -> Unit) = TitledCard("Notes along the way") {
    val known = store.books.collectAsStateWithLifecycle().value[read.book.id] ?: KnownBookNotes()
    val moves = rememberNoteMoves(store, me, person)
    val ids = read.members.mapTo(HashSet()) { it.person.id }
    val notes = known.notes?.run { BookNotes(received.filter { it.kind == NoteKind.Spot && it.author?.id in ids }, sent.filter { it.kind == NoteKind.Spot && it.recipient?.id in ids }, waiting.filter { it.author.id in ids }) }
    when {
        notes != null -> {
            known.old?.let { OutOfDate(it, what = "notes") }
            if (notes.run { received.isEmpty() && sent.isEmpty() && waiting.isEmpty() }) Text("Leave your buddies a note at the spot you're at. Each of them sees it when their own reading gets there.", color = Theme.colors.inkMuted, style = Theme.callout)
            else Column(Modifier.fillMaxWidth()) {
                for (note in notes.waiting) key(note.id) { WaitingRow(note, named = false) }
                for (note in notes.received + notes.sent) key(note.id) { NoteRow(note, me, named = false, covers, now, moves) }
            }
        }
        known.old != null -> NotLoaded(known.old, "your notes here") { store.loadBook(read.book.id) }
        else -> WhenSlow { Waiting("Loading the notes") }
    }
    if (read.members.any { it.joined && it.person.id != me }) SmallPill("Leave a note", write, icon = R.drawable.edit)
}

/** The way to ask in those of your friends who aren't in it, or null while nobody knows them. */
@Composable
private fun MoreFriends(others: List<Person>?, room: Int, friends: FriendStore, invite: () -> Unit) = TitledCard("Invite more friends") {
    val trouble by friends.trouble.collectAsStateWithLifecycle()
    when {
        room <= 0 -> Text("This buddy read is full (${BuddyReads.MOST} readers). For a bigger group, start a club in Social.", color = Theme.colors.inkMuted, style = Theme.callout)
        others == null -> trouble.let { if (it == null) WhenSlow { Waiting("Loading your friends") } else NotLoaded(it, "your friends") { friends.load(force = true) } }
        others.isEmpty() -> Text("All your friends are already here.", color = Theme.colors.inkMuted, style = Theme.callout)
        else -> SmallPill("Invite friends", invite, icon = R.drawable.person_add)
    }
}
