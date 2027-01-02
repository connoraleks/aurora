package live.bookworms.app.library

import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.FlowRow
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.foundation.text.input.clearText
import androidx.compose.foundation.text.input.rememberTextFieldState
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.focus.FocusRequester
import androidx.compose.ui.focus.focusRequester
import androidx.compose.ui.semantics.LiveRegionMode
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.liveRegion
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.input.ImeAction
import androidx.compose.ui.text.style.TextDecoration
import androidx.compose.ui.unit.dp
import live.bookworms.app.R
import live.bookworms.app.design.Chevron
import live.bookworms.app.design.ClearButton
import live.bookworms.app.design.EmptyNote
import live.bookworms.app.design.GlassField
import live.bookworms.app.design.GlassPanel
import live.bookworms.app.design.LocalIconMetrics
import live.bookworms.app.design.PillButton
import live.bookworms.app.design.PillKind
import live.bookworms.app.design.RoundButton
import live.bookworms.app.design.Segments
import live.bookworms.app.design.TextButton
import live.bookworms.app.design.TextIcon
import live.bookworms.app.design.Theme
import live.bookworms.app.settings.SettingsGear
import live.bookworms.app.shell.PageTitle
import live.bookworms.app.shell.Tab.Search
import live.bookworms.rules.BookKind
import live.bookworms.rules.Comics
import live.bookworms.rules.OwnShelves
import live.bookworms.rules.ShelfOrder
import live.bookworms.rules.Words

/** The Library's name, the way to add to it, and its two halves. None of it is for now while you're [picking] books. */
@Composable
internal fun Head(discovering: Boolean, turn: (Boolean) -> Unit, picking: Boolean = false, add: String = "Add a book", find: () -> Unit) = Column(verticalArrangement = Arrangement.spacedBy(14.dp)) {
    Row(horizontalArrangement = Arrangement.spacedBy(12.dp), verticalAlignment = Alignment.CenterVertically) {
        PageTitle(if (picking) "Select books" else "Library", Modifier.weight(1f))
        // As high with it as without.
        if (picking) Box(Modifier.height(LocalIconMetrics.current.round)) else RoundButton(R.drawable.plus, add, find, filled = true)
        if (!picking) SettingsGear()
    }
    Segments("What the Library shows", listOf(false, true), discovering, { if (it) "Discover" else "My books" }, Modifier.widthIn(max = 420.dp), enabled = !picking, pick = turn)
}

/** Books of an import that were matched by title alone. */
@Composable
internal fun ToCheck(count: Int, open: () -> Unit) {
    val shape = RoundedCornerShape(18.dp)
    GlassPanel(Modifier.padding(top = 14.dp).fillMaxWidth().clip(shape).clickable(role = Role.Button, onClick = open), corner = 18.dp, padding = 14.dp) {
        Row(horizontalArrangement = Arrangement.spacedBy(10.dp), verticalAlignment = Alignment.CenterVertically) {
            TextIcon(R.drawable.info, 20.dp, Theme.colors.accent)
            Text(if (count == 1) "1 imported book to check" else "${Words.formatCount(count)} imported books to check", Modifier.weight(1f), color = Theme.colors.ink, style = Theme.callout.copy(fontWeight = FontWeight.Medium))
            Chevron()
        }
    }
}

/** Which shelf is open and how many books it holds, or the search box in its place while there are [words], and the options. */
@Composable
internal fun Tools(now: LibraryView, words: String?, model: LibraryModel, options: () -> Unit, page: (shelfId: String) -> Unit, shelf: (ShelfTask) -> Unit, submit: () -> Unit) {
    // Ready to type once you open it, and not when it only comes back.
    var opened by remember { mutableStateOf(false) }
    Row(Modifier.padding(top = 16.dp).fillMaxWidth(), horizontalArrangement = Arrangement.spacedBy(8.dp), verticalAlignment = Alignment.CenterVertically) {
        if (words == null) {
            ShelfMenu(now, model::openShelf, model::openLoans, page, shelf, Modifier.weight(1f))
            RoundButton(R.drawable.tab_search, "Search your library", {
                opened = true
                model.search("")
            })
        } else {
            SearchBox(words, now.openName?.let { "Search $it" } ?: "Search your books", model::search, focused = opened, { opened = false }, submit, Modifier.weight(1f))
            RoundButton(R.drawable.close, "Close search", model::closeSearch)
        }
        val filter = now.filterName
        RoundButton(
            R.drawable.tune, "Filter and view", options, value = listOfNotNull(filter?.let { "Showing $it" }, listOfNotNull(now.layout.label, if (now.whole) "grouped by ${now.arrangement.by.label.lowercase()}" else now.shelf?.order?.label?.lowercase()).joinToString()).joinToString(". "), filled = filter != null,
        )
    }
}

@Composable
private fun SearchBox(words: String, label: String, search: (String) -> Unit, focused: Boolean, began: () -> Unit, submit: () -> Unit, modifier: Modifier) {
    val text = rememberTextFieldState(words)
    val focus = remember { FocusRequester() }
    LaunchedEffect(Unit) {
        if (focused) focus.requestFocus()
        began()
    }
    GlassField(
        text, label, Modifier.focusRequester(focus), name = "$label by title, author or series",
        keyboard = KeyboardOptions(autoCorrectEnabled = false, imeAction = ImeAction.Search),
        onChange = { search(text.text.toString()) }, onSubmit = submit,
        end = {
            if (text.text.isNotEmpty()) {
                ClearButton {
                    text.clearText()
                    focus.requestFocus()
                }
            }
        },
        around = modifier,
    )
}

/** What leaves some of your books out, or which order they're in, with the one way back. */
@Composable
internal fun Narrowing(now: LibraryView, model: LibraryModel) {
    val offer = now.offer
    val order = now.shelf?.order?.note?.takeIf { now.total > 1 }
    when {
        now.narrowed -> Way(now.note, "Clear", model::clear)
        offer != null -> Way(offer.why, offer.button) { model.arrange(offer.arrangement) }
        order != null -> Way(order, OwnShelves.USE_MINE) { model.sortShelf(ShelfOrder.Mine) }
    }
}

@Composable
internal fun Way(words: String, button: String, back: () -> Unit) = FlowRow(Modifier.padding(top = 4.dp), horizontalArrangement = Arrangement.spacedBy(10.dp), itemVerticalAlignment = Alignment.CenterVertically) {
    Text(words, Modifier.semantics { liveRegion = LiveRegionMode.Polite }, color = Theme.colors.inkMuted, style = Theme.callout)
    TextButton(button, back, color = Theme.colors.ink, style = Theme.callout.copy(fontWeight = FontWeight.SemiBold, textDecoration = TextDecoration.Underline))
}

/** None of your books are what you asked for. */
@Composable
internal fun NothingMatches(now: LibraryView, find: (String) -> Unit) = Box(Modifier.padding(top = 10.dp)) {
    if (now.shelf != null && now.total == 0) {
        EmptyNote("No books on this shelf yet.")
    } else if (now.whole && now.query.isEmpty() && now.status == null && now.tag == null) {
        EmptyNote("No ${if (now.kind == BookKind.Comics) "comics" else "books"} here yet.")
    } else {
        EmptyNote("Nothing ${if (now.whole) "in your library" else "on this shelf"} matches.", "Try clearing the filter.".takeIf { now.filterName != null }, now.query.ifEmpty { null }?.let { words -> { PillButton("Search everything for “$words”", { find(words) }, kind = PillKind.Secondary) } })
    }
}
