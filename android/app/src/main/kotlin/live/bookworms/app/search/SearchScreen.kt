package live.bookworms.app.search

import androidx.compose.foundation.clickable
import androidx.compose.foundation.horizontalScroll
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.FlowRow
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.calculateEndPadding
import androidx.compose.foundation.layout.calculateStartPadding
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.imePadding
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.selection.selectableGroup
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.foundation.text.input.clearText
import androidx.compose.foundation.text.input.rememberTextFieldState
import androidx.compose.foundation.text.input.setTextAndPlaceCursorAtEnd
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.Icon
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateListOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.saveable.listSaver
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.runtime.snapshotFlow
import androidx.compose.runtime.toMutableStateList
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.focus.FocusRequester
import androidx.compose.ui.focus.focusRequester
import androidx.compose.ui.input.key.type
import androidx.compose.ui.layout.layout
import androidx.compose.ui.platform.LocalFocusManager
import androidx.compose.ui.platform.LocalLayoutDirection
import androidx.compose.ui.platform.LocalSoftwareKeyboardController
import androidx.compose.ui.platform.LocalWindowInfo
import androidx.compose.ui.res.painterResource
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.input.ImeAction
import androidx.compose.ui.unit.Constraints
import androidx.compose.ui.unit.dp
import androidx.lifecycle.Lifecycle
import androidx.lifecycle.compose.LocalLifecycleOwner
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import androidx.lifecycle.repeatOnLifecycle
import kotlinx.coroutines.flow.map
import kotlinx.coroutines.launch
import live.bookworms.app.R
import live.bookworms.app.data.ShelfRow
import live.bookworms.app.design.ActionRow
import live.bookworms.app.design.CardAction
import live.bookworms.app.design.GlassField
import live.bookworms.app.design.GlassPanel
import live.bookworms.app.design.Hint
import live.bookworms.app.design.Lines
import live.bookworms.app.design.OpenRow
import live.bookworms.app.design.PickChip
import live.bookworms.app.design.Problem
import live.bookworms.app.design.RowDivider
import live.bookworms.app.design.SmallPill
import live.bookworms.app.design.TextIcon
import live.bookworms.app.design.Theme
import live.bookworms.app.design.TitledCard
import live.bookworms.app.design.Waiting
import live.bookworms.app.library.AddByHand
import live.bookworms.app.library.Adding
import live.bookworms.app.library.Notes
import live.bookworms.app.library.Outcome
import live.bookworms.app.library.ShelfModel
import live.bookworms.app.library.key
import live.bookworms.app.shell.LocalPageRoom
import live.bookworms.app.shell.PageTitle
import live.bookworms.app.shell.Tab.Library
import live.bookworms.app.shell.Tab.Search
import live.bookworms.rules.Author
import live.bookworms.rules.AuthorSearch
import live.bookworms.rules.ComicIssue
import live.bookworms.rules.ComicSeries
import live.bookworms.rules.Comics
import live.bookworms.rules.SearchMatch
import live.bookworms.rules.SearchPlace
import live.bookworms.rules.Words

/** Where a result leads. */
class SearchDoors(
    val book: (bookId: String) -> Unit,
    val author: (Author) -> Unit,
    val series: (ComicSeries) -> Unit,
    val issue: (ComicIssue) -> Unit,
    val place: (SearchPlace) -> Unit,
)

/** A kind of thing shows so many in All, before "More" leads to the rest. */
private const val LIBRARY_IN_ALL = 4
private const val BOOKS_IN_ALL = 5
private const val OTHERS_IN_ALL = 3
private const val ALONE = 12

/**
 * One box for everything (SearchView on the iPhone). Your own books and their authors show as you
 * type; books, authors and comics from the catalogs come after. A tap on the open tab brings the
 * page [toTop], and from there the box is ready to type. [ready] when the Library asked for a book
 * to add, and [began] once that's taken.
 */
