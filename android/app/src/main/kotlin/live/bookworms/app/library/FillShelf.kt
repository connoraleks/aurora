package live.bookworms.app.library

import androidx.compose.foundation.ScrollState
import androidx.compose.foundation.interaction.collectIsDraggedAsState
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.foundation.text.input.TextFieldState
import androidx.compose.foundation.text.input.clearText
import androidx.compose.foundation.text.input.rememberTextFieldState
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
import androidx.compose.runtime.toMutableStateList
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.focus.FocusRequester
import androidx.compose.ui.focus.focusRequester
import androidx.compose.ui.platform.LocalSoftwareKeyboardController
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.input.ImeAction
import androidx.compose.ui.unit.dp
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import kotlinx.coroutines.flow.map
import kotlinx.coroutines.launch
import live.bookworms.app.R
import live.bookworms.app.design.AppSheet
import live.bookworms.app.design.ClearButton
import live.bookworms.app.design.GlassField
import live.bookworms.app.design.Hint
import live.bookworms.app.design.Lines
import live.bookworms.app.design.RowWords
import live.bookworms.app.design.SmallPill
import live.bookworms.app.design.TextIcon
import live.bookworms.app.design.Theme
import live.bookworms.app.design.TitledCard
import live.bookworms.app.design.Waiting
import live.bookworms.app.search.Cover
import live.bookworms.app.search.FoundNow
import live.bookworms.app.search.GoogleCredit
import live.bookworms.app.search.Looking
import live.bookworms.app.search.SearchModel
import live.bookworms.app.search.SearchScope
import live.bookworms.app.search.authors
import live.bookworms.app.search.facts
import live.bookworms.app.search.fresh
import live.bookworms.app.shell.Tab.Search
import live.bookworms.app.usage.CountEmpty
import live.bookworms.app.usage.CountSheet
import live.bookworms.rules.FoundBook
import live.bookworms.rules.OwnShelves
import live.bookworms.rules.Screen
import live.bookworms.rules.SearchKind
import live.bookworms.rules.SearchMatch

/** So many new books show at once. */
internal const val NEW_BOOKS = 12

/**
 * "Add books" on one of your own shelves (AddToShelfSheet on the iPhone): your books and new ones,
 * each on it with one tap and off with another. New ones come in on Want to read. [finder] is its
 * own, so Search doesn't bring up what was looked for here. The page under it [say]s what failed, for
 * a shelf that's gone takes this with it.
 */
@Composable
internal fun FillShelf(shelfId: String, model: ShelfModel, mine: MyShelves, adding: Adding, finder: SearchModel, say: (String) -> Unit, close: () -> Unit) {
    val all by mine.all.collectAsStateWithLifecycle()
    val shelf = all?.find { it.id == shelfId } ?: return
    CountSheet(Screen.FindABook)
    val books by model.books.collectAsStateWithLifecycle()
    val found by finder.found.collectAsStateWithLifecycle()
    val busy by adding.busy.collectAsStateWithLifecycle()
    val known by adding.known.collectAsStateWithLifecycle()
    // These stay out of the first list. Those you put on now keep their rows.
    val opened = rememberSaveable { ArrayList(shelf.books) }
    /** New books that came in here, by their key. */
    val added = rememberSaveable(saver = listSaver({ it.toList() }, { it.toMutableStateList() })) { mutableStateListOf<String>() }
    val text = rememberTextFieldState()
    val typed = text.text.trim().toString()
    val scope = rememberCoroutineScope()
    val scroll = rememberScrollState()

    fun run(change: suspend () -> Outcome) {
        scope.launch { (change() as? Outcome.Failed)?.let { say(it.words) } }
    }
    fun put(copyId: String, on: Boolean) = run { if (on) mine.put(shelf, listOf(copyId), tell = false) else mine.take(shelf, listOf(copyId), tell = false) }
    fun add(book: FoundBook) = run { added.counting(book) { adding.add(book, "want_to_read", onto = { mine.put(shelf, listOf(it), tell = false) }) } }

    val rows = books.orEmpty()
    val cameIn = added.map { known[it] ?: it }.toSet()
    val yours = remember(typed, rows, cameIn) {
        OwnShelves.picks(typed, rows, opened.toSet(), rows.filter { it.bookId in cameIn }.map { it.id }.toSet(), { it.id }) { SearchMatch.Item(it.book.title, it.book.authors, it.ownSeriesName ?: it.book.seriesName) }
    }
    val searching = typed.length >= SearchMatch.MIN_QUERY
    val now = found.to(typed)
    CountEmpty(SearchKind.Book, searching && now.booksAre == Looking.Done && now.books.isEmpty())
    val others = if (searching) remember(now.books, yours, known) { fresh(now.books, yours, known).take(NEW_BOOKS) } else emptyList()

    AppSheet("Add to ${shelf.name}", close, scroll = scroll, way = "Close", full = true) {
        FinderField(text, "Title, author or ISBN", "Search for books to add to ${shelf.name}", finder, scroll)
        if (yours.isNotEmpty()) {
            TitledCard("In your library") {
                Lines(yours, { it.id }) { row ->
                    val on = row.id in shelf.books
                    FillRow(row.book.title, row.book.authors, row.coverUrl, listOfNotNull(row.book.authors.joinToString(), SearchMatch.statusLabel(row.status)), null, on, SHELF) { put(row.id, !on) }
                }
            }
        }
        if (others.isNotEmpty()) {
            TitledCard("More books") {
                Lines(others, { it.key }) { book ->
                    val copy = known.idOf(book)?.let { id -> rows.find { it.bookId == id } }
                    val on = copy != null && copy.id in shelf.books
                    val note = if (book.key in added && copy?.status == "want_to_read") "On Want to read too" else book.copy(shelf = copy?.status ?: book.shelf).knownLabel
                    FillRow(book.title, book.authors, book.coverUrl, book.facts, note, on, SHELF, busy = book.key in busy) { if (copy == null) add(book) else put(copy.id, !on) }
                }
                GoogleCredit(others)
            }
        }
        if (!searching) {
            if (yours.isEmpty()) Hint("Every book in your library is on this shelf. Search for a new one.")
        } else {
            FinderSays(now, others.isNotEmpty(), yours.isNotEmpty() || others.isNotEmpty())
        }
    }
}

