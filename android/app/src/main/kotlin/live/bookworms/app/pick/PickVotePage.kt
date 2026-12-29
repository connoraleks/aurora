package live.bookworms.app.pick

import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.FlowRow
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.RowScope
import androidx.compose.foundation.layout.aspectRatio
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.text.selection.SelectionContainer
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.key
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.alpha
import androidx.compose.ui.draw.drawBehind
import androidx.compose.ui.geometry.CornerRadius
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.PathEffect
import androidx.compose.ui.graphics.drawscope.Stroke
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.semantics.LiveRegionMode
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.clearAndSetSemantics
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.disabled
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.semantics.liveRegion
import androidx.compose.ui.semantics.onClick
import androidx.compose.ui.semantics.role
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.lifecycle.Lifecycle
import androidx.lifecycle.compose.LocalLifecycleOwner
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import androidx.lifecycle.repeatOnLifecycle
import java.time.Instant
import kotlinx.coroutines.flow.map
import kotlinx.coroutines.flow.mapNotNull
import kotlinx.coroutines.launch
import kotlinx.serialization.json.put
import live.bookworms.app.R
import live.bookworms.app.data.PickVote
import live.bookworms.app.design.BookCover
import live.bookworms.app.design.EmptyNote
import live.bookworms.app.design.FormPart
import live.bookworms.app.design.GlassPanel
import live.bookworms.app.design.Hint
import live.bookworms.app.design.PillButton
import live.bookworms.app.design.Problem
import live.bookworms.app.design.ProgressLine
import live.bookworms.app.design.Question
import live.bookworms.app.design.Saving
import live.bookworms.app.design.Segments
import live.bookworms.app.design.SmallPill
import live.bookworms.app.design.TextIcon
import live.bookworms.app.design.Theme
import live.bookworms.app.design.Waiting
import live.bookworms.app.design.copyWords
import live.bookworms.app.design.rememberSaving
import live.bookworms.app.design.shareWords
import live.bookworms.app.library.LibraryPicker
import live.bookworms.app.library.Outcome
import live.bookworms.app.library.ShelfModel
import live.bookworms.app.shell.SubPage
import live.bookworms.rules.PickVoteBook
import live.bookworms.rules.PickVotes
import live.bookworms.rules.Place
import live.bookworms.rules.WebLinks

/**
 * "Help me pick" (PickVoteSheet on the iPhone): put two to four of your books up, send friends the
 * link, and see how it goes. They vote on the website, with or without an account.
 */
@Composable
fun PickVotePage(model: PickVoteModel, shelf: ShelfModel, open: (bookId: String) -> Unit, back: () -> Unit) {
    val state by model.state.collectAsStateWithLifecycle()
    ShownVote(model)
    LaunchedEffect(shelf) { shelf.load() }
    val scope = rememberCoroutineScope()
    val saving = rememberSaving("vote")
    var picked by rememberSaveable { mutableStateOf(emptyList<String>()) }
    var problem by rememberSaveable { mutableStateOf<String?>(null) }
    LaunchedEffect(saving.answer) { (saving.answer as? Outcome.Failed)?.let { problem = it.words } }
    // They're up for the vote now.
    LaunchedEffect(state.open?.code) { if (state.open != null) picked = emptyList() }
    SubPage(back, PickVotes.TITLE, 560.dp, again = { model.load() }) {
        val vote = state.vote
        when {
            state.known -> {
                if (vote != null) Standing(vote, saving, model, open) { problem = it }
                if (state.open == null) {
                    if (vote != null) Text("Ask again", Modifier.padding(top = 8.dp).semantics { heading() }, style = Theme.display(22))
                    Asking(shelf, first = vote == null, picked, { picked = it }, saving.busy) { books, hours -> saving.run { model.start(books, hours) } }
                }
            }
            state.failed -> EmptyNote("Votes aren't available right now", "Check your connection, or try again in a few minutes.") { SmallPill("Try again", { scope.launch { model.load() } }) }
            else -> Waiting("Loading your vote")
        }
    }
    problem?.let { Problem(it) { problem = null } }
}

/** Asks how the vote stands each time what shows it comes up. */
@Composable
private fun ShownVote(model: PickVoteModel) {
    val life = LocalLifecycleOwner.current
    LaunchedEffect(model, life) { life.repeatOnLifecycle(Lifecycle.State.RESUMED) { model.load() } }
}

