package live.bookworms.app.library

import androidx.compose.foundation.ScrollState
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.ColumnScope
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.foundation.text.input.TextFieldState
import androidx.compose.foundation.text.input.rememberTextFieldState
import androidx.compose.foundation.text.input.setTextAndPlaceCursorAtEnd
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.MutableState
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.saveable.rememberSaveableStateHolder
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.input.ImeAction
import androidx.compose.ui.text.input.KeyboardCapitalization
import androidx.compose.ui.unit.dp
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import androidx.lifecycle.viewmodel.compose.viewModel
import live.bookworms.app.data.Backend
import live.bookworms.app.design.AppSheet
import live.bookworms.app.design.Chevron
import live.bookworms.app.design.EmptyNote
import live.bookworms.app.design.Fold
import live.bookworms.app.design.GlassField
import live.bookworms.app.design.GlassPanel
import live.bookworms.app.design.Hint
import live.bookworms.app.design.Lines
import live.bookworms.app.design.OpenRow
import live.bookworms.app.design.PillButton
import live.bookworms.app.design.PillKind
import live.bookworms.app.design.Saving
import live.bookworms.app.design.Segments
import live.bookworms.app.design.SmallPill
import live.bookworms.app.design.Theme
import live.bookworms.app.design.TitledCard
import live.bookworms.app.design.Waiting
import live.bookworms.app.design.keptAsText
import live.bookworms.app.friends.latest
import live.bookworms.app.search.Cover
import live.bookworms.app.search.FoundComics
import live.bookworms.app.search.GoogleCredit
import live.bookworms.app.search.IssueLine
import live.bookworms.app.search.Looking
import live.bookworms.app.search.Picked
import live.bookworms.app.search.SearchModel
import live.bookworms.app.search.SearchScope
import live.bookworms.app.search.SeriesModel
import live.bookworms.app.search.authors
import live.bookworms.app.search.facts
import live.bookworms.app.search.fresh
import live.bookworms.app.usage.CountEmpty
import live.bookworms.app.usage.CountSheet
import live.bookworms.rules.ComicSeries
import live.bookworms.rules.Comics
import live.bookworms.rules.FoundBook
import live.bookworms.rules.OwnShelves
import live.bookworms.rules.Screen
import live.bookworms.rules.SearchKind
import live.bookworms.rules.SearchMatch

/** What a book is picked with. [finder] is the sheet's own, so Search doesn't bring up what was looked for in it. */
internal class Pickers(val shelf: ShelfModel, val finder: SearchModel, val adding: Adding, val backend: Backend)

/**
 * Finds one book and says where it goes (BookSearchSheet on the iPhone): one of yours, any other, an
 * issue of a comic, or one typed in. Then the [step] about the picked one, with an arrow back to what was
 * found. The sheet goes once [saving] did what it's for, and what that failed at later is [tell]'s to say.
 * [first] comes before anything is typed about a book, and something [unsaved] in the step is asked about.
 */
