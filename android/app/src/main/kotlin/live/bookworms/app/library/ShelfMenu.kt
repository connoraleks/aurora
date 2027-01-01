package live.bookworms.app.library

import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.shape.RoundedCornerShape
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
import androidx.compose.ui.draw.alpha
import androidx.compose.ui.draw.clip
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.semantics.stateDescription
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import kotlinx.coroutines.launch
import live.bookworms.app.R
import live.bookworms.app.design.Choice
import live.bookworms.app.design.ChoiceMenu
import live.bookworms.app.design.OnCard
import live.bookworms.app.design.Problem
import live.bookworms.app.design.Question
import live.bookworms.app.design.TextIcon
import live.bookworms.app.design.Theme
import live.bookworms.app.design.floating
import live.bookworms.rules.LoanKind
import live.bookworms.rules.WhoSees
import live.bookworms.rules.Words

/** What a shelf's menu opens. */
internal enum class ShelfTask { New, Order, Audience, Rename, Delete }

/**
 * The name of the shelf that's open and how many books it holds: a pill that leads to your other
 * shelves, and to making, ordering, showing, renaming and deleting them (ShelfNameMenu on the iPhone).
 */
@Composable
internal fun ShelfMenu(now: LibraryView, show: (shelfId: String?) -> Unit, lent: (LoanKind) -> Unit, start: (ShelfTask) -> Unit, modifier: Modifier = Modifier) {
    val ways = listOfNotNull(
        Choice("New shelf", R.drawable.plus, apart = true) { start(ShelfTask.New) },
        if (now.shelves.size > 1) Choice("Reorder shelves", R.drawable.sort) { start(ShelfTask.Order) } else null,
        if (now.shelf != null) Choice("Who can see it…", R.drawable.lock, apart = true) { start(ShelfTask.Audience) } else null,
        if (now.shelf != null) Choice("Rename this shelf", R.drawable.edit) { start(ShelfTask.Rename) } else null,
        if (now.shelf != null) Choice("Delete this shelf", R.drawable.remove, danger = true) { start(ShelfTask.Delete) } else null,
    )
    val loans = now.loans.mapIndexed { i, one -> Choice("${one.kind.label} (${Words.formatCount(one.books)})", picked = one.kind == now.loan, apart = i == 0, under = "With friends".takeIf { i == 0 }) { lent(one.kind) } }
    ShelfPill(now.openName ?: "All books", now.total, now.shelfChoices("All books", show) + loans + ways, modifier, enabled = now.picked == null)
}

/** [all] of the books, or one of the shelves. */
internal fun LibraryView.shelfChoices(all: String, show: (shelfId: String?) -> Unit): List<Choice> =
    listOf(Choice("$all (${Words.formatCount(books)})", picked = whole) { show(null) }) + shelves.map { one -> Choice("${one.name} (${Words.formatCount(one.books)})", picked = one.id == shelf?.id) { show(one.id) } }

/** Which shelf is open and how many [books] it holds, over a menu of [choices]. Without any it only says so. */
@Composable
internal fun ShelfPill(name: String, books: Int, choices: List<Choice>, modifier: Modifier = Modifier, enabled: Boolean = true, /** What's picked there. */ what: String = "Shelf") = OnCard {
    var open by remember { mutableStateOf(false) }
    val count = Words.counted(books, "book")
    val shape = RoundedCornerShape(24.dp)
    Box(modifier) {
        Row(
            Modifier.floating(shape).clip(shape).then(if (choices.isEmpty()) Modifier else Modifier.clickable(enabled = enabled, role = Role.Button) { open = true })
                .semantics(mergeDescendants = true) {
                    contentDescription = what
                    stateDescription = "$name, $count"
                }
                .alpha(if (enabled) 1f else 0.6f).heightIn(min = 48.dp).padding(start = 16.dp, end = 12.dp, top = 3.dp, bottom = 3.dp),
            horizontalArrangement = Arrangement.spacedBy(10.dp), verticalAlignment = Alignment.CenterVertically,
        ) {
            Column(Modifier.weight(1f, fill = false)) {
                Text(name, color = Theme.colors.ink, maxLines = 1, overflow = TextOverflow.Ellipsis, style = Theme.body.copy(fontWeight = FontWeight.SemiBold))
                Text(count, color = Theme.colors.inkMuted, maxLines = 1, style = Theme.footnote)
            }
            if (choices.isNotEmpty()) TextIcon(R.drawable.unfold, 20.dp, Theme.colors.inkMuted)
        }
        ChoiceMenu(open, { open = false }, choices)
    }
}

/** What [task] shows. [close] ends it. Your library [isSeenBy] these people. */
@Composable
internal fun ShelfTasks(task: ShelfTask?, now: LibraryView, library: LibraryModel, mine: MyShelves, isSeenBy: WhoSees?, close: () -> Unit) {
    var problem by rememberSaveable { mutableStateOf<String?>(null) }
    val scope = rememberCoroutineScope()
    val open = now.shelf
    /** The one a name's sheet or the question is about. */
    var about by rememberSaveable { mutableStateOf<String?>(null) }
    val all by mine.all.collectAsStateWithLifecycle()
    LaunchedEffect(task, open?.id) {
        if (task == null) about = null else if (open != null) about = open.id
    }
    // It went while this was open.
    val went = about != null && (task == ShelfTask.Audience || task == ShelfTask.Rename || task == ShelfTask.Delete) && all?.none { it.id == about } == true
    LaunchedEffect(went) {
        if (!went) return@LaunchedEffect
        if (task != ShelfTask.Delete) problem = MyShelves.GONE
        close()
    }
    when (task) {
        ShelfTask.New -> ShelfNameSheet(null, now.shelves.map { it.name }, mine.notes, close) { name, _ -> mine.make(name) { library.openShelf(it.id) } }
        ShelfTask.Rename -> if (open != null) {
            ShelfNameSheet(open, now.shelves.filter { it.id != open.id }.map { it.name }, mine.notes, close) { name, description -> mine.change(open.id, name, description) }
        }
        ShelfTask.Audience -> if (open != null) ShelfAudienceSheet(open, isSeenBy, mine.notes, close) { mine.show(open.id, it) }
        ShelfTask.Delete -> if (open != null) {
            Question("Delete “${open.name}”?", "Delete shelf", {
                library.openShelf(null)
                scope.launch {
                    val failed = mine.remove(open.id) as? Outcome.Failed ?: return@launch
                    problem = failed.words
                    library.reopenShelf(open.id)
                }
            }, message = "Its books stay in your library.", close = close)
        }
        ShelfTask.Order -> ArrangeShelves(now.shelves, mine, close)
        null -> {}
    }
    problem?.let { Problem(it) { problem = null } }
}
