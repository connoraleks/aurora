package live.bookworms.app.library

import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.relocation.BringIntoViewRequester
import androidx.compose.foundation.relocation.bringIntoViewRequester
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.saveable.listSaver
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.ColorFilter
import androidx.compose.ui.graphics.ColorMatrix
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.semantics.LiveRegionMode
import androidx.compose.ui.semantics.clearAndSetSemantics
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.liveRegion
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import live.bookworms.app.design.AppSheet
import live.bookworms.app.design.Beside
import live.bookworms.app.design.Choices
import live.bookworms.app.design.FormPart
import live.bookworms.app.design.Hint
import live.bookworms.app.design.KeepsakeFace
import live.bookworms.app.design.OutlinedChoice
import live.bookworms.app.design.Part
import live.bookworms.app.design.SheetAction
import live.bookworms.app.design.ShelfFace
import live.bookworms.app.design.ShelfSample
import live.bookworms.app.design.ShelfStyles
import live.bookworms.app.design.Stars
import live.bookworms.app.design.TextButton
import live.bookworms.app.design.Theme
import live.bookworms.app.design.ThinName
import live.bookworms.app.design.rememberSaving
import live.bookworms.rules.Keepsake
import live.bookworms.rules.Keepsakes
import live.bookworms.rules.SecondLine
import live.bookworms.rules.ShelfBack
import live.bookworms.rules.ShelfEdge
import live.bookworms.rules.ShelfLabel
import live.bookworms.rules.ShelfLook
import live.bookworms.rules.ShelfStyle
import live.bookworms.rules.Words

private const val RATING = 9

/** The parts of a look, as they're kept while the phone turns. */
private val asKeys = listSaver<ShelfLook?, String>({ look -> look?.let { listOf(it.style.key, it.back.key, it.edge.key) }.orEmpty() }, { it.takeIf { it.isNotEmpty() }?.let { (style, back, edge) -> ShelfLook.of(style, back, edge) } })

/** "Oak, 2 keepsakes". */
internal val ShelfLook.words: String get() = listOfNotNull(style.label, Words.counted(keepsakes.size, "keepsake").takeIf { keepsakes.isNotEmpty() }).joinToString(", ")

/** The boards your books stand on, their front, what's behind them and the keepsakes among them, saved together ("Bookcase look" on the iPhone). */
@Composable
internal fun BookcaseLook(looks: ShelfLooks, notes: Notes, close: () -> Unit) {
    val now by looks.look.collectAsStateWithLifecycle()
    val earned by looks.earned.collectAsStateWithLifecycle()
    val saving = rememberSaving("bookcase look")
    // Null until something was changed, so what the account has can still come in.
    var changed by rememberSaveable(stateSaver = asKeys) { mutableStateOf(null) }
    // The same for which keepsakes are out. Where they stand is changed on the shelves.
    var out by rememberSaveable { mutableStateOf<List<Keepsake>?>(null) }
    // Those that were out when you last changed them, so what another device does meanwhile isn't undone.
    var before by rememberSaveable { mutableStateOf(emptyList<Keepsake>()) }
    val look = (changed ?: now).copy(keepsakes = out?.let { Keepsakes.shown(now.keepsakes, before, it) } ?: now.keepsakes, spots = now.spots)
    val unsaved = look != now
    fun change(to: ShelfLook) {
        changed = to
        saving.told()
    }
    fun setOut(keepsakes: List<Keepsake>) {
        out = keepsakes
        before = now.keepsakes
        saving.told()
    }
    // A stamp you just got counts, so your account is asked each time this opens.
    var tries by remember { mutableIntStateOf(1) }
    var asked by remember { mutableIntStateOf(0) }
    var answered by remember { mutableStateOf(true) }
    LaunchedEffect(tries) {
        answered = looks.load()
        asked = tries
    }
    fun save() = saving.run { looks.save(look, before = now.keepsakes.takeIf { it != look.keepsakes }) }
    AppSheet(
        "Bookcase look",
        close = {
            saving.left(notes::show)
            close()
        },
        unsaved = unsaved, done = saving.done(unsaved), action = SheetAction("Save", saving.busy, run = ::save), save = ::save,
    ) {
        val still = !saving.busy
        FormPart(wrong = (saving.answer as? Outcome.Failed)?.words) { ShelfSample(look, Modifier.fillMaxWidth().clearAndSetSemantics {}, look.sampleLabel, start = true) }
        ShelfParts(look, still, ::change)
        val has = earned
        val again: @Composable (String) -> Unit = { Unasked(it, asked == tries) { tries++ } }
        if (has != null) SetOut(look.keepsakes, has, still, { if (!answered) again("Couldn't check for new keepsakes.") }, ::setOut)
        else if (asked > 0) Part("Keepsakes") { again("Couldn't load your keepsakes.") }
    }
}