@Composable
internal fun PickBookSheet(title: String, name: String, pickers: Pickers, saving: Saving, tell: (String) -> Unit, close: () -> Unit, first: (@Composable () -> Unit)? = null, unsaved: Boolean = false, step: @Composable ColumnScope.(Picked) -> Unit) {
    CountSheet(Screen.FindABook)
    var picked by rememberSaveable(stateSaver = keptAsText<Picked?>()) { mutableStateOf(null) }
    var series by rememberSaveable(stateSaver = keptAsText<ComicSeries?>()) { mutableStateOf(null) }
    var comics by rememberSaveable { mutableStateOf(false) }
    val text = rememberTextFieldState()
    val hand = rememberHand()
    val lists = rememberSaveableStateHolder()
    val (one, run) = picked to series
    val scroll = if (one != null) scrollOf(one) else if (run != null) scrollOf(run) else rememberSaveable(saver = ScrollState.Saver) { ScrollState(0) }
    AppSheet(
        title,
        close = {
            saving.left(tell)
            close()
        },
        unsaved = hand.unsaved || unsaved, done = saving.done(hand.unsaved || unsaved), scroll = scroll, full = true,
        back = if (one == null && run == null) null else ({ if (saving.busy) Unit else if (one != null) picked = null else series = null }),
    ) {
        when {
            one != null -> step(one)
            run != null -> IssuesOf(run, pickers.backend) { picked = it }
            // Its boxes are as they were when you come back from a step, and the keyboard stays away.
            else -> lists.SaveableStateProvider("found") {
                Column(verticalArrangement = Arrangement.spacedBy(24.dp)) {
                    Segments("What to look for", listOf(false, true), comics, { if (it) "Comics" else "Books" }) { comics = it }
                    if (comics) FinderField(text, "Series, or series and issue (Saga 12)", "Search for a comic", pickers.finder, scroll, SearchScope.Comics)
                    else FinderField(text, "Title, author or ISBN", name, pickers.finder, scroll)
                    if (first != null && !comics && text.text.isBlank()) first()
                    Found(text.text.trim().toString(), comics, pickers, { picked = it }) { series = it }
                    if (!comics) ByHand(hand, text.text.trim().toString()) { picked = Picked.Book(it) }
                }
            }
        }
    }
}

/** At the top for each [step]. */
@Composable
private fun scrollOf(step: Any): ScrollState = rememberSaveable(step, saver = ScrollState.Saver) { ScrollState(0) }

/** Yours that fit [typed], or all of them before you type, and then what the catalogs have. */
@Composable
private fun Found(typed: String, comics: Boolean, pickers: Pickers, pick: (Picked) -> Unit, open: (ComicSeries) -> Unit) {
    val all by pickers.shelf.books.collectAsStateWithLifecycle()
    val known by pickers.adding.known.collectAsStateWithLifecycle()
    val found by pickers.finder.found.collectAsStateWithLifecycle()
    var asking by remember { mutableStateOf(pickers.shelf.books.value == null) }
    LaunchedEffect(Unit) {
        if (asking) pickers.shelf.refresh()
        asking = false
    }
    val rows = remember(all, comics) { all.orEmpty().filter { (it.book.comicKind != null) == comics }.latest() }
    val yours = remember(typed, rows) { OwnShelves.picks(typed, rows, emptySet(), emptySet(), { it.id }) { SearchMatch.Item(it.book.title, it.book.authors, it.ownSeriesName ?: it.book.seriesName) } }
    val searching = typed.length >= SearchMatch.MIN_QUERY
    val now = found.to(typed)
    CountEmpty(SearchKind.Book, !comics && searching && now.booksAre == Looking.Done && now.books.isEmpty())
    CountEmpty(SearchKind.Comic, comics && searching && now.comicsAre == Looking.Done && now.comics.isEmpty() && now.issues.isEmpty())
    val others = if (searching && !comics) remember(now.books, yours, known) { fresh(now.books, yours, known).take(NEW_BOOKS) } else emptyList()

    if (yours.isNotEmpty()) TitledCard("In your library") {
        Lines(yours, { it.id }) { row ->
            OpenRow(row.book.title, listOfNotNull(row.book.authors.joinToString(), SearchMatch.statusLabel(row.status)), {
                pick(Picked.Book(FoundBook(row.book.title, authors = row.book.authors, coverUrl = row.coverUrl, publishedYear = row.book.publishedYear, pageCount = row.book.pageCount, shelf = row.status, bookId = row.bookId)))
            }) { Cover(row.book.title, row.book.authors, row.coverUrl) }
        }
    }
    if (others.isNotEmpty()) TitledCard(if (yours.isEmpty()) "Books" else "More books") {
        Lines(others, { it.key }) { book -> OpenRow(book.title, book.facts, { pick(Picked.Book(book)) }, strong = book.knownLabel) { Cover(book.title, book.authors, book.coverUrl) } }
        GoogleCredit(others)
    }
    when {
        searching && comics -> FoundComics(now, open) { pick(Picked.Issue(it)) }
        searching -> FinderSays(now, others.isNotEmpty(), yours.isNotEmpty() || others.isNotEmpty())
        yours.isEmpty() -> if (asking) Waiting("Loading your books") else Hint(if (comics) "Type a series to find its issues." else "Type a title or an author to find a book.")
    }
}

