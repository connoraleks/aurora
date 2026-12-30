package live.bookworms.app.library

import androidx.annotation.DrawableRes
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.BoxWithConstraints
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.Icon
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.alpha
import androidx.compose.ui.draw.clip
import androidx.compose.ui.res.painterResource
import androidx.compose.ui.semantics.LiveRegionMode
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.liveRegion
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import androidx.lifecycle.ViewModelStoreOwner
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import androidx.lifecycle.viewmodel.compose.viewModel
import live.bookworms.app.R
import live.bookworms.app.design.Beside
import live.bookworms.app.design.Choice
import live.bookworms.app.design.ChoiceMenu
import live.bookworms.app.design.OnCard
import live.bookworms.app.design.PillButton
import live.bookworms.app.design.PillKind
import live.bookworms.app.design.Problem
import live.bookworms.app.design.Question
import live.bookworms.app.design.Saving
import live.bookworms.app.design.TextButton
import live.bookworms.app.design.Theme
import live.bookworms.app.design.floating
import live.bookworms.rules.Bookcase
import live.bookworms.rules.Format
import live.bookworms.rules.Words

/** What the bar opened. */
private enum class Opened { Move, Shelf, More }

internal class Several : Saving() {
    /** The copies a new shelf was made for, once it's there. */
    var made by mutableStateOf<Set<String>?>(null)
}

/**
 * What's being done with the books you picked. It goes on while the phone turns, and once you
 * stopped picking: then a note says what failed, and picking again starts afresh.
 */
@Composable
internal fun rememberSeveral(account: ViewModelStoreOwner, picking: Boolean, notes: Notes): Several = viewModel(account, "several books") { Several() }.also { saving ->
    LaunchedEffect(saving, picking) { if (!picking) saving.left(notes::show) }
}

/**
 * Floats over the tabs while you're picking books in the Library: how many you picked, and what can
 * be done with all of them (SelectionBar on the iPhone). When that worked, the picking is over.
 */
