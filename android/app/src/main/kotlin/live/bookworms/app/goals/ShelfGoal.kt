package live.bookworms.app.goals

import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.FlowRow
import androidx.compose.foundation.layout.offset
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.material3.Icon
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.key
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.res.painterResource
import androidx.compose.ui.semantics.clearAndSetSemantics
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import kotlinx.coroutines.launch
import live.bookworms.app.R
import live.bookworms.app.data.ReadingStats
import live.bookworms.app.data.ShelfRow
import live.bookworms.app.design.BookCover
import live.bookworms.app.design.CardAction
import live.bookworms.app.design.CoverTap
import live.bookworms.app.design.Lines
import live.bookworms.app.design.SmallPill
import live.bookworms.app.design.Theme
import live.bookworms.app.design.TitledCard
import live.bookworms.app.design.Waiting
import live.bookworms.app.design.reaching
import live.bookworms.app.library.Held
import live.bookworms.rules.ShelfGoal
import live.bookworms.rules.ShelfGoals

/** So many covers show before the rest become "+4". */
private const val COVERS = 8

/** Each shelf you want to read, and a way to add one (ShelfGoalsPanel on the iPhone). The [books] are your library, and [open] leads to one. */
@Composable
internal fun ShelfGoalsCard(stats: ReadingStats, books: List<ShelfRow>, goals: Goals, open: (bookId: String) -> Unit) {
    val shelves by goals.shelves.collectAsStateWithLifecycle()
    var asking by remember { mutableStateOf(true) }
    val scope = rememberCoroutineScope()
    fun ask() = scope.launch {
        asking = true
        goals.askShelves()
        asking = false
    }
    LaunchedEffect(Unit) { ask() }
    /** The shelf whose goal is open. A new one's is "". */
    var editing by rememberSaveable { mutableStateOf<String?>(null) }
    val all = shelves
    if (all == null) {
        TitledCard("Books to read") {
            if (asking) return@TitledCard Waiting("Loading your shelves")
            Quiet("Couldn't load your shelves. Check your connection and try again.")
            SmallPill("Try again", { ask() })
        }
        return
    }
    val shown = stats.shelfGoals.mapNotNull { goal -> all.find { it.id == goal.shelfId }?.let { goal to it } }
    TitledCard("Books to read", end = if (books.isEmpty()) null else ({ CardAction(if (shown.isEmpty()) "Pick books" else "Add a list", Modifier.reaching()) { editing = "" } })) {
        if (shown.isEmpty()) {
            Quiet(if (books.isEmpty()) "Add some books to your library, then pick the ones you want to read." else "Pick the books you want to read next, or use one of your shelves, and watch the list fill up.")
        } else {
            Lines(shown, { (goal) -> goal.shelfId }) { (goal, shelf) ->
                List(goal, shelf.name, remember(shelf, books) { ShelfGoals.order(shelf.books.mapNotNull { id -> books.find { it.id == id } }) { it.status } }, stats.today, open) { editing = goal.shelfId }
            }
        }
    }
    editing?.let { id ->
        ShelfGoalSheet(stats.shelfGoals.find { it.shelfId == id }, id.takeIf { it.isNotEmpty() }, all, stats.shelfGoals.mapTo(HashSet()) { it.shelfId }, books, stats.today, goals) { editing = null }
    }
}

@Composable
private fun List(goal: ShelfGoal, name: String, books: List<ShelfRow>, today: String, open: (bookId: String) -> Unit, change: () -> Unit) = Column(Modifier.padding(top = 12.dp, bottom = 8.dp), verticalArrangement = Arrangement.spacedBy(10.dp)) {
    val count = ShelfGoals.count(books.map { it.status })
    Column(Modifier.semantics(mergeDescendants = true) {}, verticalArrangement = Arrangement.spacedBy(2.dp)) {
        Text(name, style = Theme.callout.copy(fontWeight = FontWeight.SemiBold))
        Text(ShelfGoals.line(count, goal.finishBy, today), color = if (count.done) Theme.colors.success else Theme.colors.inkMuted, style = Theme.footnote)
    }
    if (books.isNotEmpty()) {
        FlowRow(horizontalArrangement = Arrangement.spacedBy(12.dp), verticalArrangement = Arrangement.spacedBy(12.dp), itemVerticalAlignment = Alignment.CenterVertically) {
            for (book in books.take(COVERS)) key(book.id) { Cover(book) { open(book.bookId) } }
            val more = books.size - COVERS
            if (more > 0) Text("+$more", Modifier.clearAndSetSemantics { contentDescription = "and $more more" }, color = Theme.colors.inkMuted, style = Theme.footnote)
        }
    }
    ShelfGoals.pace(count, goal.finishBy, today)?.let { Text(it, color = Theme.colors.ink, style = Theme.footnote) }
    Change(null, "Change $name", change)
}

@Composable
private fun Cover(book: ShelfRow, open: () -> Unit) = Held(book) { hold ->
    val finished = book.status == "finished"
    CoverTap(if (finished) "${book.book.title}, finished" else book.book.title, open, Modifier.width(48.dp), hold = hold) {
        Box {
            BookCover(book.book.title, book.book.authors.firstOrNull(), book.coverUrl, small = true)
            if (finished) {
                Box(Modifier.align(Alignment.BottomEnd).offset(6.dp, 6.dp).size(20.dp).background(Theme.colors.success, CircleShape), contentAlignment = Alignment.Center) {
                    Icon(painterResource(R.drawable.check), null, Modifier.size(14.dp), tint = Theme.card.surfaceRaised)
                }
            }
        }
    }
}