@Composable
fun SearchScreen(model: SearchModel, shelf: ShelfModel, adding: Adding, notes: Notes, doors: SearchDoors, toTop: Int = 0, ready: Boolean = false, began: () -> Unit = {}) {
    val text = rememberTextFieldState()
    var scope by rememberSaveable { mutableStateOf(SearchScope.All) }
    var byHand by rememberSaveable { mutableStateOf<String?>(null) }
    var problem by rememberSaveable { mutableStateOf<String?>(null) }
    val found by model.found.collectAsStateWithLifecycle()
    val recent by model.recent.collectAsStateWithLifecycle()
    val books by shelf.books.collectAsStateWithLifecycle()
    val busy by adding.busy.collectAsStateWithLifecycle()
    val known by adding.known.collectAsStateWithLifecycle()
    val added = rememberSaveable(saver = listSaver({ it.toList() }, { it.toMutableStateList() })) { mutableStateListOf<String>() }
    val page = rememberScrollState()
    val focus = remember { FocusRequester() }
    val keys = LocalSoftwareKeyboardController.current
    val away = LocalFocusManager.current
    val work = rememberCoroutineScope()

    // Your own books are searched here.
    val life = LocalLifecycleOwner.current
    LaunchedEffect(shelf, life) { life.repeatOnLifecycle(Lifecycle.State.RESUMED) { shelf.load() } }
    LaunchedEffect(model) { snapshotFlow { text.text.toString() to scope }.collect { (words, where) -> model.look(words, where) } }
    // Results for other words, or of another kind, start at their top.
    var atTopFor by rememberSaveable { mutableStateOf("") }
    LaunchedEffect(text.text.toString(), scope) {
        val now = "$scope ${text.text}"
        if (now == atTopFor) return@LaunchedEffect // You're back from one of them.
        atTopFor = now
        page.scrollTo(0)
    }
    LaunchedEffect(page.isScrollInProgress) { if (page.isScrollInProgress) away.clearFocus() }
    val seen = remember { intArrayOf(toTop) }
    LaunchedEffect(toTop) {
        if (toTop == seen[0]) return@LaunchedEffect
        seen[0] = toTop
        if (page.value == 0) focus.requestFocus() else page.animateScrollTo(0)
    }
    LaunchedEffect(ready) {
        if (!ready) return@LaunchedEffect
        text.clearText()
        scope = SearchScope.Books
        focus.requestFocus()
        began()
    }

    val typed = text.text.trim().toString()
    fun leave(open: () -> Unit) {
        model.remember(typed)
        away.clearFocus()
        open()
    }

    val moves = CatalogMoves(
        added.toSet(), busy, copy = { book -> (book.bookId ?: known[book.key])?.let { id -> books?.find { it.bookId == id } } },
        open = { book ->
            work.launch { adding.open(book) { problem = it }?.let { id -> leave { doors.book(id) } } }
        },
        add = { book, status ->
            work.launch {
                when (val outcome = adding.add(book, status)) {
                    is Outcome.Failed -> problem = outcome.words
                    Outcome.Saved -> if (book.key !in added) {
                        added += book.key
                        model.remember(typed)
                    }
                    Outcome.Busy -> {}
                }
            }
        },
    )

    val room = LocalPageRoom.current
    val direction = LocalLayoutDirection.current
    val start = room.calculateStartPadding(direction)
    val end = room.calculateEndPadding(direction)
    Column(Modifier.fillMaxSize().padding(top = room.calculateTopPadding() + 12.dp).imePadding(), horizontalAlignment = Alignment.CenterHorizontally) {
        Column(Modifier.widthIn(max = COLUMN + start + end).fillMaxWidth().padding(bottom = 8.dp), verticalArrangement = Arrangement.spacedBy(10.dp)) {
            // On a phone on its side the results need the room.
            if (LocalWindowInfo.current.containerDpSize.height >= 480.dp) PageTitle("Search", Modifier.padding(start = start, end = end))
            GlassField(
                text, "Books, authors, comics", Modifier.focusRequester(focus), name = "Search",
                keyboard = KeyboardOptions(autoCorrectEnabled = false, imeAction = ImeAction.Search),
                onSubmit = {
                    model.remember(typed)
                    model.again()
                    keys?.hide()
                },
                start = { TextIcon(R.drawable.tab_search, 22.dp, Theme.colors.inkMuted, Modifier.padding(end = 2.dp)) },
                end = {
                    if (text.text.isNotEmpty()) {
                        ClearButton {
                            text.clearText()
                            focus.requestFocus()
                        }
                    }
                },
                around = Modifier.padding(start = start, end = end),
            )
            Row(Modifier.fillMaxWidth().horizontalScroll(rememberScrollState()).padding(start = start, end = end).semantics { contentDescription = "What to search" }.selectableGroup(), horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                for (one in SearchScope.entries) PickChip(one.name, one == scope, { scope = one })
            }
        }
        Column(
            Modifier.weight(1f).fillMaxWidth().verticalScroll(page).padding(start = start, end = end, top = 8.dp, bottom = room.calculateBottomPadding() + 24.dp),
            verticalArrangement = Arrangement.spacedBy(16.dp), horizontalAlignment = Alignment.CenterHorizontally,
        ) {
            Column(Modifier.widthIn(max = COLUMN).fillMaxWidth(), verticalArrangement = Arrangement.spacedBy(16.dp)) {
                val hand = { byHand = typed }
                if (typed.length < SearchMatch.MIN_QUERY) {
                    BeforeTyping(scope, recent, model::forgetRecent, { text.setTextAndPlaceCursorAtEnd(it) }, hand)
                } else {
                    Results(typed, scope, { scope = it }, found, books.orEmpty(), moves, doors, ::leave, hand)
                }
            }
        }
    }
    byHand?.let { AddByHand(it, adding, notes) { byHand = null } }
    problem?.let { Problem(it) { problem = null } }
}

