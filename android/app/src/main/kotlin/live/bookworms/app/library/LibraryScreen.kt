package live.bookworms.app.library

import androidx.activity.compose.BackHandler
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.BoxWithConstraints
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.aspectRatio
import androidx.compose.foundation.layout.calculateEndPadding
import androidx.compose.foundation.layout.calculateStartPadding
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.imePadding
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.lazy.LazyListState
import androidx.compose.foundation.lazy.grid.GridCells
import androidx.compose.foundation.lazy.grid.GridItemSpan
import androidx.compose.foundation.lazy.grid.LazyGridScope
import androidx.compose.foundation.lazy.grid.LazyVerticalGrid
import androidx.compose.foundation.lazy.grid.rememberLazyGridState
import androidx.compose.foundation.lazy.rememberLazyListState
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalLayoutDirection
import androidx.compose.ui.semantics.LiveRegionMode
import androidx.compose.ui.semantics.clearAndSetSemantics
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.liveRegion
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import java.time.LocalDate
import kotlinx.coroutines.launch
import live.bookworms.app.R
import live.bookworms.app.design.Choice
import live.bookworms.app.design.CoverShape
import live.bookworms.app.design.EmptyNote
import live.bookworms.app.design.Hint
import live.bookworms.app.design.PillButton
import live.bookworms.app.design.PillKind
import live.bookworms.app.design.Problem
import live.bookworms.app.design.Theme
import live.bookworms.app.search.yours
import live.bookworms.app.shell.LocalPageRoom
import live.bookworms.app.shell.Tab.Search
import live.bookworms.rules.BookKind
import live.bookworms.rules.Keepsake
import live.bookworms.rules.KeepsakeSpot
import live.bookworms.rules.ShelfLook
import live.bookworms.rules.SpinePalette
import live.bookworms.rules.StackRef
import live.bookworms.rules.WhoSees

/**
 * Your books on their shelves, or [discover]: books for you, under the same head. A tap on one
 * [open]s its page, [find] leads to Search, ready for any book or for words none of yours have, and
 * [import] to bringing books in from another app. [checks] of those wait for you to look at. [toTop]
 * goes up with each tap on the open tab, which brings the page back to its top.
 *
 * [model] knows how your books came, [library] how they stand, and [mine] the shelves you made. [adding] brings in the ones your series still miss,
 * [drops] does what letting a carried book go does, and [fill] shows "Add books" for one of your own shelves. A tap on a [stack] opens that, among your books or your comics alone when only those show. The [palettes] are the colors of your covers. Your library [isSeenBy] these people, once that's known.
 */
