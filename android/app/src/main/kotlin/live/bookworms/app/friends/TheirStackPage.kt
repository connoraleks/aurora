package live.bookworms.app.friends

import androidx.compose.foundation.layout.padding
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.remember
import androidx.compose.ui.Modifier
import androidx.compose.ui.unit.dp
import androidx.lifecycle.Lifecycle
import androidx.lifecycle.compose.LocalLifecycleOwner
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import androidx.lifecycle.repeatOnLifecycle
import live.bookworms.app.data.ShelfRow
import live.bookworms.app.data.TheirReading
import live.bookworms.app.design.EmptyNote
import live.bookworms.app.design.LocalShelfLook
import live.bookworms.app.design.SmallPill
import live.bookworms.app.design.Theme
import live.bookworms.app.design.Waiting
import live.bookworms.app.library.Layout
import live.bookworms.app.library.LocalTheirs
import live.bookworms.app.library.Old
import live.bookworms.app.library.OutOfDate
import live.bookworms.app.library.SectionView
import live.bookworms.app.library.ShelfDoors
import live.bookworms.app.library.Standing
import live.bookworms.app.library.WhenSlow
import live.bookworms.app.library.line
import live.bookworms.app.library.seriesShelf
import live.bookworms.app.library.shelfBooks
import live.bookworms.app.library.shelfRoom
import live.bookworms.app.library.shelves
import live.bookworms.app.library.stackShelf
import live.bookworms.app.search.CatalogMoves
import live.bookworms.app.shell.GridPage
import live.bookworms.app.shell.TheirStackKey
import live.bookworms.rules.ShelfLook
import live.bookworms.rules.Stacks
import live.bookworms.rules.Words

/**
 * A stack in somebody's bookcase, or what they're reading now (ProfileStackView on the iPhone). It's
 * there to look at: their stacks are theirs to change. A book that's also your [own] has the menu of your copy.
 */
@Composable
internal fun TheirStackPage(key: TheirStackKey, model: PersonModel, own: (bookId: String) -> ShelfRow?, book: (bookId: String) -> Unit, back: () -> Unit) {
    val known by model.page.collectAsStateWithLifecycle()
    val view by model.view.collectAsStateWithLifecycle()
    val palettes by model.palettes.collectAsStateWithLifecycle()
    val life = LocalLifecycleOwner.current
    LaunchedEffect(model, life) {
        model.show(key.layout)
        life.repeatOnLifecycle(Lifecycle.State.RESUMED) { model.load() }
    }
    val who = known.who
    val reading = known.reading
    LaunchedEffect(reading) { if (key.layout == Layout.Spines) model.findColors() }
    val bindery = view?.bindery
    val on = remember(key, reading, bindery) { reading?.let(key::shelf)?.let { bindery?.bind(it) ?: it } }
    Shown(model.store)
    val lists by model.store.lists.collectAsStateWithLifecycle()
    val friend = who?.person?.takeIf { lists?.standing(it.id) is Standing.Friend }
    CompositionLocalProvider(LocalShelfLook provides (reading?.bookcase?.look ?: ShelfLook()), LocalTheirs provides giveable(model, friend, own)) {
        val room = shelfRoom(palettes)
        GridPage(back, key.title(reading, on), again = { model.load() }) { width ->
            when {
                known.gone -> line("gone") { EmptyNote("Profile not found", "They may have changed their username.") }
                who != null && !who.seesShelf -> line("not shared") { Said("${Words.possessive(who.person.displayName)} library isn't shared with you.") }
                reading == null && known.old != null -> line("failed") { EmptyNote("Couldn't load these books", if (known.old == Old.Offline) "You're not connected." else null) { SmallPill("Try again", model::again) } }
                reading == null -> line("waiting") { WhenSlow { Waiting("Loading these books") } }
                else -> {
                    known.old?.let { line("old") { OutOfDate(it, Modifier.padding(bottom = 8.dp), whose = if (who?.person?.let(model::isYours) == true) "your" else "their") } }
                    if (on == null) {
                        line("empty") { if (key.isReading) EmptyNote("Nothing open right now.") else EmptyNote("This stack is empty.", "Its books may have moved.") }
                    } else {
                        on.summary?.let { line("summary") { Text(it, Modifier.padding(bottom = 10.dp), color = Theme.colors.inkMuted, style = Theme.callout) } }
                        shelves(listOf(on), key.layout, room(width), CatalogMoves.None, ShelfDoors(book), named = on.summary == null && !key.isReading)
                    }
                }
            }
        }
    }
}

private val TheirStackKey.isReading get() = stackId == null && series == null

private fun TheirStackKey.title(reading: TheirReading?, on: SectionView?): String = when {
    stackId != null -> reading?.stacks?.get(stackId) ?: "Stack"
    series != null -> on?.title ?: "Series"
    else -> "Reading now"
}

private fun TheirStackKey.shelf(reading: TheirReading): SectionView? = when {
    stackId != null -> {
        val byId = reading.seen.associateBy { it.id }
        val books = Stacks.order(reading.seen.filter { it.stackId == stackId }.shelfBooks()).map { byId.getValue(it.id) }
        stackShelf(books, undated = if (reading.bookcase.arranged.showDates) "Read, date unknown" else "Read")
    }
    series != null -> seriesShelf(reading.seen, series, kind, emptyList())
    else -> reading.seen.filter { it.status == "reading" }.takeIf { it.isNotEmpty() }?.let { books -> SectionView("reading", "Reading now", Words.counted(books.size, "book"), books.map(::Standing)) }
}