/** How wide the results get. */
private val COLUMN = 720.dp

@Composable
private fun ClearButton(clear: () -> Unit) = Box(
    // It reaches over the well's edge, so the well stays as high as any other.
    Modifier.layout { part, _ ->
        val placed = part.measure(Constraints.fixed(48.dp.roundToPx(), 48.dp.roundToPx()))
        layout(28.dp.roundToPx(), 24.dp.roundToPx()) { placed.place(-10.dp.roundToPx(), -12.dp.roundToPx()) }
    }.clip(CircleShape).clickable(role = Role.Button, onClick = clear).semantics { contentDescription = "Clear the search" },
    contentAlignment = Alignment.Center,
) { Icon(painterResource(R.drawable.close), null, Modifier.size(20.dp), tint = Theme.colors.inkMuted) }

@Composable
private fun BeforeTyping(scope: SearchScope, recent: List<String>, forget: () -> Unit, pick: (String) -> Unit, byHand: () -> Unit) = when (scope) {
    SearchScope.Books -> {
        Hint("Search by title, author or ISBN. Tap a book to see its page before you add it.")
        ByHand(byHand)
    }
    SearchScope.Authors -> Hint("Search authors by name. Tap one to see their books, yours first.")
    SearchScope.Comics -> Hint("Search comics by series, or series and issue: Saga, Saga 12, Batman 2016.")
    SearchScope.All -> if (recent.isEmpty()) {
        Hint("Find books, authors and comics, and your own books.")
    } else {
        TitledCard("Recent", end = { CardAction("Clear", onClick = forget) }) {
            FlowRow(horizontalArrangement = Arrangement.spacedBy(8.dp), verticalArrangement = Arrangement.spacedBy(10.dp)) {
                for (words in recent) SmallPill(words, { pick(words) }, says = "Search for $words again")
            }
        }
    }
}

@Composable
private fun ByHand(open: () -> Unit) = CardAction("Can't find it? Add it by hand", onClick = open)

@Composable
private fun Results(
    typed: String, scope: SearchScope, go: (SearchScope) -> Unit, now: FoundNow, books: List<ShelfRow>,
    moves: CatalogMoves, doors: SearchDoors, leave: (() -> Unit) -> Unit, byHand: () -> Unit,
) {
    val all = scope == SearchScope.All
    // The words just typed may not have reached the catalogs' side yet.
    val found = if (now.query == typed) now else FoundNow(typed, now.books, Looking.Loading, authorsAre = Looking.Loading, comicsAre = Looking.Loading)
    val mine = remember(typed, books) { SearchMatch.library(typed, books, limit = 100) { SearchMatch.Item(it.book.title, it.book.authors, it.book.seriesName) } }
    val shown = if (all) mine.take(LIBRARY_IN_ALL) else mine
    val fresh = remember(found.books, shown) { SearchMatch.withoutShown(found.books, shown.map { SearchMatch.bookKey(it.book.title, it.book.authors.firstOrNull()) }.toSet()) }
    val authors = remember(typed, books, found.authors) { AuthorSearch.merge(AuthorSearch.inLibrary(typed, books) { it.book.authors }, found.authors, ALONE) }
    val places = SearchMatch.places(typed)

    if ((all || scope == SearchScope.Books) && mine.isNotEmpty()) {
        TitledCard("In your library", end = { Text(Words.formatCount(mine.size), color = Theme.colors.inkMuted, style = Theme.callout) }) {
            Lines(shown, { it.id }) { row -> LibraryLine(row) { leave { doors.book(row.bookId) } } }
            if (mine.size > shown.size) CardAction("See all ${mine.size}") { go(SearchScope.Books) }
        }
    }
    if (all || scope == SearchScope.Authors) Authors(typed, all, authors, found.authorsAre, go) { leave { doors.author(it) } }
    // In All there's no card with nothing in it, nor when all that was found is listed above.
    if ((all || scope == SearchScope.Books) && !(found.booksAre == Looking.Done && fresh.isEmpty() && (all || found.books.isNotEmpty()))) {
        TitledCard("Books") {
            val some = fresh.take(if (all) BOOKS_IN_ALL else ALONE)
            if (some.isEmpty()) {
                when (found.booksAre) {
                    Looking.Failed -> {}
                    Looking.Done -> Hint("No books match. Try fewer words.")
                    else -> Waiting("Looking for books")
                }
            } else {
                Lines(some, { it.key }) { CatalogLine(it, moves) }
                if (all && fresh.size > some.size) CardAction("More books") { go(SearchScope.Books) }
                GoogleCredit(some)
            }
            if (found.booksAre == Looking.Failed) Hint("Book search isn't responding. Try again in a moment.")
            if (found.booksAre == Looking.Done || found.booksAre == Looking.Failed) ByHand(byHand)
        }
    }
    if (all || scope == SearchScope.Comics) FoundComics(typed, all, found, go, { leave { doors.series(it) } }) { leave { doors.issue(it) } }
    if (all && places.isNotEmpty()) {
        TitledCard("Go to") { Lines(places, { it }) { ActionRow(it.icon, it.title) { leave { doors.place(it) } } } }
    }
    val nothing = mine.isEmpty() && authors.isEmpty() && found.booksAre == Looking.Done && fresh.isEmpty() && found.series.isEmpty() &&
        found.authorsAre != Looking.Failed && found.comicsAre != Looking.Failed && places.isEmpty()
    if (all && nothing) {
        if (found.authorsAre == Looking.Loading || found.comicsAre == Looking.Loading) {
            Waiting("Still looking")
        } else {
            Hint("Nothing matches “$typed”. Try fewer words, or add a book by hand.")
            GlassPanel(Modifier.fillMaxWidth(), padding = 12.dp) { ByHand(byHand) }
        }
    }
}

