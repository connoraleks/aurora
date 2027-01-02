package live.bookworms.app.friends

import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.FlowRow
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.width
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Modifier
import androidx.compose.ui.semantics.LiveRegionMode
import androidx.compose.ui.semantics.liveRegion
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import java.time.Instant
import kotlinx.coroutines.coroutineScope
import kotlinx.coroutines.launch
import live.bookworms.app.data.FriendNote
import live.bookworms.app.data.WaitingNote
import live.bookworms.app.design.Beside
import live.bookworms.app.design.BookCover
import live.bookworms.app.design.CoverTap
import live.bookworms.app.design.Hold
import live.bookworms.app.design.Lines
import live.bookworms.app.design.Problem
import live.bookworms.app.design.SmallPill
import live.bookworms.app.design.TextButton
import live.bookworms.app.design.Theme
import live.bookworms.app.design.TitledCard
import live.bookworms.app.library.Adding
import live.bookworms.app.library.Held
import live.bookworms.app.library.HeldFor
import live.bookworms.app.library.Outcome
import live.bookworms.app.library.missingMoves
import live.bookworms.app.search.CatalogMoves
import live.bookworms.app.search.addingChoices
import live.bookworms.rules.Bookcase
import live.bookworms.rules.BuddyRead
import live.bookworms.rules.FoundBook
import live.bookworms.rules.FriendBook
import live.bookworms.rules.Lending
import live.bookworms.rules.LoanWaiting
import live.bookworms.rules.Person
import live.bookworms.rules.SpaceBook
import live.bookworms.rules.WordFilter
import live.bookworms.rules.Words

/** One thing that waits for you, or [Unheard] when [what] friends sent couldn't be asked. */
internal sealed class Waits(val key: String) {
    class Request(val person: Person) : Waits("f${person.id}")
    class Loaned(val what: LoanWaiting) : Waits("l${what.id}")
    class Together(val read: BuddyRead) : Waits("b${read.id}")
    class Recommended(val note: FriendNote, val book: SpaceBook) : Waits("r${note.id}")
    class Reached(val note: FriendNote) : Waits("n${note.id}")
    class Ahead(val note: WaitingNote) : Waits("w${note.id}")
    class Unheard(val what: String) : Waits("unheard")
}

/** All that waits for you, in its order, or null when nothing does. When the last try failed that's among it, if this is where it [says] so. */
internal fun waiting(asked: List<Person>, sent: KnownNotes, reads: KnownBuddies, loans: KnownLoans, today: String, says: Boolean): List<Waits>? = buildList {
    asked.mapTo(this) { Waits.Request(it) }
    Lending.inbox(loans.lending.orEmpty(), loans.borrowing.orEmpty(), today).mapTo(this) { Waits.Loaned(it) }
    reads.reads?.mapTo(this) { Waits.Together(it) }
    sent.forYou?.run {
        recommended.mapNotNullTo(this@buildList) { note -> note.book?.let { Waits.Recommended(note, it) } }
        reached.mapTo(this@buildList) { Waits.Reached(it) }
        waiting.mapTo(this@buildList) { Waits.Ahead(it) }
    }
    val unheard = listOfNotNull("friends' notes".takeIf { sent.old != null }, "buddy reads".takeIf { reads.old != null }, "loans".takeIf { loans.old != null })
    if (unheard.isNotEmpty() && says) add(Waits.Unheard("your ${Words.listed(unheard)}"))
}.ifEmpty { null }

/** What can be done with what friends sent you: [want] the book or [dismiss] it, and what any book offers. */
internal class SentMoves(val me: String, val covers: Boolean, val notes: NoteMoves, val books: CatalogMoves, val want: (FriendNote, FoundBook) -> Unit, val dismiss: (FriendNote) -> Unit, val reads: BuddyMoves, val loans: LoanMoves, val again: () -> Unit)

@Composable
internal fun rememberSentMoves(store: NotesStore, buddies: BuddyStore, loans: LendingStore, today: String, now: Instant, adding: Adding, me: String, covers: Boolean, doors: PeopleDoors): SentMoves {
    var problem by rememberSaveable { mutableStateOf<String?>(null) }
    val notes = rememberNoteMoves(store, me, doors.person)
    problem?.let { Problem(it) { problem = null } }
    return SentMoves(
        me, covers, notes, missingMoves(adding, doors.book) { problem = it }, { note, book -> notes.run { store.want(note, book, adding) } }, { note -> notes.run { store.dismiss(note.id) } }, rememberBuddyMoves(buddies, me, now, doors.buddyRead), rememberLoanMoves(loans, today),
        {
            notes.run {
                coroutineScope {
                    launch { buddies.load(force = true) }
                    launch { loans.load(force = true) }
                    store.load(force = true)
                }
                Outcome.Saved
            }
        },
    )
}

