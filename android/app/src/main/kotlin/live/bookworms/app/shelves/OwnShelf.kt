package live.bookworms.app.shelves

import androidx.compose.foundation.ScrollState
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.FlowRow
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import java.time.Instant
import kotlinx.coroutines.launch
import live.bookworms.app.data.MyShelf
import live.bookworms.app.design.Arranged
import live.bookworms.app.design.Beside
import live.bookworms.app.design.CardAction
import live.bookworms.app.design.Choice
import live.bookworms.app.design.GlassPanel
import live.bookworms.app.design.Hint
import live.bookworms.app.design.Problem
import live.bookworms.app.design.Question
import live.bookworms.app.design.RowDivider
import live.bookworms.app.design.TextButton
import live.bookworms.app.design.Theme
import live.bookworms.app.design.TitledCard
import live.bookworms.app.friends.CheerCounts
import live.bookworms.app.friends.Draft
import live.bookworms.app.friends.FriendStore
import live.bookworms.app.friends.PeopleDoors
import live.bookworms.app.library.FillShelf
import live.bookworms.app.library.Held
import live.bookworms.app.library.MyShelves
import live.bookworms.app.library.OpenShelf
import live.bookworms.app.library.Outcome
import live.bookworms.app.library.Pickers
import live.bookworms.app.library.ShelfAudienceSheet
import live.bookworms.app.library.ShelfNameSheet
import live.bookworms.app.shell.anchored
import live.bookworms.app.shell.rememberPageAnchor
import live.bookworms.rules.Cheers
import live.bookworms.rules.SharedShelf
import live.bookworms.rules.ShelfOrder
import live.bookworms.rules.WhoSees
import live.bookworms.rules.Words

/** So many books show before all of them are asked for. */
private const val AT_FIRST = 50

/** One of your shelves (OwnShelfCards on the iPhone): its name, who can see it, what friends suggested and said, and its books with your notes, in your order. */
@Composable
internal fun OwnShelf(shelf: SharedShelf, model: ShelfPageModel, mine: MyShelves, library: WhoSees?, pickers: Pickers, friends: FriendStore, covers: Boolean, doors: PeopleDoors, draft: Draft, note: NoteDraft, scroll: ScrollState, atReplies: Boolean, now: Instant) {
    val all by mine.all.collectAsStateWithLifecycle()
    val scope = rememberCoroutineScope()
    var problem by rememberSaveable { mutableStateOf<String?>(null) }
    var naming by rememberSaveable { mutableStateOf(false) }
    var choosing by rememberSaveable { mutableStateOf(false) }
    var filling by rememberSaveable { mutableStateOf(false) }
    val known = all?.any { it.id == shelf.id } == true

    /** When your shelves couldn't be had, only the database can say how it is now. */
    suspend fun saved(change: suspend () -> Outcome): Outcome = change().also { if (it == Outcome.Saved && !known) model.load() }
    fun run(change: suspend () -> Outcome) {
        scope.launch { (saved(change) as? Outcome.Failed)?.let { problem = it.words } }
    }

    GlassPanel(Modifier.fillMaxWidth()) {
        Column(verticalArrangement = Arrangement.spacedBy(6.dp)) {
            Text(shelf.name, Modifier.semantics { heading() }, style = Theme.display(28))
            FlowRow(horizontalArrangement = Arrangement.spacedBy(12.dp), itemVerticalAlignment = Alignment.CenterVertically) {
                Hint("Your shelf · ${Words.counted(shelf.count, "book")}")
                CardAction("Rename", Modifier.semantics { contentDescription = "Rename this shelf" }) { naming = true }
            }
            // Your own words, as you wrote them.
            shelf.description?.let { Hint(it) }
            shelf.copiedFrom?.let { CopiedFrom(it, doors) }
        }
    }
    ShelfSharing(shelf, model, library, friends, doors, { choosing = true }) { on -> run { mine.number(shelf.id, on) } }
    ShelfSuggestions(shelf, model, covers, doors)
    if (shelf.cheers.isNotEmpty()) GlassPanel(Modifier.fillMaxWidth()) {
        Beside(Modifier.fillMaxWidth()) {
            Hint("Cheers from friends")
            CheerCounts(Cheers.tally(shelf.cheers, shelf.owner.id))
        }
    }
    val replies = rememberPageAnchor()
    if (shelf.sharedAt != null || shelf.replies.isNotEmpty() || shelf.cheers.isNotEmpty()) ShelfReplies(shelf, model, shelf.owner.id, covers, doors, draft, now, Modifier.anchored(replies, atReplies))
    Books(shelf, mine, note, pickers, covers, doors, scroll, model::note, ::run) {
        if (known) filling = true else run { if (mine.refresh() != null) Outcome.Saved.also { filling = true } else Outcome.Failed(NOT_NOW) }
    }

    val open = OpenShelf(shelf.id, shelf.name, shelf.description, ShelfOrder.Mine, shelf.audience)
    if (naming) ShelfNameSheet(open, all.orEmpty().filter { it.id != shelf.id }.map { it.name }, model.notes, { naming = false }) { name, about -> saved { mine.change(shelf.id, name, about) } }
    if (choosing) ShelfAudienceSheet(open, library, model.notes, { choosing = false }) { saved { mine.show(shelf.id, it) } }
    if (filling) FillShelf(shelf.id, pickers.shelf, mine, pickers.adding, pickers.finder, { problem = it }) { filling = false }
    problem?.let { Problem(it) { problem = null } }
}