@Composable
private fun Authors(typed: String, all: Boolean, authors: List<Author>, are: Looking, go: (SearchScope) -> Unit, open: (Author) -> Unit) {
    if (authors.isNotEmpty()) {
        TitledCard("Authors") {
            val some = if (all) authors.take(OTHERS_IN_ALL) else authors
            Lines(some, { AuthorSearch.key(it.name) }) { AuthorLine(it) { open(it) } }
            if (authors.size > some.size) CardAction("More authors") { go(SearchScope.Authors) }
        }
    }
    when {
        all -> if (are == Looking.Failed && authors.isEmpty()) AskThere("Search authors for “$typed”") { go(SearchScope.Authors) }
        are == Looking.Failed -> Hint("Author search isn't responding. Try again in a moment.")
        authors.isNotEmpty() -> {}
        typed.length < SearchMatch.MIN_LOOKUP -> Hint("Type one more letter to look for authors.")
        are == Looking.Done -> Hint("No authors match. Try their last name.")
        else -> Waiting("Looking for authors")
    }
}

/** In All, nothing shows before the comic database has answered: it's slow, and most searches aren't for comics. */
@Composable
private fun FoundComics(typed: String, all: Boolean, found: FoundNow, go: (SearchScope) -> Unit, openSeries: (ComicSeries) -> Unit, openIssue: (ComicIssue) -> Unit) {
    val issues = if (all) emptyList() else found.issues
    val series = if (all) found.series.take(OTHERS_IN_ALL) else found.series
    if (issues.isNotEmpty() || series.isNotEmpty()) {
        TitledCard("Comics") {
            if (issues.isNotEmpty()) Lines(issues, { it.metronId }) { IssueLine(it) { openIssue(it) } }
            if (issues.isNotEmpty() && series.isNotEmpty()) RowDivider()
            Lines(series, { it.metronSeriesId }) { SeriesLine(it) { openSeries(it) } }
            if (found.series.size > series.size) CardAction("More comics") { go(SearchScope.Comics) }
        }
    }
    if (all) {
        if (found.comicsAre == Looking.Failed) AskThere("Search comics for “$typed”") { go(SearchScope.Comics) }
        return
    }
    if (issues.isEmpty() && series.isEmpty()) {
        when (found.comicsAre) {
            Looking.Failed -> Hint(found.comicsWhy ?: "Comic search isn't responding.")
            Looking.Done -> Hint("No series found. Try the series name alone, or look for collected editions under Books.")
            else -> Waiting("Looking for comics")
        }
    }
    Text("Comic details from Metron, the open comic database.", color = Theme.colors.inkMuted, style = Theme.footnote)
}

/** What didn't answer in All is asked again in its own scope. */
@Composable
private fun AskThere(words: String, go: () -> Unit) = GlassPanel(Modifier.fillMaxWidth(), padding = 12.dp) { OpenRow(words, emptyList(), go) }
