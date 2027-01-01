package live.bookworms.app.library

import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.BoxWithConstraints
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.FlowRow
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.layout.wrapContentHeight
import androidx.compose.foundation.selection.selectableGroup
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.DisposableEffect
import androidx.compose.runtime.getValue
import androidx.compose.ui.Modifier
import androidx.compose.ui.semantics.LiveRegionMode
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.liveRegion
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import live.bookworms.app.R
import live.bookworms.app.design.ActionRow
import live.bookworms.app.design.AppSheet
import live.bookworms.app.design.Hint
import live.bookworms.app.design.PickChip
import live.bookworms.app.design.RowDivider
import live.bookworms.app.design.Segments
import live.bookworms.app.design.SheetAction
import live.bookworms.app.design.ShelfStyles
import live.bookworms.app.design.SwitchRow
import live.bookworms.app.design.Theme
import live.bookworms.rules.BookKind
import live.bookworms.rules.Bookcase
import live.bookworms.rules.GroupBy
import live.bookworms.rules.ShelfOrder
import live.bookworms.rules.ShelfStyle

/** From this wide a name stands beside its choices: the five statuses fit in a line there. */
internal val BesideChoices = 550.dp

/** Which books show, and how. Each choice applies at once, behind the sheet. */
@Composable
internal fun LibraryOptions(now: LibraryView, model: LibraryModel, looks: ShelfLooks, bookcase: () -> Unit, close: () -> Unit) {
    val style = looks.look.collectAsStateWithLifecycle().value.style
    val problem by looks.problem.collectAsStateWithLifecycle()
    val filtered = now.filterName != null
    DisposableEffect(looks) {
        looks.told()
        onDispose(looks::told)
    }
    AppSheet("Filter and view", close, way = "Close", action = if (filtered) SheetAction("Clear filter") { model.status(null); model.kind(null); model.tag(null) } else null) {
        BoxWithConstraints(Modifier.fillMaxWidth()) {
            val beside = maxWidth >= BesideChoices && !Theme.largeText
            Column(verticalArrangement = Arrangement.spacedBy(if (beside) 14.dp else 20.dp)) {
                Group("Status", beside) {
                    PickChip("Any", now.status == null, { model.status(null) })
                    for (status in Bookcase.statuses) PickChip(Bookcase.title(status), status == now.status, { model.status(status) })
                }
                if (now.offersKind) {
                    Group("Type", beside) {
                        PickChip("Both", now.kind == null, { model.kind(null) })
                        for (kind in BookKind.entries) PickChip(kind.label, kind == now.kind, { model.kind(kind) })
                    }
                }
                if (now.tags.isNotEmpty()) {
                    Group("Your tags", beside) {
                        PickChip("Any", now.tag == null, { model.tag(null) })
                        for (tag in now.tags) PickChip(tag.tag, tag.tag == now.tag, { model.tag(tag.tag) }, count = tag.books)
                    }
                }
                RowDivider()
                Named("Show as", beside) { Segments("Show as", Layout.entries, now.layout, { it.label }, Modifier.widthIn(max = 420.dp), pick = model::show) }
                // A list has no boards.
                val boards = now.layout != Layout.List
                if (boards) {
                    Named("Shelf style", beside) {
                        Column(Modifier.widthIn(max = 480.dp), Arrangement.spacedBy(8.dp)) {
                            ShelfStyles(style, across = 5, pick = looks::pick)
                            problem?.let { Text(it, Modifier.semantics { liveRegion = LiveRegionMode.Assertive }, color = Theme.colors.danger, style = Theme.callout) }
                        }
                    }
                }
                ActionRow(R.drawable.shelves, "Bookcase look", if (boards && style != ShelfStyle.None) "Shelf edge, back and keepsakes" else "Shelf style and keepsakes", onClick = bookcase)
                RowDivider()
                val shelf = now.shelf
                if (now.whole) Group("Group by", beside) { for (by in GroupBy.entries) PickChip(by.label, by == now.arrangement.by, { model.group(by) }) }
                val orders = now.arrangement.by.orders
                if (now.loan != null) {
                    // It has one order: who has them first, then what's home.
                } else if (shelf != null) {
                    Group("Sort by", beside) { for (order in ShelfOrder.entries) PickChip(order.label, order == shelf.order, { model.sortShelf(order) }) }
                } else if (orders.isEmpty()) {
                    Named("Sort by", beside) { Hint("Each series is in reading order.", Modifier.heightIn(min = 48.dp).wrapContentHeight()) }
                } else {
                    Group("Sort by", beside) { for (order in orders) PickChip(order.label, order == now.arrangement.order, { model.sort(order) }) }
                }
                if (now.sections.any { now.arranges(it) && it.on.size > 1 }) Hint("Hold a book and drag it to its place, or pick “Move in My order…” in its menu.")
                if (now.loan == null && (shelf == null || now.picked == null)) RowDivider()
                if (now.whole) SwitchRow("Stack series", "Each series shows as one stack", now.arrangement.stackSeries, model::stackSeries)
                if (now.picked == null) {
                    ActionRow(R.drawable.select, "Select books", "Move, shelve or stack several at once") {
                        close()
                        model.select()
                    }
                }
            }
        }
    }
}

/** Choices of which one is picked, as many in a line as fit. */
@Composable
internal fun Group(name: String, beside: Boolean, choices: @Composable () -> Unit) = Named(name, beside) {
    FlowRow(Modifier.semantics { contentDescription = name }.selectableGroup(), horizontalArrangement = Arrangement.spacedBy(8.dp), verticalArrangement = Arrangement.spacedBy(8.dp)) { choices() }
}

@Composable
internal fun Named(name: String, beside: Boolean, content: @Composable () -> Unit) {
    val label = @Composable { modifier: Modifier -> Text(name, modifier, color = Theme.colors.inkMuted, style = Theme.callout.copy(fontWeight = FontWeight.Medium)) }
    if (beside) {
        Row(horizontalArrangement = Arrangement.spacedBy(12.dp)) {
            label(Modifier.width(84.dp).padding(top = 14.dp))
            Box(Modifier.weight(1f)) { content() }
        }
    } else {
        Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
            label(Modifier)
            content()
        }
    }
}