/** In your order, which a handle changes. What's been moved stands there while it's saved, and goes back when that fails. */
@Composable
private fun Books(shelf: SharedShelf, mine: MyShelves, note: NoteDraft, pickers: Pickers, covers: Boolean, doors: PeopleDoors, scroll: ScrollState, save: suspend (copyId: String, words: String) -> Outcome, run: (suspend () -> Outcome) -> Unit, add: () -> Unit) = TitledCard("Books") {
    val rows by pickers.shelf.books.collectAsStateWithLifecycle()
    var all by rememberSaveable { mutableStateOf(false) }
    /** The order under your finger, and until it's saved. */
    var moved by remember { mutableStateOf<List<String>?>(null) }
    /** The book whose note is to be written once the one you're writing may go. */
    var next by rememberSaveable { mutableStateOf<String?>(null) }
    val entries = shelf.books.associateBy { it.copyId.orEmpty() }
    val stand = entries.keys.toList()
    fun ids() = moved?.let { order -> stand.sortedBy(order::indexOf) } ?: stand
    val now = MyShelf(shelf.id, shelf.name, shelf.description, stand, shelf.audience.key, shelf.numbered)
    fun write(copyId: String) { entries[copyId]?.let(note::open) }

    Column {
        if (stand.isEmpty()) Hint("No books on this shelf yet.")
        else {
            // The book whose note you're writing stays in sight.
            val shown = if (all || ids().indexOf(note.copyId) >= AT_FIRST) Int.MAX_VALUE else AT_FIRST
            Arranged(
                ::ids, { entries[it]?.book?.title.orEmpty() }, scroll, { moved = it }, loose = true, shown = shown,
                also = { id ->
                    listOf(Choice("Take off this shelf", danger = true, apart = stand.size > 1) {
                        run { mine.take(now, listOf(id), tell = true, said = "${entries[id]?.book?.title} is off this shelf. It stays in your library.") }
                    })
                },
                moved = { _, _ ->
                    val order = ids()
                    run { mine.arrange(now, order).also { if (moved == order) moved = null } }
                },
            ) { at, id ->
                val entry = entries[id] ?: return@Arranged
                Held(rows?.find { it.id == id }) { hold ->
                    // What's being changed stands in its box, not above it as well.
                    ShelfBookRow(if (note.copyId == id) entry.copy(note = null) else entry, if (shelf.numbered) at + 1 else null, covers, { doors.book(entry.book.id) }, hold = hold, under = {
                        if (note.copyId == id) NoteBox(note, entry.book.title) { save(id, it) }
                        else {
                            // Not while another is on its way: the box is still that one's, in case it can't be saved.
                            val free = !note.saving.busy
                            TextButton(
                                if (entry.note == null) "Add a note" else "Edit", { if (stand.any(note::waits)) next = id else write(id) },
                                Modifier.semantics { contentDescription = "${if (entry.note == null) "Add a note" else "Edit the note"} on ${entry.book.title}" },
                                free, if (free) Theme.colors.accent else Theme.colors.inkMuted, Theme.callout.copy(fontWeight = FontWeight.SemiBold),
                            )
                        }
                    })
                }
            }
            if (stand.size > AT_FIRST) {
                RowDivider()
                CardAction(if (shown > AT_FIRST) "Show fewer" else "Show all ${Words.formatCount(stand.size)}", Modifier.fillMaxWidth()) { all = !all }
            }
        }
        RowDivider()
        CardAction("Add books", Modifier.fillMaxWidth(), add)
    }
    next?.let { id -> Question("Discard what you wrote?", "Discard", { write(id) }, keep = "Keep writing") { next = null } }
}

private const val NOT_NOW = "Couldn't load your shelves. Try again."
