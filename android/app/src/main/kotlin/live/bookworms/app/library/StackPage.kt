package live.bookworms.app.library

import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.lazy.grid.LazyGridState
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.SideEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Modifier
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import androidx.lifecycle.Lifecycle
import androidx.lifecycle.ViewModel
import androidx.lifecycle.compose.LocalLifecycleOwner
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import androidx.lifecycle.repeatOnLifecycle
import androidx.lifecycle.viewModelScope
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.flow.collectLatest
import kotlinx.coroutines.flow.combine
import kotlinx.coroutines.flow.distinctUntilChanged
import kotlinx.coroutines.flow.filter
import kotlinx.coroutines.flow.mapNotNull
import kotlinx.coroutines.launch
import live.bookworms.app.R
import live.bookworms.app.data.Backend
import live.bookworms.app.data.BackendError
import live.bookworms.app.data.ShelfRow
import live.bookworms.app.design.Choice
import live.bookworms.app.design.ChoiceMenu
import live.bookworms.app.design.Hint
import live.bookworms.app.design.Problem
import live.bookworms.app.design.RoundButton
import live.bookworms.app.design.Theme
import live.bookworms.app.search.series
import live.bookworms.app.shell.GridPage
import live.bookworms.rules.Arrangement
import live.bookworms.rules.BookKind
import live.bookworms.rules.Bookcase
import live.bookworms.rules.MissingBook
import live.bookworms.rules.Series
import live.bookworms.rules.SpinePalette
import live.bookworms.rules.Stacks
import live.bookworms.rules.Words

/**
 * A stack's books as one shelf, in the order they come. Under each stands its number in the series
 * they share, and the year it was read when they were read over several. Null when there are none. [undated] is said of read ones without a day.
 */
internal fun stackShelf(rows: List<ShelfRow>, undated: String = "Read, date unknown"): SectionView? {
    val first = rows.firstOrNull() ?: return null
    val books = rows.shelfBooks()
    val years = Stacks.years(books)
    val numbered = Stacks.sharedSeries(books) != null
    val title = when {
        first.status != "finished" -> Bookcase.title(first.status)
        years != null -> "Read $years"
        else -> first.finishedOn?.let { "Read in ${it.take(4)}" } ?: undated
    }
    return SectionView("stack", title, Words.counted(rows.size, "book"), rows.zip(books) { row, book ->
        Standing(row, if (numbered) Series.of(book.about)?.position?.let { "#${Series.number(it)}" } else null, if (years != null) row.finishedOn?.take(4) else null)
    })
}

/** All you have of the series with this [key], of one kind or of both, and what you're missing of it. Null when that's nothing. */
internal fun seriesShelf(rows: List<ShelfRow>, key: String, kind: BookKind?, missing: List<MissingBook>): SectionView? {
    val books = Bookcase.matches(rows.shelfBooks(), "", null, kind)
    val yours = rows.mapTo(HashSet()) { it.bookId }
    val shelf = Arrangement.ofSeries(key, books, mapOf(key to missing.filter { it.id !in yours })) ?: return null
    val byId = rows.associateBy { it.id }
    val places = books.associate { it.id to Series.of(it.about)?.position?.let { place -> "#${Series.number(place)}" } }
    return SectionView(shelf.key, shelf.title, "", shelf.ids.map { Standing(byId.getValue(it), places[it]) }, shelf.series?.summary, shelf.series?.missing.orEmpty())
}

/** One of your stacks, opened: its books in its own order (StackView on the iPhone). It [close]s when the stack came apart. Its books wait for the [layout], or they'd jump. */
@Composable
internal fun StackPage(stackId: String, shelf: ShelfModel, stacks: StackStore, layout: Layout?, bindery: Bindery?, palettes: Map<String, SpinePalette>, adding: Adding, open: (bookId: String) -> Unit, close: () -> Unit, back: () -> Unit) {
    val rows by shelf.books.collectAsStateWithLifecycle()
    val names by stacks.names.collectAsStateWithLifecycle()
    val now = remember(rows, bindery) {
        val byId = rows.orEmpty().associateBy { it.id }
        stacks.books(stackId).mapNotNull { byId[it.id] }.takeIf { it.size > 1 }?.let(::stackShelf)?.let { bindery?.bind(it) ?: it }
    }
    val years = now?.books?.let { books -> Stacks.years(books.map { it.row }.shelfBooks()) }
    var placing by rememberSaveable { mutableStateOf<Placing?>(null) }
    val menu = LocalBookMenu.current
    val carrying = if (now == null || menu == null) null else Carrying(layout == Layout.List, emptyList(), inStack = true, decide = { row, spot, x, y -> stackDrop(now, row, spot, x, y, layout == Layout.List) }) { drop, row ->
        when (drop) {
            is Drop.Beside -> menu.does { stacks.place(stackId, row.id, drop.target, drop.after) }
            Drop.Out -> menu.does { shelf.row(row.id)?.takeIf { it.stackId == stackId }?.let { stacks.takeOut(listOf(it)) } ?: Outcome.Saved }
            else -> {}
        }
    }
    placing?.let { (_, id) ->
        val row = now?.books?.find { it.row.id == id }?.row
        if (row != null) PlaceSheet(row, now, stacks.notes, { stacks.place(stackId, id, it, after = false) }) { placing = null } else LaunchedEffect(Unit) { placing = null }
    }
    OpenedStack(
        names?.get(stackId) ?: "Stack", now, years?.let { "You read these over $it. The stack sits with the year of your latest finish, and every book still counts in the year you read it." },
        shelf, stacks.notes, StackStore.GONE, { _, _ -> shelf.endedHere(stackId) }, layout, palettes, adding, open, close, back,
        how = "Drag a cover onto another to rearrange the stack, or down to “Take out of the stack” to take it out.",
        frame = { grid, _, page -> DragArea(grid, carrying, page) },
        place = { section, row -> Choice("Move in the stack…", R.drawable.sort) { placing = Placing(section.key, row.id) } },
        end = {
            var shown by remember { mutableStateOf(false) }
            if (menu != null) {
                RoundButton(R.drawable.more, "Stack options", { shown = true })
                ChoiceMenu(shown, { shown = false }, menu.choices(stackId))
            }
        },
    )
}

