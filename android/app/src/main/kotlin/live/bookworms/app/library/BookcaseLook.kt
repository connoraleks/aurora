package live.bookworms.app.library

import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.widthIn
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.saveable.listSaver
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.semantics.LiveRegionMode
import androidx.compose.ui.semantics.clearAndSetSemantics
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.semantics.liveRegion
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import live.bookworms.app.design.AppSheet
import live.bookworms.app.design.Choices
import live.bookworms.app.design.Hint
import live.bookworms.app.design.OutlinedChoice
import live.bookworms.app.design.SheetAction
import live.bookworms.app.design.ShelfFace
import live.bookworms.app.design.ShelfSample
import live.bookworms.app.design.ShelfStyles
import live.bookworms.app.design.Stars
import live.bookworms.app.design.Theme
import live.bookworms.app.design.ThinName
import live.bookworms.app.design.rememberSaving
import live.bookworms.rules.SecondLine
import live.bookworms.rules.ShelfBack
import live.bookworms.rules.ShelfEdge
import live.bookworms.rules.ShelfLabel
import live.bookworms.rules.ShelfLook
import live.bookworms.rules.ShelfStyle

private const val RATING = 9

/** The parts of a look, as they're kept while the phone turns. */
private val asKeys = listSaver<ShelfLook?, String>({ look -> look?.let { listOf(it.style.key, it.back.key, it.edge.key) }.orEmpty() }, { it.takeIf { it.isNotEmpty() }?.let { (style, back, edge) -> ShelfLook.of(style, back, edge) } })

/** The boards your books stand on, their front and what's behind them, saved together ("Bookcase look" on the iPhone). */
@Composable
internal fun BookcaseLook(looks: ShelfLooks, notes: Notes, close: () -> Unit) {
    val now by looks.look.collectAsStateWithLifecycle()
    val saving = rememberSaving("bookcase look")
    // Null until something was changed, so what the account has can still come in.
    var changed by rememberSaveable(stateSaver = asKeys) { mutableStateOf(null) }
    val look = changed ?: now
    val unsaved = look != now
    fun change(to: ShelfLook) {
        changed = to
        saving.told()
    }
    fun save() = saving.run { looks.save(look) }
    AppSheet(
        "Bookcase look",
        close = {
            saving.left(notes::show)
            close()
        },
        unsaved = unsaved, done = saving.done(unsaved), action = SheetAction("Save", saving.busy, ::save), save = ::save,
    ) {
        (saving.answer as? Outcome.Failed)?.let { Text(it.words, Modifier.semantics { liveRegion = LiveRegionMode.Assertive }, color = Theme.colors.danger, style = Theme.callout) }
        ShelfSample(look, Modifier.fillMaxWidth().clearAndSetSemantics {}, if (look.edge == ShelfEdge.Labels) sample("Book title") else null, start = true)
        Part("Shelf style") { ShelfStyles(look.style, across = 5) { change(look.copy(style = it)) } }
        if (look.style == ShelfStyle.None) return@AppSheet
        Part("Shelf edge", "Labels put each book’s title and stars on the shelf. Thin shelves show one thing below every book: its rating, with progress for what you’re reading, or its name.") {
            Choices("Shelf edge", ShelfEdge.entries, if (Theme.largeText) 1 else 3) { edge, room ->
                OutlinedChoice(edge.label, edge == look.edge, { change(look.copy(edge = edge)) }, room) { Edge(look.style, edge) }
            }
        }
        Part("Shelf back", "What’s behind your books, so pale ones stand out. Blur follows your background color, and Color your cards.") {
            Choices("Shelf back", ShelfBack.entries, 2) { back, room ->
                OutlinedChoice(back.label, back == look.back, { change(look.copy(back = back)) }, room) { ShelfSample(ShelfLook(look.style, back), Modifier.fillMaxWidth().padding(horizontal = 8.dp)) }
            }
        }
    }
}

private fun sample(title: String) = ShelfLabel(null, title, SecondLine.Stars(RATING), null)

/** A shelf with this edge, and what goes under it. */
@Composable
private fun Edge(style: ShelfStyle, edge: ShelfEdge) = Column(Modifier.widthIn(max = 140.dp), Arrangement.spacedBy(8.dp)) {
    val look = ShelfLook(style, ShelfBack.None, edge)
    ShelfSample(look, Modifier.fillMaxWidth(), if (edge == ShelfEdge.Labels) sample("Dune") else null)
    val face = ShelfFace.of(look, LocalDensity.current.fontScale) ?: return@Column
    when (edge) {
        ShelfEdge.Labels -> Unit
        ShelfEdge.Thin -> Stars(RATING, Modifier.padding(start = 6.dp), size = 10.dp)
        ShelfEdge.Names -> Box(Modifier.padding(start = 6.dp)) { ThinName(face, null, "Dune", null) }
    }
}

@Composable
private fun Part(name: String, about: String? = null, choices: @Composable () -> Unit) = Column(verticalArrangement = Arrangement.spacedBy(10.dp)) {
    Text(name, Modifier.semantics { heading() }, color = Theme.colors.ink, style = Theme.callout.copy(fontWeight = FontWeight.Medium))
    choices()
    if (about != null) Hint(about)
}
