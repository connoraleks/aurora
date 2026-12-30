package live.bookworms.app.series

import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateListOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.saveable.listSaver
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.runtime.toMutableStateList
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.semantics.LiveRegionMode
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.semantics.liveRegion
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.unit.dp
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import kotlinx.coroutines.launch
import live.bookworms.app.R
import live.bookworms.app.data.SeriesAnswer
import live.bookworms.app.design.CardAction
import live.bookworms.app.design.GlassPanel
import live.bookworms.app.design.Hint
import live.bookworms.app.design.Lines
import live.bookworms.app.design.LinkText
import live.bookworms.app.design.PillButton
import live.bookworms.app.design.Problem
import live.bookworms.app.design.Question
import live.bookworms.app.design.SeriesStack
import live.bookworms.app.design.TextIcon
import live.bookworms.app.design.Theme
import live.bookworms.app.library.Adding
import live.bookworms.app.library.Outcome
import live.bookworms.app.library.counting
import live.bookworms.app.library.idOf
import live.bookworms.app.library.key
import live.bookworms.app.search.CatalogLine
import live.bookworms.app.search.CatalogMoves
import live.bookworms.app.search.GoogleCredit
import live.bookworms.app.search.LibraryLine
import live.bookworms.app.search.sharing
import live.bookworms.app.shell.SubPage
import live.bookworms.rules.Author
import live.bookworms.rules.AuthorTile
import live.bookworms.rules.BookSeries
import live.bookworms.rules.FoundBook
import live.bookworms.rules.SearchMatch
import live.bookworms.rules.SeriesSearch
import live.bookworms.rules.Words

/**
 * A series: every book of it in reading order, yours marked, and a way to add the rest at once
 * (SeriesView on the iPhone).
 */
@Composable
fun BookSeriesPage(model: BookSeriesModel, adding: Adding, openBook: (bookId: String) -> Unit, openAuthor: (Author) -> Unit, back: () -> Unit) {
    val state by model.state.collectAsStateWithLifecycle()
    val busy by adding.busy.collectAsStateWithLifecycle()
    val known by adding.known.collectAsStateWithLifecycle()
    val added = rememberSaveable(saver = listSaver({ it.toList() }, { it.toMutableStateList() })) { mutableStateListOf<String>() }
    var asks by rememberSaveable { mutableStateOf(false) }
    var problem by rememberSaveable { mutableStateOf<String?>(null) }
    val scope = rememberCoroutineScope()
    val moves = CatalogMoves(
        added.toSet(), busy, copy = adding::copy,
        open = { book -> scope.launch { adding.open(book) { problem = it }?.let(openBook) } },
        share = sharing(adding) { problem = it },
        put = { book, status, onto ->
            scope.launch {
                when (val outcome = added.counting(book) { adding.add(book, status, onto = onto) }) {
                    is Outcome.Failed -> problem = outcome.words
                    Outcome.Saved, Outcome.Busy -> {}
                }
            }
        },
    )
    val rest = state.rest
    fun addRest() {
        scope.launch { (adding.addAll(rest) as? Outcome.Failed)?.let { problem = it.words } }
    }
    val tiles = state.space.tiles
    SubPage(back, again = model::load) {
        Header(model.series.name, state) { openAuthor(Author(it)) }
        state.addRest?.let { label ->
            val working = rest.isNotEmpty() && rest.all { it.key in busy }
            PillButton(
                label, { if (rest.size > SeriesSearch.ADD_ASKS) asks = true else addRest() }, Modifier.fillMaxWidth(), enabled = rest.none { it.key in busy }, working = working,
                icon = { TextIcon(R.drawable.plus, 20.dp, Theme.colors.primaryInk) },
            )
        }
        if (tiles.isNotEmpty()) {
            GlassPanel(Modifier.fillMaxWidth().semantics { contentDescription = "Books in ${model.series.name}" }) {
                Lines(tiles, { it.key }) { tile -> Line(tile, state.answer, moves, known) { openBook(it) } }
            }
        }
        state.note?.let { Hint(it, Modifier.padding(horizontal = 20.dp).semantics { liveRegion = LiveRegionMode.Polite }) }
        if (state.failed || state.noLibrary) Box(Modifier.padding(horizontal = 20.dp)) { CardAction("Try again") { scope.launch { model.load() } } }
        state.answer?.let { Box(Modifier.padding(horizontal = 20.dp)) { GoogleCredit(it.books) } }
    }
    if (asks) {
        Question("Add ${Words.counted(rest.size, "book")} to Want to read?", "Add them", ::addRest, "You can take any of them off again.", danger = false) { asks = false }
    }
    problem?.let { Problem(it) { problem = null } }
}

/** Its first covers, its name, who wrote it, and how many of its books are yours. */
@Composable
private fun Header(name: String, state: BookSeriesState, openAuthor: (String) -> Unit) {
    val tiles = state.space.tiles
    val covers = @Composable { SeriesStack(name, tiles.take(SeriesSearch.COVERS).map { BookSeries.Cover(it.title, it.authors, it.coverUrl) }, 64.dp) }
    val words = @Composable { modifier: Modifier ->
        Column(modifier) {
            Text(name, Modifier.semantics { heading() }, style = Theme.display(30, most = 1.5f))
            state.author.let { if (it == null) Hint("Series") else LinkText("Series · ", it, Theme.callout) { openAuthor(it) } }
            // Half an answer would count wrong.
            if (tiles.isNotEmpty() && (state.answer != null || state.failed)) Hint(SeriesSearch.countLine(tiles.size, state.space.mine))
        }
    }
    if (Theme.largeText) {
        Column(verticalArrangement = Arrangement.spacedBy(12.dp)) {
            covers()
            words(Modifier)
        }
    } else {
        Row(horizontalArrangement = Arrangement.spacedBy(16.dp), verticalAlignment = Alignment.CenterVertically) {
            covers()
            words(Modifier.weight(1f))
        }
    }
}

@Composable
private fun Line(tile: AuthorTile, answer: SeriesAnswer?, moves: CatalogMoves, known: Map<String, String>, open: (bookId: String) -> Unit) {
    // One added right here keeps its "Reading it now?" once it's yours.
    val found = tile.candidate ?: answer?.books?.find { it.key in moves.added && known.idOf(it) == tile.bookId }
    val year = tile.year?.toString()
    val name = SeriesSearch.numbered(tile)
    if (found != null) {
        CatalogLine(found, moves, listOfNotNull(year), name)
    } else {
        tile.bookId?.let { id -> LibraryLine(tile.title, tile.authors, tile.coverUrl, listOfNotNull(year, tile.status?.let(SearchMatch::statusLabel)), moves.copy(FoundBook(tile.title, bookId = id)), name) { open(id) } }
    }
}