/** What the shelves are made of: their boards, and unless there are none, the edge and what's behind the books. */
@Composable
internal fun ShelfParts(look: ShelfLook, still: Boolean = true, change: (ShelfLook) -> Unit) {
    Part("Shelf style") { ShelfStyles(look.style, across = 5, still) { change(look.copy(style = it)) } }
    if (look.style == ShelfStyle.None) return
    Part("Shelf edge", "Labels put each book’s title and stars on the shelf. Thin shelves show one thing below every book: its rating, with progress for what you’re reading, or its name.") {
        Choices("Shelf edge", ShelfEdge.entries, if (Theme.largeText) 1 else 3) { edge, room ->
            OutlinedChoice(edge.label, edge == look.edge, { change(look.copy(edge = edge)) }, room, still) { Edge(look.style, edge) }
        }
    }
    Part("Shelf back", "What’s behind your books and keepsakes, so pale ones stand out. Blur follows your background color, and Color your cards.") {
        Choices("Shelf back", ShelfBack.entries, 2) { back, room ->
            OutlinedChoice(back.label, back == look.back, { change(look.copy(back = back)) }, room, still) { ShelfSample(ShelfLook(look.style, back), Modifier.fillMaxWidth().padding(horizontal = 8.dp)) }
        }
    }
}

/** What stands on the edge of a sample, when its edge has labels. */
internal val ShelfLook.sampleLabel: ShelfLabel? get() = if (edge == ShelfEdge.Labels) sample("Book title") else null

/** Until your account says which stamps you have, there's nothing to choose from, or one you just got can be missing. */
@Composable
internal fun Unasked(words: String, enabled: Boolean, again: () -> Unit) {
    Beside(Modifier.fillMaxWidth()) {
        Text(words, Modifier.semantics { liveRegion = LiveRegionMode.Polite }, color = Theme.colors.inkMuted, style = Theme.callout)
        TextButton("Try again", again, enabled = enabled, color = Theme.colors.accent, style = Theme.callout.copy(fontWeight = FontWeight.SemiBold))
    }
}

/** Every keepsake there is. A tap sets one [out], or puts it away. Why it doesn't is said right under it. */
@Composable
private fun SetOut(out: List<Keepsake>, earned: List<Keepsake>, enabled: Boolean, unsure: @Composable () -> Unit, change: (List<Keepsake>) -> Unit) = Part(
    "Keepsakes", "Tap a keepsake to set it out, and again to put it away. Each finds a shelf of its own at the end of a section; tap one on your bookcase to see it up close or move it to another shelf.",
) {
    var refused by remember { mutableStateOf<Pair<Keepsake, String>?>(null) }
    Hint("${out.size} of ${Keepsakes.MOST} set out")
    unsure()
    Choices(
        "Keepsakes", Keepsake.entries, if (Theme.largeText) 1 else 2,
        under = { row -> refused?.takeIf { it.first in row }?.let { Why(it.second) } },
    ) { keepsake, room ->
        val has = keepsake in earned
        val at = out.indexOf(keepsake).takeIf { it >= 0 }?.plus(1)
        val from = if (has) "${keepsake.stampName} stamp" else "Not yet: ${keepsake.goal.lowercase()}"
        val tap = {
            when (val now = Keepsakes.toggled(out, keepsake, earned)) {
                is Keepsakes.Toggled.Out -> {
                    refused = null
                    change(now.keepsakes)
                }
                is Keepsakes.Toggled.Refused -> refused = keepsake to now.why
            }
        }
        OutlinedChoice(keepsake.label, at != null, tap, room.semantics { contentDescription = listOfNotNull(keepsake.label, from, at?.let { "Number $it on the shelf" }).joinToString() }, enabled, from) {
            Box(Modifier.fillMaxWidth(), Alignment.TopCenter) {
                KeepsakeFace(keepsake, Modifier.size(44.dp, 66.dp).then(if (has) Modifier else Modifier.graphicsLayer { alpha = 0.35f; colorFilter = gray }))
                if (at != null) Badge(at, Modifier.align(Alignment.TopEnd))
            }
        }
    }
}

/** Why a tap did nothing. It comes into view by itself. */
@Composable
private fun Why(words: String) {
    val view = remember { BringIntoViewRequester() }
    LaunchedEffect(words) { view.bringIntoView() }
    Text(words, Modifier.bringIntoViewRequester(view).semantics { liveRegion = LiveRegionMode.Polite }, color = Theme.colors.ink, style = Theme.callout)
}

private val gray = ColorFilter.colorMatrix(ColorMatrix().apply { setToSaturation(0f) })

/** Which one it is, on a filled circle that grows with the text. */
@Composable
private fun Badge(number: Int, modifier: Modifier) = Box(modifier.size(with(LocalDensity.current) { 20.sp.toDp() }).background(Theme.colors.ink, CircleShape), Alignment.Center) {
    Text("$number", color = Theme.card.surfaceRaised, style = Theme.footnote.copy(fontSize = 12.sp, lineHeight = 14.sp, fontWeight = FontWeight.SemiBold))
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
