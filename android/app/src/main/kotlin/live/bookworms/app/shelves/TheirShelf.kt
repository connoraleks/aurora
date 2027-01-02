package live.bookworms.app.shelves

import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.FlowRow
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.key
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.semantics.LiveRegionMode
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.semantics.liveRegion
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.SpanStyle
import androidx.compose.ui.text.buildAnnotatedString
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.withStyle
import androidx.compose.ui.unit.dp
import androidx.lifecycle.Lifecycle
import androidx.lifecycle.compose.LocalLifecycleOwner
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import java.time.Instant
import kotlinx.coroutines.launch
import live.bookworms.app.R
import live.bookworms.app.book.ReportSheet
import live.bookworms.app.clubs.Ending
import live.bookworms.app.data.Cheered
import live.bookworms.app.data.Reply
import live.bookworms.app.data.ShelfRow
import live.bookworms.app.design.Avatar
import live.bookworms.app.design.CardAction
import live.bookworms.app.design.GlassPanel
import live.bookworms.app.design.Hint
import live.bookworms.app.design.Hold
import live.bookworms.app.design.Lines
import live.bookworms.app.design.LinkText
import live.bookworms.app.design.Problem
import live.bookworms.app.design.ProgressLine
import live.bookworms.app.design.RowDivider
import live.bookworms.app.design.SmallPill
import live.bookworms.app.design.TextButton
import live.bookworms.app.design.Theme
import live.bookworms.app.design.TitledCard
import live.bookworms.app.design.reaching
import live.bookworms.app.design.rememberSaving
import live.bookworms.app.design.seen
import live.bookworms.app.friends.ActivityStore
import live.bookworms.app.friends.CheerBar
import live.bookworms.app.friends.Count
import live.bookworms.app.friends.Draft
import live.bookworms.app.friends.PeopleDoors
import live.bookworms.app.friends.Replies
import live.bookworms.app.friends.ReplyMoves
import live.bookworms.app.friends.copyOf
import live.bookworms.app.friends.found
import live.bookworms.app.library.Held
import live.bookworms.app.library.HeldFor
import live.bookworms.app.library.Outcome
import live.bookworms.app.library.Pickers
import live.bookworms.app.library.key
import live.bookworms.app.library.missingMoves
import live.bookworms.app.search.CatalogMoves
import live.bookworms.app.search.addingChoices
import live.bookworms.app.shell.PageAnchor
import live.bookworms.app.shell.anchored
import live.bookworms.app.shell.rememberPageAnchor
import live.bookworms.rules.Cheers
import live.bookworms.rules.Reviews
import live.bookworms.rules.SharedShelf
import live.bookworms.rules.SharedShelves
import live.bookworms.rules.ShelfViewer
import live.bookworms.rules.WordFilter
import live.bookworms.rules.Words

/** A friend's shelf, or one you only have the link to: what it is, what you can do with it, what was said to it, and its books with where you stand in each. */
@Composable
internal fun TheirShelf(shelf: SharedShelf, model: ShelfPageModel, activity: ActivityStore, pickers: Pickers, covers: Boolean, doors: PeopleDoors, draft: Draft, atReplies: Boolean, now: Instant) {
    val replies = rememberPageAnchor()
    About(shelf, model, activity, pickers, covers, doors, replies)
    // The thread is for the owner's people.
    if (shelf.viewer == ShelfViewer.Friend) ShelfReplies(shelf, model, activity.userId, covers, doors, draft, now, Modifier.anchored(replies, atReplies))
    Books(shelf, pickers, covers, doors)
}

/** What was said to a shelf, whoever's it is. */
@Composable
internal fun ShelfReplies(shelf: SharedShelf, model: ShelfPageModel, me: String, covers: Boolean, doors: PeopleDoors, draft: Draft, now: Instant, modifier: Modifier = Modifier) = TitledCard(
    "Replies", modifier, shelf.replies.size.takeIf { it > 0 }?.let { many -> { Count(many, if (many == 1) "reply" else "replies") } },
) {
    Replies(
        shelf.replies.map { Reply(it.id, it.author, it.body, it.at) }, shelf.owner, "Shelf owner", me, covers, now, draft, ReplyMoves(model::answer, model::removeReply, model::reportReply, doors.person),
        none = SharedShelves.noReplies(shelf.owner.id == me, shelf.canAnswer, Words.firstName(shelf.owner.displayName)), most = SharedShelves.REPLY, write = shelf.canAnswer,
    )
}