@Composable
fun LibraryScreen(
    model: ShelfModel, library: LibraryModel, mine: MyShelves, looks: ShelfLooks, adding: Adding, discovering: Boolean, turn: (discovering: Boolean) -> Unit, find: (words: String) -> Unit, import: () -> Unit, checks: Int = 0, toTop: Int = 0,
    fill: @Composable (shelfId: String, say: (String) -> Unit, close: () -> Unit) -> Unit, discover: @Composable (scroll: LazyListState, head: @Composable () -> Unit) -> Unit, stack: (StackRef, among: BookKind?) -> Unit, drops: Drops? = null, palettes: Map<String, SpinePalette> = emptyMap(), isSeenBy: WhoSees? = null, open: (bookId: String) -> Unit,
) {
    // Each half keeps its place while the other one shows.
    val grid = rememberLazyGridState()
    val list = rememberLazyListState()
    val seen = remember { toTop }
    LaunchedEffect(toTop) { if (toTop != seen) if (discovering) list.animateScrollToItem(0) else grid.animateScrollToItem(0) }
    val books by library.view.collectAsStateWithLifecycle()
    val look by looks.look.collectAsStateWithLifecycle()
    val view = remember(books, look) { books?.withKeepsakes(look) }
    val picking = view?.picked != null
    LaunchedEffect(discovering) { if (discovering) library.done() }
    // Which shelf of yours "Add books" is open for.
    var filling by rememberSaveable { mutableStateOf<String?>(null) }
    val shelf = view?.shelf?.takeIf { !discovering }
    val head = @Composable { Head(discovering, turn, picking && !discovering, if (shelf == null) "Add a book" else "Add books") { if (shelf == null) find("") else filling = shelf.id } }
    if (discovering) return discover(list, head)

    val words by library.words.collectAsStateWithLifecycle()
    var options by rememberSaveable { mutableStateOf(false) }
    var task by rememberSaveable { mutableStateOf<ShelfTask?>(null) }
    var placing by rememberSaveable { mutableStateOf<Placing?>(null) }
    BackHandler(view?.whole == false) { library.openShelf(null) }
    BackHandler(words != null, library::closeSearch)
    BackHandler(picking, library::done)
    var problem by rememberSaveable { mutableStateOf<String?>(null) }
    val moves = missingMoves(adding, open) { problem = it }
    var building by rememberSaveable { mutableStateOf(false) }
    var upClose by rememberSaveable { mutableStateOf<Keepsake?>(null) }
    val scope = rememberCoroutineScope()
    fun run(told: String? = null, change: suspend () -> Outcome) {
        scope.launch {
            when (val outcome = change()) {
                is Outcome.Failed -> problem = outcome.words
                Outcome.Saved -> told?.let(mine.notes::show)
                Outcome.Busy -> {}
            }
        }
    }
    val keepsakes = remember(view, look) {
        view?.let {
            KeepsakeMoves(
                look, it, open = { keepsake -> upClose = keepsake },
                move = { keepsake, to -> run(if (to == null) "${keepsake.label} finds its own shelf now" else "${keepsake.label} moved to ${to.title}") { looks.move(keepsake, to?.let { shelf -> KeepsakeSpot(shelf.key) }) } },
                putAway = { keepsake -> run("${keepsake.label} put away") { looks.putAway(keepsake) } },
                customize = { building = true },
            )
        }
    }
    val loads by model.loads.collectAsStateWithLifecycle()
    val by = view?.arrangement?.by
    LaunchedEffect(loads, by) { library.findMissing() }
    // A tag from a book's page shows its books from the first on, wherever you were here.
    val tag = view?.tag
    var stood by rememberSaveable { mutableStateOf(tag) }
    LaunchedEffect(tag) {
        if (tag != null && tag != stood) grid.scrollToItem(0)
        if (view != null) stood = tag
    }
    LaunchedEffect(loads > 0, by) { library.findGenres() }

    BooksPage(model) { state, trying, again ->
        BoxWithConstraints {
            val room = LocalPageRoom.current
            val direction = LocalLayoutDirection.current
            val start = room.calculateStartPadding(direction)
            val end = room.calculateEndPadding(direction)
            val width = maxWidth - start - end
            val shelves = shelfRoom(width, palettes)
            KeepsTheTop(grid, view, shelves)
            DragArea(grid, carrying(model, view, look, drops) { run { looks.move(it.keepsake, it.spot) } }) { LazyVerticalGrid(
                GridCells.Fixed(coverColumns(width)), Modifier.fillMaxSize().imePadding(), grid,
                contentPadding = PaddingValues(start, room.calculateTopPadding() + 20.dp, end, room.calculateBottomPadding() + 24.dp),
                horizontalArrangement = Arrangement.spacedBy(coverGap(width)),
            ) {
                line("title") { head() }
                if (checks > 0) line("checks") { ToCheck(checks, import) }
                val now = view
                when {
                    state is ShelfState.Failed -> line("failed") { NoBooks(state.offline, trying, Modifier.padding(top = 8.dp), again) }
                    state is ShelfState.Empty -> line("empty") {
                        Box(Modifier.padding(top = 16.dp)) {
                            EmptyNote("Your library is empty.", "Add what you're reading now, or bring in your history from Goodreads, StoryGraph, Hardcover or Audible. Kindle, library and paper books all count too; you log progress by hand.") {
                                PillButton("Add a book", { find("") })
                                PillButton("Import your books", import, kind = PillKind.Secondary)
                            }
                        }
                    }
                    state is ShelfState.Books && now != null -> {
                        line("tools") { Tools(now, words, library, { options = true }, { task = it }) { if (now.sections.isEmpty()) find(now.query) } }
                        state.old?.let { old -> line("old") { OutOfDate(old, Modifier.padding(top = 6.dp)) } }
                        line("note") { Narrowing(now, library) }
                        now.shelf?.let { shelf -> line("about") { Box(Modifier.padding(top = 10.dp, bottom = 10.dp)) { shelf.description?.let { Hint(it) } } } }
                        if (now.sections.isEmpty() && (now.narrowed || !now.whole)) line("nothing") { NothingMatches(now, find) }
                        now.genreNote?.let { words -> line("genres") { Hint(words, Modifier.padding(top = 6.dp).semantics { liveRegion = LiveRegionMode.Polite }) } }
                        shelves(now, shelves, moves, ShelfDoors(open, { stack(it, now.kind) }, library::pick, library::fold, keepsakes) { section, row ->
                            if (drops != null && section.on.size > 1 && now.arranges(section)) Choice("Move in My order…", R.drawable.sort) { placing = Placing(section.key, row.id) } else null
                        })
                        if (now.shelf != null && !now.narrowed && !picking) {
                            line("fill") { Box(Modifier.padding(top = 20.dp), contentAlignment = Alignment.Center) { PillButton("Add books", { filling = now.shelf.id }, kind = PillKind.Secondary) } }
                        }
                    }
                    else -> waiting()
                }
            } }
        }
    }
    val now = view
    if (options && now != null) {
        LibraryOptions(now, library, looks, bookcase = {
            options = false
            building = true
        }) { options = false }
    }
    val earned by looks.earned.collectAsStateWithLifecycle()
    // It may have been put away somewhere else, which is known once your account has answered.
    upClose?.let { if (keepsakes != null) KeepsakeCard(it, look, keepsakes, away = earned != null && it !in look.keepsakes) { upClose = null } }
    if (building) BookcaseLook(looks, mine.notes) { building = false }
    if (now != null) ShelfTasks(task, now, library, mine, isSeenBy) { task = null }
    placing?.let { (key, id) ->
        val section = now?.sections?.find { it.key == key && now.arranges(it) }
        val row = section?.books?.find { it.row.id == id }?.row
        if (row != null && drops != null) {
            PlaceSheet(row, section, mine.notes, { drops.put(key, id, it) }) { placing = null }
        } else if (now != null) {
            // It isn't there anymore.
            LaunchedEffect(Unit) { placing = null }
        }
    }
    if (shelf != null && filling == shelf.id) fill(shelf.id, { problem = it }) { filling = null }
    problem?.let { Problem(it) { problem = null } }
}