@Composable
internal fun SelectionBar(library: LibraryModel, shelf: ShelfModel, mine: MyShelves, stacks: StackStore, actions: BookActions, saving: Several, modifier: Modifier = Modifier) = OnCard {
    val view by library.view.collectAsStateWithLifecycle()
    val books by shelf.books.collectAsStateWithLifecycle()
    val picked = view?.picked.orEmpty()
    val rows = remember(books, picked) { books.orEmpty().filter { it.id in picked } }
    var opened by remember { mutableStateOf<Opened?>(null) }
    val shelves by mine.all.collectAsStateWithLifecycle()
    var names by rememberSaveable { mutableStateOf(false) }
    var asks by rememberSaveable { mutableStateOf(false) }
    var problem by rememberSaveable { mutableStateOf<String?>(null) }
    LaunchedEffect(saving.answer) {
        when (val answer = saving.answer) {
            Outcome.Saved -> library.done()
            is Outcome.Failed -> problem = answer.words
            else -> return@LaunchedEffect
        }
        saving.told()
    }
    // The new shelf is there. The picking ends once its sheet has gone, unless you picked others since.
    LaunchedEffect(saving.made, names) {
        val made = saving.made ?: return@LaunchedEffect
        if (names) return@LaunchedEffect
        if (made == picked) library.done()
        saving.made = null
    }
    val ready = rows.isNotEmpty() && !saving.busy
    fun move(status: String, says: String = Bookcase.title(status)) = Choice(says) { saving.run { actions.moveAll(rows, status) } }
    fun stack() {
        // What can't be one stack stays picked.
        stacks.refuses(rows)?.let { return actions.notes.show(it) }
        saving.run { stacks.stack(rows) }
    }
    fun format(format: Format?, first: Boolean) = Choice(format?.label ?: "Not set", apart = format == null, under = "Format".takeIf { first }) { saving.run { actions.setFormats(rows, format) } }

    val many = @Composable { room: Modifier ->
        Row(room, verticalAlignment = Alignment.CenterVertically) {
            BarButton(R.drawable.close, "Stop selecting", true, library::done)
            Text(
                if (rows.isEmpty()) "None selected" else "${Words.formatCount(rows.size)} selected",
                Modifier.weight(1f).padding(horizontal = 4.dp).semantics { liveRegion = LiveRegionMode.Polite }, style = Theme.body.copy(fontWeight = FontWeight.SemiBold),
            )
            if (view?.shown != 0) TextButton(if (view?.allPicked == true) "Select none" else "Select all", library::pickAll, Modifier.padding(horizontal = 8.dp), enabled = !saving.busy, color = Theme.colors.ink, style = Theme.callout.copy(fontWeight = FontWeight.SemiBold))
        }
    }
    val ways = @Composable { room: Modifier, worded: Boolean ->
        val all = shelves.orEmpty()
        val onto = all.map { on -> Choice(on.name) { saving.run { mine.put(on, rows.map { it.id }, tell = true) } } } + Choice(ShelfMoves.NEW, R.drawable.plus, apart = all.isNotEmpty()) { names = true }
        Row(room, horizontalArrangement = Arrangement.spacedBy(4.dp), verticalAlignment = Alignment.CenterVertically) {
            Beside(Modifier.weight(1f), gap = 4.dp, equal = true) {
                Box {
                    PillButton("Move to…", { opened = Opened.Move }, Modifier.fillMaxWidth(), enabled = ready, working = saving.busy, sides = 10.dp)
                    ChoiceMenu(opened == Opened.Move, { opened = null }, listOf(move("reading"), move("want_to_read"), move("finished", "Read, date unknown"), move("did_not_finish")))
                }
                if (worded) Box {
                    PillButton(ShelfMoves.ADD, { opened = Opened.Shelf }, Modifier.fillMaxWidth(), PillKind.Secondary, enabled = ready && shelves != null, sides = 10.dp)
                    ChoiceMenu(opened == Opened.Shelf, { opened = null }, onto)
                }
            }
            if (!worded) Box {
                BarButton(R.drawable.shelves, ShelfMoves.ADD, ready && shelves != null) { opened = Opened.Shelf }
                ChoiceMenu(opened == Opened.Shelf, { opened = null }, onto)
            }
            Box {
                BarButton(R.drawable.more, "More for these books", ready) { opened = Opened.More }
                val alone = rows.size < 2
                val together = Choice("Stack", R.drawable.stack, note = "Pick two or more books first".takeIf { alone }, enabled = !alone, pick = ::stack)
                ChoiceMenu(opened == Opened.More, { opened = null }, listOf(together) + (Format.entries + null).mapIndexed { i, it -> format(it, i == 0) })
            }
            BarButton(R.drawable.remove, "Remove from library", ready) { asks = true }
        }
    }
    BoxWithConstraints(modifier) {
        val shape = RoundedCornerShape(26.dp)
        val card = Modifier.fillMaxWidth().floating(shape).padding(6.dp)
        if (maxWidth >= OneLine && !Theme.largeText) {
            val worded = maxWidth >= Worded
            Row(card, horizontalArrangement = Arrangement.spacedBy(8.dp), verticalAlignment = Alignment.CenterVertically) {
                many(Modifier.weight(1f))
                ways(Modifier.weight(if (worded) 1.35f else 1f), worded)
            }
        } else {
            Column(card, verticalArrangement = Arrangement.spacedBy(4.dp)) {
                many(Modifier)
                ways(Modifier, true)
            }
        }
    }

    if (asks) {
        Question(
            "Remove ${Words.counted(rows.size, "book")} from your library?", "Remove", { saving.run { actions.removeAll(rows) } },
            message = "Their progress history, ratings and reviews go too.",
        ) { asks = false }
    }
    if (names) {
        ShelfNameSheet(null, shelves.orEmpty().map { it.name }, mine.notes, close = { names = false }) { name, _ ->
            val all = rows.map { it.id }
            mine.make(name, with = all, tell = true) { saving.made = all.toSet() }
        }
    }
    problem?.let { Problem(it) { problem = null } }
}

/** From here all of it stands in one line. */
private val OneLine = 500.dp

/** And from here with "Add to shelf…" in words. */
private val Worded = 620.dp

@Composable
private fun BarButton(@DrawableRes icon: Int, says: String, enabled: Boolean, act: () -> Unit) = Box(
    Modifier.size(48.dp).clip(CircleShape).clickable(enabled = enabled, role = Role.Button, onClick = act).semantics { contentDescription = says }.alpha(if (enabled) 1f else 0.6f),
    contentAlignment = Alignment.Center,
) { Icon(painterResource(icon), null, Modifier.size(24.dp), tint = Theme.colors.ink) }