@Composable
private fun About(shelf: SharedShelf, model: ShelfPageModel, activity: ActivityStore, pickers: Pickers, covers: Boolean, doors: PeopleDoors, replies: PageAnchor) {
    val first = Words.firstName(shelf.owner.displayName)
    val saving = rememberSaving("the shelf ${shelf.id}")
    val scope = rememberCoroutineScope()
    val life = LocalLifecycleOwner.current.lifecycle
    var said by rememberSaveable { mutableStateOf<String?>(null) }
    var suggesting by rememberSaveable { mutableStateOf(false) }
    var reporting by rememberSaveable { mutableStateOf(false) }

    GlassPanel(Modifier.fillMaxWidth()) {
        Column(verticalArrangement = Arrangement.spacedBy(12.dp)) {
            Ending({ TextButton("Report", { reporting = true }, Modifier.semantics { contentDescription = "Report this shelf" }, style = Theme.footnote.copy(fontWeight = FontWeight.Medium)) }) { Text(shelf.name, it.semantics { heading() }, style = Theme.display(28)) }
            Whose(shelf, doors)
            shelf.description?.let { Hint(WordFilter.shown(it, covers)) }
            shelf.copiedFrom?.let { CopiedFrom(it, doors) }
            SharedShelves.progress(shelf)?.let { words ->
                Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
                    Text(words, style = Theme.callout.copy(fontWeight = FontWeight.SemiBold))
                    ProgressLine(100.0 * (shelf.myRead ?: 0) / shelf.count, height = 6.dp)
                }
            }
            if (shelf.viewer == ShelfViewer.Friend) CheerBar(Cheers.tally(shelf.cheers, activity.userId), { cheer, give -> activity.cheer(Cheered.Shelf(shelf.id), cheer, give) }) {
                SmallPill(Reviews.replyLabel(shelf.replyCount), { scope.launch { replies.show() } }, icon = R.drawable.comment)
            }
            FlowRow(horizontalArrangement = Arrangement.spacedBy(8.dp), verticalArrangement = Arrangement.spacedBy(4.dp)) {
                SharedShelves.addMissing(shelf.missing)?.let { SmallPill(it, { saving.run { model.addMissing { words -> said = words } } }, enabled = !saving.busy, strong = true) }
                SmallPill("Save a copy", {
                    saving.run {
                        said = null
                        model.copy { id ->
                            model.notes.show("Saved to your shelves. This copy is yours to change.")
                            // Not over a page you went on to.
                            if (life.currentState.isAtLeast(Lifecycle.State.RESUMED)) doors.shelf(id, false)
                        }
                    }
                }, enabled = !saving.busy)
                if (shelf.canAnswer) SmallPill("Suggest a book", { suggesting = true }, enabled = !saving.busy)
            }
            (if (saving.busy) "Working…" else said)?.let { Text(it, Modifier.semantics { liveRegion = LiveRegionMode.Polite }, color = Theme.colors.inkMuted, style = Theme.footnote) }
            for (waits in shelf.suggestions) Waits(waits, first, !saving.busy) {
                saving.run { model.takeBack(waits.id).also { if (it == Outcome.Saved) said = "Taken back." } }
            }
        }
    }
    if (suggesting) SuggestBookSheet(shelf, model, pickers, { said = "Sent. $first decides whether it goes on." }) { suggesting = false }
    if (reporting) ReportSheet("Report shelf", model::report) { reporting = false }
    (saving.answer as? Outcome.Failed)?.let { Problem(it.words) { saving.told() } }
}

/** Whose shelf a saved copy was made from, which leads there while it's there. */
@Composable
internal fun CopiedFrom(from: SharedShelf.CopiedFrom, doors: PeopleDoors) {
    val words = SharedShelves.copiedFrom(from)
    from.shelfId?.let { LinkText("", words) { doors.shelf(it, false) } } ?: Text(words, color = Theme.colors.inkMuted, style = Theme.footnote)
}