/** Your books and keepsakes can be carried, but not while you're picking several, nor on a shelf that fills itself. */
@Composable
private fun carrying(shelf: ShelfModel, view: LibraryView?, look: ShelfLook, drops: Drops?, set: (Drop.Stand) -> Unit): Carrying? {
    val menu = LocalBookMenu.current
    if (view == null || view.picked != null || view.loan != null || drops == null || menu == null) return null
    return Carrying(
        view.layout == Layout.List, view.shelves.filter { it.id != view.shelf?.id },
        stand = { keepsake, section, beside, after -> view.stand(keepsake, look, section, beside, after) }, set = set,
        decide = { row, spot, x, y -> shelf.row(row.id)?.let { view.drop(it, spot, x, y, LocalDate.now().toString()) } },
        let = { drop, row -> menu.does { drops.run(drop, row, menu::finishOn) } },
    )
}

/** From here a row takes four. */
internal val Wide = 440.dp

/** Three on a phone. On a wide screen four, and more once a cover would grow past its own size. */
internal fun coverColumns(width: Dp): Int = if (width < Wide) 3 else maxOf(4, (width / 150.dp).toInt())

internal fun coverGap(width: Dp): Dp = if (width < Wide) 14.dp else 16.dp

/** Something as wide as the page. */
internal fun LazyGridScope.line(key: String, content: @Composable () -> Unit) = item(key, { GridItemSpan(maxLineSpan) }, key) { content() }

/** Where books will stand. What this phone knows shows at once, so these only come when that takes a while. */
private fun LazyGridScope.waiting() {
    line("waiting") {
        WhenSlow {
            Row(
                Modifier.padding(top = 60.dp).clearAndSetSemantics { contentDescription = "Loading your library" },
                horizontalArrangement = Arrangement.spacedBy(14.dp),
            ) {
                repeat(3) { Box(Modifier.weight(1f).aspectRatio(2f / 3).background(Theme.card.surface, CoverShape)) }
            }
        }
    }
}