/** What of a series you don't have. */
class SeriesStackModel(private val backend: Backend, private val shelf: ShelfModel, private val key: String) : ViewModel() {
    private val found = MutableStateFlow<List<MissingBook>>(emptyList())
    val missing: StateFlow<List<MissingBook>> = found.asStateFlow()

    init {
        // Again whenever your books come. Without them the series still stands.
        viewModelScope.launch {
            combine(shelf.loads, shelf.books) { loads, books -> loads to books.orEmpty().mapNotNull { row -> row.book.seriesId.takeIf { Series.of(row.seriesSource())?.key == key } }.distinct() }
                .distinctUntilChanged().filter { (loads, ids) -> loads > 0 && ids.isNotEmpty() }.collectLatest { (_, ids) ->
                    found.value = try {
                        backend.booksOfSeries(ids)[key].orEmpty()
                    } catch (_: BackendError) {
                        return@collectLatest
                    }
                }
        }
    }
}

/** A series of yours, opened from the stack that Stack series makes of it (SeriesStackView on the iPhone). */
@Composable
internal fun SeriesStackPage(key: String, kind: BookKind?, model: SeriesStackModel, shelf: ShelfModel, notes: Notes, layout: Layout?, bindery: Bindery?, palettes: Map<String, SpinePalette>, adding: Adding, open: (bookId: String) -> Unit, close: () -> Unit, back: () -> Unit) {
    val rows by shelf.books.collectAsStateWithLifecycle()
    val missing by model.missing.collectAsStateWithLifecycle()
    val now = remember(rows, missing, bindery) { seriesShelf(rows.orEmpty(), key, kind, missing)?.let { bindery?.bind(it) ?: it } }
    OpenedStack(now?.title ?: "Series", now, "Every book of this series in your library, in reading order. Books you add later join the stack by themselves.", shelf, notes, "No books of that series are left here.", { loaded, told -> !loaded || told }, layout, palettes, adding, open, close, back)
}

/**
 * [now] is null once nothing stands here, and then the page [close]s, with a note that it's [gone]
 * unless a change you made did that. [yours] says so, told whether your books had come once more and
 * whether there's another note since it last stood here.
 */
@Composable
private fun OpenedStack(
    title: String, now: SectionView?, about: String?, shelf: ShelfModel, notes: Notes, gone: String, yours: (loaded: Boolean, told: Boolean) -> Boolean, layout: Layout?, palettes: Map<String, SpinePalette>, adding: Adding,
    open: (bookId: String) -> Unit, close: () -> Unit, back: () -> Unit, end: (@Composable () -> Unit)? = null,
    how: String? = null, frame: @Composable (LazyGridState, Dp, @Composable () -> Unit) -> Unit = { _, _, page -> page() }, place: (SectionView, ShelfRow) -> Choice? = { _, _ -> null },
) {
    val state by shelf.state.collectAsStateWithLifecycle()
    val loads by shelf.loads.collectAsStateWithLifecycle()
    // It may be the first page after Android closed the app.
    val life = LocalLifecycleOwner.current
    LaunchedEffect(shelf, life) { life.repeatOnLifecycle(Lifecycle.State.RESUMED) { shelf.load() } }
    /** How often your books had come when the stack last stood here, and what the note said then. */
    val stood = remember { Stood() }
    if (now != null) SideEffect { stood.on = now; stood.loads = loads; stood.note = notes.now.value }
    val away = now == null && (state is ShelfState.Books || state is ShelfState.Empty)
    LaunchedEffect(away) {
        if (!away) return@LaunchedEffect
        val note = notes.now.value
        if (!yours(loads != stood.loads, note != null && note !== stood.note)) notes.show(gone)
        close()
    }
    var problem by rememberSaveable { mutableStateOf<String?>(null) }
    val moves = missingMoves(adding, open) { problem = it }
    val room = shelfRoom(palettes)
    GridPage(back, title, again = { shelf.refresh() }, end = end, frame = frame) { width ->
        // While it closes it shows what it had.
        val on = now ?: stood.on
        if (on != null) {
            if (about != null) line("about") { Hint(about, Modifier.padding(bottom = 8.dp)) }
            if (how != null) line("how") { Hint(how, Modifier.padding(bottom = 8.dp)) }
            on.summary?.let { line("summary") { Text(it, Modifier.padding(bottom = 10.dp), color = Theme.colors.inkMuted, style = Theme.callout) } }
            if (layout != null) shelves(listOf(on), layout, room(width), moves, ShelfDoors(open, place = place), named = on.summary == null)
        }
    }
    problem?.let { Problem(it) { problem = null } }
}

private class Stood {
    var on: SectionView? = null
    var loads = -1
    var note: Note? = null
}