/** The books to put up, how long friends have, and what the link will show. */
@Composable
private fun Asking(shelf: ShelfModel, first: Boolean, picked: List<String>, pick: (List<String>) -> Unit, busy: Boolean, start: (books: List<String>, hours: Int) -> Unit) = GlassPanel(Modifier.fillMaxWidth()) {
    var hours by rememberSaveable { mutableIntStateOf(PickVotes.DEFAULT_HOURS) }
    var picking by rememberSaveable { mutableStateOf(false) }
    val books by shelf.books.collectAsStateWithLifecycle()
    // One that left your library since isn't up for it anymore.
    val chosen = picked.mapNotNull { id -> books?.find { it.bookId == id } }
    Column(verticalArrangement = Arrangement.spacedBy(18.dp)) {
        if (first) Hint(PickVotes.INVITE)
        val places = (0 until PickVotes.MAX).toList()
        for (row in places.chunked(if (Theme.largeText) 2 else PickVotes.MAX)) {
            Row(horizontalArrangement = Arrangement.spacedBy(12.dp)) {
                for (i in row) {
                    val book = chosen.getOrNull(i)
                    when {
                        book != null -> Place("Remove", "Remove ${book.book.title}", { pick(picked - book.bookId) }, enabled = !busy) { BookCover(book.book.title, book.book.authors.firstOrNull(), book.coverUrl, Modifier.fillMaxWidth()) }
                        i == chosen.size -> Place("Add", "Add a book", { picking = true }, Theme.colors.accent, !busy) { EmptyPlace { TextIcon(R.drawable.plus, 24.dp, Theme.colors.accent) } }
                        else -> Box(Modifier.weight(1f).alpha(if (i < PickVotes.MIN) 1f else 0.5f).clearAndSetSemantics {}) { EmptyPlace() }
                    }
                }
            }
        }
        FormPart {
            Text("How long friends have", style = Theme.callout.copy(fontWeight = FontWeight.SemiBold))
            Segments("How long friends have", PickVotes.LENGTHS, PickVotes.LENGTHS.first { it.first == hours }, { it.second }) { hours = it.first }
        }
        val enough = chosen.size >= PickVotes.MIN
        PillButton(if (enough) "Get the link" else "Pick at least ${PickVotes.MIN} books", { start(chosen.map { it.bookId }, hours) }, Modifier.fillMaxWidth(), enabled = enough, working = busy)
        Hint(PickVotes.NOTE)
    }
    if (picking) LibraryPicker("Pick a book", shelf, except = picked.toSet(), { pick((chosen.map { it.bookId } + it.bookId).take(PickVotes.MAX)) }) { picking = false }
}

/** One of the four places, with what a tap does under it. */
@Composable
private fun RowScope.Place(does: String, says: String, onClick: () -> Unit, ink: Color = Theme.colors.inkMuted, enabled: Boolean = true, content: @Composable () -> Unit) = Column(
    Modifier.weight(1f).clickable(enabled = enabled, role = Role.Button, onClick = onClick).clearAndSetSemantics {
        contentDescription = says
        role = Role.Button
        if (!enabled) disabled()
        this.onClick { onClick(); true }
    },
    horizontalAlignment = Alignment.CenterHorizontally, verticalArrangement = Arrangement.spacedBy(6.dp),
) {
    content()
    Text(does, Modifier.padding(bottom = 4.dp), color = ink, maxLines = 1, style = Theme.footnote.copy(fontWeight = FontWeight.Medium))
}

@Composable
private fun EmptyPlace(content: @Composable () -> Unit = {}) {
    val line = Theme.colors.lineStrong
    Box(
        Modifier.fillMaxWidth().aspectRatio(2f / 3).drawBehind {
            val wide = 1.5.dp.toPx()
            drawRoundRect(line, Offset(wide / 2, wide / 2), Size(size.width - wide, size.height - wide), CornerRadius(6.dp.toPx()), Stroke(wide, pathEffect = PathEffect.dashPathEffect(floatArrayOf(5.dp.toPx(), 4.dp.toPx()))))
        },
        contentAlignment = Alignment.Center,
    ) { content() }
}