private const val WANTED = "want_to_read"

/** To your library with it, unless it's there: then it stays where it is. */
private suspend fun NotesStore.want(note: FriendNote, book: FoundBook, adding: Adding): Outcome {
    val new = adding.copy(book) == null
    // Onto no shelf: one that turns out to be there isn't moved then.
    val outcome = if (new) adding.add(book, WANTED) { Outcome.Saved } else Outcome.Saved
    if (outcome != Outcome.Saved) return outcome
    val status = adding.copy(book)?.status ?: WANTED
    notes.show(if (new && status == WANTED) "Added to ${Bookcase.title(status)}" else "Already in ${Bookcase.title(status)}.")
    had(note.id)
    return outcome
}

/** Everything that waits for your answer, and what friends left for you (ForYouCard on the iPhone). */
@Composable
internal fun ForYou(rows: List<Waits>, now: Instant, moves: PeopleMoves, sent: SentMoves, modifier: Modifier = Modifier) {
    val count = rows.count { it !is Waits.Unheard }
    TitledCard("For you", modifier, end = { if (count > 0) Count(count, "waiting") }) {
        Lines(rows, { it.key }) { row ->
            when (row) {
                is Waits.Request -> PersonRow(row.person, { moves.doors.person(row.person.username) }, "Friend request") {
                    PersonPill("Accept", row.person, strong = true, moves::accept)
                    PersonPill("Decline", row.person, act = moves::end)
                }
                is Waits.Loaned -> LoanRow(row.what, sent.loans, sent.books)
                is Waits.Together -> BuddyRow(row.read, sent.reads, named = true, labelled = true)
                is Waits.Recommended -> RecommendedRow(row.note, row.book, sent)
                is Waits.Reached -> NoteRow(row.note, sent.me, named = true, sent.covers, now, sent.notes, row.note.book?.let { { moves.doors.book(it.id) } })
                is Waits.Ahead -> WaitingRow(row.note, named = true) { moves.doors.book(row.note.book.id) }
                is Waits.Unheard -> Beside(Modifier.fillMaxWidth()) {
                    Text("Couldn't load ${row.what}.", Modifier.semantics { liveRegion = LiveRegionMode.Polite }, color = Theme.colors.inkMuted, style = Theme.callout)
                    TextButton("Try again", sent.again, color = Theme.colors.accent, style = Theme.callout.copy(fontWeight = FontWeight.SemiBold))
                }
            }
        }
    }
}

/** As the catalogs would have it, to put it in your library. */
internal val SpaceBook.found get() = FoundBook(title, authors = authors, coverUrl = coverUrl, bookId = id)

/** As it stands where the page has all its authors. */
internal fun FriendBook.asSpaceBook() = SpaceBook(id, title, listOfNotNull(author), coverUrl)

/** Leads to the book, and held it offers what your copy of it does, or how to get one. */
@Composable
internal fun WaitingCover(book: SpaceBook, books: CatalogMoves) {
    val found = book.found
    val cover = @Composable { hold: Hold? ->
        CoverTap(book.title, { books.open(found) }, hold = hold) { BookCover(book.title, book.authors.firstOrNull(), book.coverUrl, Modifier.width(48.dp)) }
    }
    val yours = books.copy(found)
    if (yours != null) Held(yours, content = cover) else addingChoices(found, books).let { ways -> HeldFor({ ways }, content = cover) }
}

/** A book a friend thinks you'd like: to your library with it, or away (RecommendationRowView on the iPhone). */
@Composable
private fun RecommendedRow(note: FriendNote, book: SpaceBook, moves: SentMoves) = Row(Modifier.fillMaxWidth().padding(vertical = 10.dp), horizontalArrangement = Arrangement.spacedBy(12.dp)) {
    WaitingCover(book, moves.books)
    Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(4.dp)) {
        Column(Modifier.semantics(mergeDescendants = true) {}, verticalArrangement = Arrangement.spacedBy(4.dp)) {
            Text(book.title, style = Theme.callout.copy(fontWeight = FontWeight.SemiBold))
            Text("${note.author?.displayName ?: "A friend"} thinks you'd like it", color = Theme.colors.inkMuted, style = Theme.footnote)
            note.body?.let { Text("“${WordFilter.shown(it, moves.covers)}”", style = Theme.callout) }
        }
        FlowRow(Modifier.padding(top = 4.dp), horizontalArrangement = Arrangement.spacedBy(8.dp)) {
            val free = !moves.notes.busy
            SmallPill("Want to read", { moves.want(note, book.found) }, says = "Want to read, ${book.title}", enabled = free, strong = true)
            SmallPill("Not for me", { moves.dismiss(note) }, says = "Not for me, ${book.title}", enabled = free)
            if (note.body != null) SmallPill("Report", { moves.notes.report(note) }, says = "Report, ${book.title}")
        }
    }
}
