package live.bookworms.app.stats

import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.FlowRow
import androidx.compose.material3.Text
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
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.unit.dp
import androidx.lifecycle.Lifecycle
import androidx.lifecycle.compose.LocalLifecycleOwner
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import androidx.lifecycle.repeatOnLifecycle
import kotlinx.coroutines.flow.collectLatest
import kotlinx.coroutines.launch
import live.bookworms.app.R
import live.bookworms.app.data.ShelfRow
import live.bookworms.app.design.CardAction
import live.bookworms.app.design.Choice
import live.bookworms.app.design.ChoiceMenu
import live.bookworms.app.design.EmptyNote
import live.bookworms.app.design.Hint
import live.bookworms.app.design.Lines
import live.bookworms.app.design.PillButton
import live.bookworms.app.design.RowDivider
import live.bookworms.app.design.SmallPill
import live.bookworms.app.design.Stars
import live.bookworms.app.design.Theme
import live.bookworms.app.design.TitledCard
import live.bookworms.app.design.Waiting
import live.bookworms.app.library.OutOfDate
import live.bookworms.app.library.ShelfModel
import live.bookworms.app.search.LibraryLine
import live.bookworms.app.shell.NumbersBooksKey
import live.bookworms.app.shell.SubPage
import live.bookworms.rules.Days
import live.bookworms.rules.NumbersBook
import live.bookworms.rules.NumbersChart
import live.bookworms.rules.NumbersOrder
import live.bookworms.rules.Words

/** The books behind one of your numbers, "Fantasy in 2026" (NumbersBooksView on the iPhone), best rated first unless you pick another order. */
@Composable
fun NumbersBooksPage(key: NumbersBooksKey, model: NumbersModel, shelf: ShelfModel, book: (String) -> Unit, author: (String) -> Unit, back: () -> Unit) {
    val state by model.now.collectAsStateWithLifecycle()
    // Their menus come with your books.
    val mine by shelf.books.collectAsStateWithLifecycle()
    var order by rememberSaveable { mutableStateOf(NumbersOrder.RATING) }
    val life = LocalLifecycleOwner.current
    // It may be the first page after Android closed the app.
    LaunchedEffect(shelf, life) { life.repeatOnLifecycle(Lifecycle.State.RESUMED) { shelf.load() } }
    // Again whenever your books come: one just rated moves to its place.
    LaunchedEffect(model, shelf, key, life) { life.repeatOnLifecycle(Lifecycle.State.RESUMED) { shelf.loads.collectLatest { model.load(key.scope) } } }
    val scope = rememberCoroutineScope()
    val page = state.page(key.scope)
    // A year with no book left is answered with another one.
    val group = page?.numbers?.takeIf { it.scope.param == key.scope }?.group(key.chart, key.key)?.takeIf { it.ids.isNotEmpty() }
    SubPage(back, group?.heading, again = { model.load(key.scope) }) {
        if (key.reader != null && state.hidden) {
            EmptyNote(NumbersWords(key.reader.firstName).hidden)
            return@SubPage
        }
        val lost = state.lost(key.scope)
        if (page == null) {
            if (lost == null) Waiting("Loading these books") else EmptyNote("Couldn't load these books", "Check your connection and try again.") { PillButton("Try again", { scope.launch { model.load(key.scope) } }) }
            return@SubPage
        }
        if (lost != null) OutOfDate(lost, what = "books in numbers", whose = if (key.reader == null) "your" else "their")
        if (group == null) {
            EmptyNote("Nothing here now", "These books are counted somewhere else now. Go back to see where.")
            return@SubPage
        }
        Hint(group.line)
        val books = page.books(group, order)
        TitledCard(Words.counted(books.size, "book"), end = { Order(order) { order = it } }) {
            Column {
                Lines(books, { it.id }) { Finished(it, page.numbers.scope.year == null, mine?.find { row -> row.bookId == it.id }) { book(it.id) } }
                // One author's books lead on to everything they wrote.
                if (key.chart == NumbersChart.AUTHOR && key.key != NEW) {
                    RowDivider()
                    CardAction("Everything by ${group.label}") { author(group.label) }
                }
            }
        }
    }
}

/** The authors new to you, who are many. */
private const val NEW = "new"

@Composable
private fun Order(now: NumbersOrder, pick: (NumbersOrder) -> Unit) = Box {
    var open by remember { mutableStateOf(false) }
    SmallPill(now.label, { open = true }, after = R.drawable.down, says = "Order: ${now.label}")
    ChoiceMenu(open, { open = false }, NumbersOrder.entries.map { Choice(it.label, picked = it == now) { pick(it) } })
}

/** A finished book: who wrote it, its stars, and the day, with its year where there are several. */
@Composable
private fun Finished(book: NumbersBook, namesYear: Boolean, row: ShelfRow?, open: () -> Unit) = LibraryLine(book.title, book.authors, book.coverUrl, listOf(book.authors.joinToString()), row, under = {
    FlowRow(horizontalArrangement = Arrangement.spacedBy(10.dp), verticalArrangement = Arrangement.spacedBy(2.dp), itemVerticalAlignment = Alignment.CenterVertically) {
        val stars = book.stars
        if (stars != null) Stars(stars, Modifier.semantics { contentDescription = Words.formatStars(stars) }, size = 14.dp) else Text("Not rated", color = Theme.colors.inkMuted, style = Theme.footnote)
        book.finishedOn?.let { Text("Finished ${Days.text(it, if (namesYear) "MMM d, yyyy" else "MMM d")}", color = Theme.colors.inkMuted, style = Theme.footnote) }
    }
}, open = open)