private const val SHELF = "this shelf"

/** Looks for books, or what else is in [scope], with what you type in it. It's where you [begin][begins], and its keyboard goes as you scroll through what was found. */
@Composable
internal fun FinderField(text: TextFieldState, label: String, name: String, finder: SearchModel, scroll: ScrollState, scope: SearchScope = SearchScope.Books, begins: Boolean = true) {
    val typed = text.text.trim().toString()
    LaunchedEffect(typed, scope) { finder.look(typed, scope) }
    FinderField(text, label, name, scroll, finder::again, begins)
}

/** The same for whoever looks for what's typed by itself. [again] is for the keyboard's own button. */
@Composable
internal fun FinderField(text: TextFieldState, label: String, name: String, scroll: ScrollState, again: () -> Unit, begins: Boolean = true) {
    val keys = LocalSoftwareKeyboardController.current
    val focus = remember { FocusRequester() }
    var began by rememberSaveable { mutableStateOf(!begins) }
    LaunchedEffect(Unit) {
        if (!began) focus.requestFocus()
        began = true
    }
    // It covers half of the list.
    val dragged by scroll.interactionSource.collectIsDraggedAsState()
    LaunchedEffect(dragged) { if (dragged) keys?.hide() }
    GlassField(
        text, label, Modifier.focusRequester(focus), name = name,
        keyboard = KeyboardOptions(autoCorrectEnabled = false, imeAction = ImeAction.Search),
        onSubmit = {
            again()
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
    )
}

/** What was found for [typed]. The words just typed may not have reached the catalogs' side yet. */
internal fun FoundNow.to(typed: String): FoundNow = if (query == typed) this else on(typed).copy(booksAre = Looking.Loading)

/** How the search goes, when what it [found] doesn't say it. [any]: something is listed. */
@Composable
internal fun FinderSays(found: FoundNow, others: Boolean, any: Boolean) = when (found.booksAre) {
    Looking.Failed -> Hint("Book search isn't responding. Try again in a moment.")
    Looking.Done -> if (any) Unit else Hint("No books match. Try fewer words.")
    else -> if (others) Unit else Waiting("Looking for books")
}

/** One book to put [among] others, or to take off again. */
@Composable
internal fun FillRow(title: String, authors: List<String>, coverUrl: String?, facts: List<String>, note: String?, on: Boolean, among: String, busy: Boolean = false, tap: () -> Unit) = FoundRow(title, authors, coverUrl, facts, note) {
    SmallPill(
        if (busy) "Adding…" else if (on) "Added" else "Add", tap, icon = if (on && !busy) R.drawable.check else null,
        says = if (busy) "Adding $title" else if (on) "Added. Take $title off $among" else "Add $title", enabled = !busy, strong = on,
    )
}

/** A book that was looked for, with what can be done about it at the [end]. */
@Composable
internal fun FoundRow(title: String, authors: List<String>, coverUrl: String?, facts: List<String>, note: String?, end: @Composable () -> Unit) {
    val words = @Composable { modifier: Modifier ->
        Row(modifier.semantics(mergeDescendants = true) {}.heightIn(min = 48.dp).padding(vertical = 8.dp), horizontalArrangement = Arrangement.spacedBy(12.dp), verticalAlignment = Alignment.CenterVertically) {
            Cover(title, authors, coverUrl)
            RowWords(title, facts, note, Modifier.weight(1f))
        }
    }
    // The largest text needs the whole width for the title.
    if (Theme.largeText) {
        Column(Modifier.padding(bottom = 10.dp)) {
            words(Modifier.fillMaxWidth())
            end()
        }
    } else {
        Row(horizontalArrangement = Arrangement.spacedBy(12.dp), verticalAlignment = Alignment.CenterVertically) {
            words(Modifier.weight(1f))
            end()
        }
    }
}