/** Whose it is, who leads to their page, and how much is on it. */
@Composable
private fun Whose(shelf: SharedShelf, doors: PeopleDoors) = FlowRow(horizontalArrangement = Arrangement.spacedBy(6.dp), itemVerticalAlignment = Alignment.CenterVertically) {
    val owner = shelf.owner
    Box(Modifier.reaching().clip(RoundedCornerShape(8.dp)).clickable(role = Role.Button) { doors.person(owner.username) }.semantics { contentDescription = owner.displayName }.heightIn(min = 48.dp), contentAlignment = Alignment.CenterStart) {
        Row(Modifier.seen(), horizontalArrangement = Arrangement.spacedBy(8.dp), verticalAlignment = Alignment.CenterVertically) {
            Avatar(owner.avatarUrl, owner.displayName, Modifier.size(24.dp))
            Text(Words.firstName(owner.displayName), style = Theme.callout.copy(fontWeight = FontWeight.SemiBold))
        }
    }
    Text("· ${SharedShelves.facts(shelf)}", color = Theme.colors.inkMuted, style = Theme.callout)
}

/** A book you suggested that they haven't answered. */
@Composable
private fun Waits(its: SharedShelf.Suggested, first: String, free: Boolean, takeBack: () -> Unit) = Ending({ TextButton("Take back", takeBack, Modifier.semantics { contentDescription = "Take back ${its.book.title}" }, enabled = free, style = Theme.footnote.copy(fontWeight = FontWeight.Medium)) }) { modifier ->
    Text(
        buildAnnotatedString {
            append("You suggested ")
            withStyle(SpanStyle(Theme.colors.ink, fontWeight = FontWeight.Medium)) { append(its.book.title) }
            append(". $first hasn't answered yet.")
        },
        modifier, color = Theme.colors.inkMuted, style = Theme.footnote,
    )
}

@Composable
private fun Books(shelf: SharedShelf, pickers: Pickers, covers: Boolean, doors: PeopleDoors) = TitledCard("The books", end = { Text("${Words.possessive(Words.firstName(shelf.owner.displayName))} order", color = Theme.colors.inkMuted, style = Theme.footnote) }) {
    val yours by pickers.shelf.books.collectAsStateWithLifecycle()
    var all by rememberSaveable { mutableStateOf(false) }
    var problem by remember { mutableStateOf<String?>(null) }
    val moves = missingMoves(pickers.adding, doors.book) { problem = it }
    val shown = (if (all) shelf.books else shelf.books.take(SharedShelves.SHOWN)).withIndex().toList()
    if (shelf.books.isEmpty()) Hint("No books on this shelf yet.")
    else Column {
        Lines(shown, { it.value.book.id }) { (at, entry) -> TheirBook(entry, if (shelf.numbered) at + 1 else null, yours, covers, moves) { doors.book(entry.book.id) } }
        if (shelf.books.size > SharedShelves.SHOWN) {
            RowDivider()
            CardAction(if (all) "Show fewer" else "Show all ${Words.formatCount(shelf.books.size)}", Modifier.fillMaxWidth()) { all = !all }
        }
    }
    problem?.let { Problem(it) { problem = null } }
}

/** Yours can be held for what a copy of yours can do, and another for where it could go. */
@Composable
private fun TheirBook(entry: SharedShelf.Entry, number: Int?, yours: List<ShelfRow>?, covers: Boolean, moves: CatalogMoves, open: () -> Unit) {
    val found = remember(entry.book) { entry.book.found }
    val row = @Composable { hold: Hold? ->
        ShelfBookRow(entry, number, covers, open, hold = hold) {
            val busy = found.key in moves.busy
            entry.mine?.let { ShelfMark(it) } ?: SmallPill(if (busy) "Adding…" else "+ Add", { moves.add(found, "want_to_read") }, says = "Add ${entry.book.title} to Want to read", enabled = !busy)
        }
    }
    val copy = yours?.copyOf(entry.book)
    if (yours == null) row(null)
    else if (copy != null) Held(copy, content = row)
    else addingChoices(found, moves).let { ways -> HeldFor({ ways }, content = row) }
}