/** How a vote stands or went, its link, and the ways to end it. */
@Composable
private fun Standing(vote: PickVote, saving: Saving, model: PickVoteModel, open: (String) -> Unit, say: (String) -> Unit) = GlassPanel(Modifier.fillMaxWidth()) {
    val context = LocalContext.current
    var copied by remember(vote.code) { mutableStateOf(false) }
    var ending by rememberSaveable { mutableStateOf(false) }
    var deleting by rememberSaveable { mutableStateOf(false) }
    Column(verticalArrangement = Arrangement.spacedBy(16.dp)) {
        Column(verticalArrangement = Arrangement.spacedBy(4.dp)) {
            Text(if (vote.closed) "Your last vote" else "Your vote is open", Modifier.semantics { heading() }, style = Theme.display(22))
            Hint(vote.timeLeft())
        }
        Text(PickVotes.result(vote.books, vote.closed), Modifier.semantics { liveRegion = LiveRegionMode.Polite }, style = Theme.callout.copy(fontWeight = FontWeight.Medium))
        for (book in vote.books) key(book.id) { Votes(book, vote.total) { open(book.id) } }
        if (!vote.closed) {
            SelectionContainer { Hint("Send friends the link: ${PickVotes.address(vote.code)}") }
            PillButton("Share the link", { if (!context.shareWords("${PickVotes.heading(vote.name)} ${WebLinks.pickVote(vote.code)}")) say("There's no app here to share it with.") }, Modifier.fillMaxWidth())
        }
        FlowRow(horizontalArrangement = Arrangement.spacedBy(10.dp), verticalArrangement = Arrangement.spacedBy(16.dp)) {
            if (!vote.closed) {
                SmallPill(if (copied) "Copied" else "Copy link", {
                    context.copyWords(WebLinks.pickVote(vote.code))
                    copied = true
                }, Modifier.semantics { liveRegion = LiveRegionMode.Polite })
                SmallPill("End it now", { ending = true }, enabled = !saving.busy)
            }
            SmallPill("Delete", { deleting = true }, says = "Delete this vote", enabled = !saving.busy)
        }
    }
    if (ending) Question("End the vote now?", "End the vote", { saving.run { model.end(vote.code) } }, "Nobody can vote after that. The link shows how it went.") { ending = false }
    if (deleting) Question("Delete this vote?", "Delete", { saving.run { model.delete(vote.code) } }, "Its votes go with it and the link stops working.") { deleting = false }
}

private fun PickVote.timeLeft(): String = closes?.takeUnless { closed }?.let { PickVotes.timeLeft(it, Instant.now()) } ?: "Voting has closed"

/** A book and its share of the votes. */
@Composable
private fun Votes(book: PickVoteBook, total: Int, open: () -> Unit) {
    val votes = book.votes ?: 0
    Row(
        Modifier.fillMaxWidth().clickable(role = Role.Button, onClickLabel = "Open the book", onClick = open).clearAndSetSemantics {
            contentDescription = "${book.title}, ${PickVotes.votesLabel(votes)} of $total"
            role = Role.Button
            onClick("Open the book") { open(); true }
        },
        horizontalArrangement = Arrangement.spacedBy(14.dp), verticalAlignment = Alignment.CenterVertically,
    ) {
        BookCover(book.title, book.authors?.firstOrNull(), book.coverUrl, Modifier.width(48.dp))
        Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(6.dp)) {
            Text(book.title, maxLines = 2, overflow = TextOverflow.Ellipsis, style = Theme.display(17))
            Text(PickVotes.votesLabel(votes), color = Theme.colors.inkMuted, style = Theme.footnote)
            ProgressLine(if (total > 0) 100.0 * votes / total else 0.0, height = 6.dp)
        }
    }
}

/** On Discover: ask friends what to read next, or how the vote you have open goes. Nothing until it's known that votes work (PickVoteCallout on the iPhone). */
@Composable
fun PickVoteCallout(state: VoteNow, ask: () -> Unit) = GlassPanel(Modifier.fillMaxWidth()) {
    val open = state.open
    Column(verticalArrangement = Arrangement.spacedBy(12.dp)) {
        Column(verticalArrangement = Arrangement.spacedBy(4.dp)) {
            Text(if (open == null) PickVotes.TITLE else "Your vote is open", Modifier.semantics { heading() }, style = Theme.display(20))
            Hint(if (open == null) PickVotes.INVITE else "${PickVotes.votesLabel(open.total)} so far. ${open.timeLeft()}.")
        }
        SmallPill(if (open == null) "Ask friends" else "See the vote", ask, strong = true)
    }
}

/** How the vote stands, asked for whenever this comes up. */
@Composable
fun votes(model: PickVoteModel): VoteNow {
    ShownVote(model)
    return model.state.collectAsStateWithLifecycle().value
}
