package live.bookworms.app.friends

import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.BoxWithConstraints
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.lazy.grid.LazyGridScope
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.layout.layout
import androidx.compose.ui.unit.dp
import live.bookworms.app.R
import live.bookworms.app.data.Someone
import live.bookworms.app.design.AppSheet
import live.bookworms.app.design.CardAction
import live.bookworms.app.design.Choice
import live.bookworms.app.design.EmptyNote
import live.bookworms.app.design.GlassPanel
import live.bookworms.app.design.Hint
import live.bookworms.app.design.PickChip
import live.bookworms.app.design.RoundButton
import live.bookworms.app.design.RowDivider
import live.bookworms.app.design.Segments
import live.bookworms.app.design.SheetAction
import live.bookworms.app.design.SmallPill
import live.bookworms.app.design.Theme
import live.bookworms.app.design.Waiting
import live.bookworms.app.library.BesideChoices
import live.bookworms.app.library.Group
import live.bookworms.app.library.Layout
import live.bookworms.app.library.LibraryView
import live.bookworms.app.library.Named
import live.bookworms.app.library.NothingMatches
import live.bookworms.app.library.Old
import live.bookworms.app.library.ShelfDoors
import live.bookworms.app.library.ShelfPill
import live.bookworms.app.library.ShelfRoom
import live.bookworms.app.library.Way
import live.bookworms.app.library.WhenSlow
import live.bookworms.app.library.line
import live.bookworms.app.library.shelfChoices
import live.bookworms.app.library.shelves
import live.bookworms.app.search.CatalogMoves
import live.bookworms.rules.BookKind
import live.bookworms.rules.GroupBy
import live.bookworms.rules.LibraryArrangement
import live.bookworms.rules.ShelfOrder
import live.bookworms.rules.Words

/** Somebody's books on the shelves they chose, or why there are none. On your own page [privacy] leads to who sees them, and [arrange] to how. [room] is how those are built on a page this wide. */
internal fun LazyGridScope.theirBookcase(known: KnownPerson, who: Someone, view: LibraryView?, model: PersonModel, room: ShelfRoom, doors: PersonDoors, privacy: (() -> Unit)?, arrange: () -> Unit, options: () -> Unit) {
    val yours = privacy != null
    val whose = if (yours) "your" else Words.possessive(Words.firstName(who.person.displayName))
    val reading = known.reading
    line("bookcase") { PageTitle("${whose.replaceFirstChar(Char::uppercase)} bookcase", Modifier.padding(top = 8.dp, bottom = if (yours) 4.dp else 6.dp)) }
    if (privacy != null) line("seen by") {
        Column(Modifier.padding(bottom = 14.dp)) {
            Text("This is what people who can see your library see${if (reading == null || reading.bookcase.arranged.showDates) "" else ", without when you read each book"}.", color = Theme.colors.inkMuted, style = Theme.footnote)
            CardAction("Change who can see it", onClick = privacy)
            reading?.bookcase?.arranged?.let { SmallPill("How others see it: ${it.arrangement.said}", arrange, icon = R.drawable.squares) }
        }
    }
    when {
        !who.seesShelf -> line("not shared") { Said("${Words.possessive(who.person.displayName)} library isn't shared with you.") }
        reading == null && known.old != null -> line("failed") { EmptyNote(if (known.old == Old.Offline) "You're not connected. Connect to see ${if (yours) "your" else "their"} books." else "Couldn't load $whose library.") { SmallPill("Try again", model::again) } }
        reading == null || view == null -> line("waiting") { WhenSlow { Waiting("Loading ${if (yours) "your" else "their"} books") } }
        reading.books.isEmpty() -> line("empty") { Said("Nothing in the library yet.") }
        else -> {
            val all = if (view.kind == BookKind.Comics) "All comics" else "All books"
            line("tools") {
                Row(Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.spacedBy(8.dp), verticalAlignment = Alignment.CenterVertically) {
                    val shelf = view.shelf
                    ShelfPill(shelf?.name ?: all, if (shelf == null) view.books else view.shelves.first { it.id == shelf.id }.books, if (view.shelves.isEmpty()) emptyList() else view.shelfChoices(all, model::openShelf) + listOfNotNull(shelf?.let { Choice("Open this shelf's page", R.drawable.shelves, apart = true) { doors.shelf(it.id) } }), Modifier.weight(1f))
                    val kind = view.kind
                    RoundButton(R.drawable.tune, optionsName(view), options, value = listOfNotNull(kind?.let { "Showing ${it.label}" }, "${view.layout.label}, ${shelf?.order?.label?.lowercase() ?: grouped(view, yours).lowercase()}").joinToString(". "), filled = kind != null)
                }
            }
            view.kind?.let { kind -> line("note") { Way("${kind.label}: ${Words.counted(view.shown, "book")}", "Clear") { model.kind(null) } } }
            view.shelf?.description?.let { line("about") { Hint(it, Modifier.padding(vertical = 10.dp)) } }
            if (view.sections.isEmpty()) line("nothing") { NothingMatches(view) {} }
            // Whether a book is yours too, and what you may do with it then, its menu knows.
            shelves(view, room, CatalogMoves.None, ShelfDoors(doors.book, { doors.stack(it, view.kind, view.layout) }, fold = model::fold))
        }
    }
}

@Composable
internal fun Said(words: String) = GlassPanel(Modifier.fillMaxWidth()) { Hint(words) }

/** "Author · series stacked". */
private val LibraryArrangement.said get() = by.label + if (stackSeries) " · series stacked" else ""

private fun optionsName(view: LibraryView) = if (view.offersKind) "Filter and view" else "View"

private fun grouped(view: LibraryView, yours: Boolean) = "Grouped by ${if (view.arrangement.by == GroupBy.Shelves) "${if (yours) "your" else "their"} shelves" else view.arrangement.by.label.lowercase()}"

/** Which of somebody's books show, and how. How they're grouped is said on their page, not here. */
@Composable
internal fun TheirOptions(view: LibraryView, model: PersonModel, yours: Boolean, close: () -> Unit) =
    AppSheet(optionsName(view), close, way = "Close", action = if (view.kind != null) SheetAction("Clear filter") { model.kind(null) } else null) {
        BoxWithConstraints(Modifier.fillMaxWidth()) {
            val beside = maxWidth >= BesideChoices && !Theme.largeText
            Column(verticalArrangement = Arrangement.spacedBy(if (beside) 14.dp else 20.dp)) {
                if (view.offersKind) {
                    Group("Type", beside) {
                        PickChip("Both", view.kind == null, { model.kind(null) })
                        for (kind in BookKind.entries) PickChip(kind.label, kind == view.kind, { model.kind(kind) })
                    }
                    RowDivider()
                }
                Named("Show as", beside) { Segments("Show as", Layout.entries, view.layout, { it.label }, Modifier.widthIn(max = 420.dp), pick = model::show) }
                val shelf = view.shelf
                if (shelf == null) Hint(grouped(view, yours)) else Group("Sort by", beside) { for (order in ShelfOrder.entries - ShelfOrder.Mine) PickChip(order.label, order == shelf.order, { model.sort(order) }) }
            }
        }
    }