/** A comic's run, one of whose issues is to be picked. */
@Composable
private fun IssuesOf(series: ComicSeries, backend: Backend, pick: (Picked) -> Unit) {
    val model = viewModel(key = "issues of ${series.metronSeriesId}") { SeriesModel(backend, series) }
    val now by model.state.collectAsStateWithLifecycle()
    val issues = now.issues.orEmpty()
    Column(verticalArrangement = Arrangement.spacedBy(4.dp)) {
        Text(series.name, Modifier.semantics { heading() }, style = Theme.display(22, most = 1.5f))
        Hint(Comics.seriesLine(series))
    }
    if (issues.isNotEmpty()) GlassPanel(Modifier.fillMaxWidth()) { Lines(issues, { it.metronId }) { issue -> now.inTrades[issue.metronId].let { trade -> IssueLine(issue, trade) { pick(Picked.Issue(issue, trade)) } } } }
    when {
        now.loading -> Waiting("Loading issues")
        now.failed != null && issues.isEmpty() -> EmptyNote("No issues to show", now.failed.orEmpty()) { SmallPill("Try again", { model.load() }) }
        issues.isEmpty() -> EmptyNote("No issues yet", "Metron has no issues of this series.")
        now.hasMore -> Column(verticalArrangement = Arrangement.spacedBy(10.dp)) {
            now.failed?.let { Text(it, color = Theme.colors.danger, style = Theme.callout) }
            PillButton("More issues", model::more, kind = PillKind.Secondary)
        }
    }
    Text("Comic details from Metron, the open comic database.", color = Theme.colors.inkMuted, style = Theme.footnote)
}

/** What's typed about a book no search finds. Its title is at first what you [looked] for. */
private class Hand(val title: TextFieldState, val author: TextFieldState, open: MutableState<Boolean>, looked: MutableState<String>) {
    var open by open
    var looked by looked
    val unsaved get() = title.text.toString() != looked || author.text.isNotEmpty()
}

@Composable
private fun rememberHand(): Hand {
    val (title, author) = rememberTextFieldState() to rememberTextFieldState()
    val (open, looked) = rememberSaveable { mutableStateOf(false) } to rememberSaveable { mutableStateOf("") }
    return remember { Hand(title, author, open, looked) }
}

@Composable
private fun ByHand(hand: Hand, typed: String, use: (FoundBook) -> Unit) = GlassPanel(Modifier.fillMaxWidth(), padding = 12.dp) {
    Column(Modifier.padding(horizontal = 4.dp), verticalArrangement = Arrangement.spacedBy(12.dp)) {
        Fold(hand.open, {
            hand.open = !hand.open
            if (hand.open && !hand.unsaved) {
                hand.looked = typed
                hand.title.setTextAndPlaceCursorAtEnd(typed)
            }
        }, Modifier.fillMaxWidth()) {
            Row(horizontalArrangement = Arrangement.spacedBy(12.dp), verticalAlignment = Alignment.CenterVertically) {
                Text("Can't find it? Add it by hand", Modifier.weight(1f), color = Theme.colors.accent, style = Theme.callout.copy(fontWeight = FontWeight.SemiBold))
                Chevron(hand.open)
            }
        }
        if (hand.open) {
            GlassField(hand.title, "Title", keyboard = KeyboardOptions(KeyboardCapitalization.Words, imeAction = ImeAction.Next))
            GlassField(hand.author, "Author", keyboard = KeyboardOptions(KeyboardCapitalization.Words, imeAction = ImeAction.Done))
            PillButton("Use this book", { use(FoundBook(hand.title.text.trim().toString(), authors = listOf(hand.author.text.trim().toString()).filter { it.isNotEmpty() })) }, kind = PillKind.Secondary, enabled = hand.title.text.isNotBlank())
        }
    }
}
