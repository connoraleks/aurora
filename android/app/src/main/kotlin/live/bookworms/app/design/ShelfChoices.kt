package live.bookworms.app.design

import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.interaction.MutableInteractionSource
import androidx.compose.foundation.interaction.collectIsFocusedAsState
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.BoxWithConstraints
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.IntrinsicSize
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.aspectRatio
import androidx.compose.foundation.layout.defaultMinSize
import androidx.compose.foundation.layout.fillMaxHeight
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.selection.selectableGroup
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.Text
import androidx.compose.material3.ripple
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.remember
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.alpha
import androidx.compose.ui.draw.clip
import androidx.compose.ui.draw.drawBehind
import androidx.compose.ui.geometry.Rect
import androidx.compose.ui.geometry.toRect
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.clearAndSetSemantics
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.semantics.selected
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.rememberTextMeasurer
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.DpSize
import androidx.compose.ui.unit.dp
import live.bookworms.app.library.label
import live.bookworms.rules.Keepsake
import live.bookworms.rules.Mode
import live.bookworms.rules.ShelfBack
import live.bookworms.rules.ShelfEdge
import live.bookworms.rules.ShelfLabel
import live.bookworms.rules.ShelfLook
import live.bookworms.rules.ShelfStyle

private val Between = 8.dp
private val Inside = 6.dp

/** What there is to choose of one thing, under its [name], and what there is to say [about] it. */
@Composable
fun Part(name: String, about: String? = null, modifier: Modifier = Modifier, choices: @Composable () -> Unit) = Column(modifier, verticalArrangement = Arrangement.spacedBy(10.dp)) {
    Text(name, Modifier.semantics { heading() }, color = Theme.colors.ink, style = Theme.callout.copy(fontWeight = FontWeight.Medium))
    choices()
    if (about != null) Hint(about)
}

/** One of a few drawn choices, with its name under it when it's [named] there, and what there is to say [about] it. The picked one has the heavier outline. */
@Composable
fun OutlinedChoice(label: String, picked: Boolean, onClick: () -> Unit, modifier: Modifier = Modifier, enabled: Boolean = true, about: String? = null, named: Boolean = true, drawing: @Composable () -> Unit) {
    val shape = RoundedCornerShape(12.dp)
    val touches = remember { MutableInteractionSource() }
    val focused by touches.collectIsFocusedAsState()
    val colors = Theme.colors
    Column(
        modifier.clip(shape)
            .border(if (picked) 2.dp else 1.dp, if (picked) colors.ink else colors.fieldEdge, shape)
            .then(if (focused) Modifier.border(3.dp, colors.focus, shape) else Modifier)
            .clickable(touches, ripple(color = colors.ink), enabled, role = Role.Button, onClick = onClick)
            .semantics {
                selected = picked
                if (!named) contentDescription = label
            }
            .defaultMinSize(48.dp, 48.dp)
            .then(if (named) Modifier.padding(start = Inside, end = Inside, top = 10.dp, bottom = 8.dp) else Modifier.padding(4.dp)),
        verticalArrangement = if (named) Arrangement.Top else Arrangement.Center,
        horizontalAlignment = Alignment.CenterHorizontally,
    ) {
        Box(Modifier.clearAndSetSemantics {}) { drawing() }
        if (!named) return@Column
        // Names alone stand at the foot of a row, and those with more to say start beside each other.
        Spacer(if (about == null) Modifier.weight(1f).heightIn(min = 6.dp) else Modifier.height(6.dp))
        Text(label, color = if (picked || about != null) colors.ink else colors.inkMuted, textAlign = TextAlign.Center, style = if (about == null) Theme.footnote else Theme.callout.copy(fontWeight = FontWeight.Medium))
        if (about != null) Text(about, Modifier.padding(top = 2.dp), color = colors.inkMuted, textAlign = TextAlign.Center, style = Theme.footnote)
    }
}

/** A few of them in rows of [across], those of a row as tall as each other. [under] is what there is to say below a row. */
@Composable
fun <T> Choices(name: String, all: List<T>, across: Int, under: @Composable (List<T>) -> Unit = {}, choice: @Composable (T, Modifier) -> Unit) = Column(Modifier.semantics { contentDescription = name }.selectableGroup(), Arrangement.spacedBy(Between)) {
    for (row in all.chunked(across)) {
        Row(Modifier.fillMaxWidth().height(IntrinsicSize.Max), Arrangement.spacedBy(Between)) {
            for (one in row) choice(one, Modifier.weight(1f).fillMaxHeight())
            repeat(across - row.size) { Spacer(Modifier.weight(1f)) }
        }
        under(row)
    }
}

/** The boards books can stand on, [all] there are or some, each with a few books on it: [across] in a row, or [fewer] where a name wouldn't fit. */
@Composable
fun ShelfStyles(now: ShelfStyle, across: Int, enabled: Boolean = true, all: List<ShelfStyle> = ShelfStyle.entries, fewer: Int = 3, pick: (ShelfStyle) -> Unit) = BoxWithConstraints {
    val ruler = rememberTextMeasurer()
    val room = (maxWidth - Between * (across - 1)) / across - Inside * 2
    val fits = with(LocalDensity.current) { all.all { ruler.measure(it.label, Theme.footnote).size.width < room.toPx() } }
    Choices("Shelf style", all, if (fits) across else fewer) { style, place ->
        OutlinedChoice(style.label, style == now, { pick(style) }, place, enabled) { ShelfSample(ShelfLook(style, ShelfBack.None), Modifier.fillMaxWidth()) }
    }
}

/**
 * A piece of shelf with three books and [look]'s keepsakes on it (ShelfSample on the iPhone), as [look] builds it. With a
 * [label] the board is tall, else thin. [start]: they stand at its beginning, for one as wide as the page.
 * [things] can stand there instead.
 */
@Composable
fun ShelfSample(look: ShelfLook, modifier: Modifier = Modifier, label: ShelfLabel? = null, start: Boolean = false, things: (@Composable () -> Unit)? = null) {
    val face = ShelfFace.of(look.copy(edge = if (label == null) ShelfEdge.Thin else ShelfEdge.Labels), LocalDensity.current.fontScale)
    val back = BackPaint.of(look, Theme.dress.shelf)
    val night = Theme.colors.mode == Mode.Night
    val tall = face?.height ?: ShelfFace.Thin
    val side = if (start) Alignment.Start else Alignment.CenterHorizontally
    Column(
        modifier.drawBehind {
            val line = size.height - tall.toPx()
            if (back != null && back.kind != BackPaint.Kind.Haze) shelfPanel(back, Rect(0f, 0f, size.width, size.height), joined = false)
            if (face != null) board(face.board, Rect(0f, line, size.width, size.height), night)
        },
        horizontalAlignment = side,
    ) {
        if (things != null) things() else Row(Modifier.padding(top = if (start) 14.dp else 6.dp, start = if (start) ShelfFace.Past else 0.dp), Arrangement.spacedBy(6.dp), Alignment.Bottom) {
            ThreeBooks(back)
            for (keepsake in look.keepsakes) SmallKeepsake(keepsake, back, shadow = face == null, Modifier.weight(1f, fill = false))
        }
        if (face != null && label != null) EdgeLabel(label, face, Modifier.padding(horizontal = ShelfFace.Past).widthIn(max = 116.dp * face.text)) else Spacer(Modifier.height(tall))
    }
}

/** Three spines, to show a board with something on it. */
@Composable
private fun ThreeBooks(back: BackPaint?) {
    val haze = back?.soft
    val colors = Theme.colors
    val all = listOf(DpSize(9.dp, 32.dp) to if (back == null) colors.inkMuted else shelfInk(0.88f), DpSize(11.dp, 40.dp) to colors.accent, DpSize(9.dp, 28.dp) to if (back == null) colors.inkFaint else shelfInk(0.6f))
    Row(Modifier.drawBehind { if (haze != null) soft(ShelfShade.of(DpSize(35.dp, 40.dp)), size.toRect().inflate(ShelfShade.Spread.toPx()), haze.alpha, haze.copy(alpha = 1f)) }, Arrangement.spacedBy(3.dp), Alignment.Bottom) {
        for ((size, color) in all) Box(Modifier.size(size).background(color, RoundedCornerShape(2.dp)))
    }
}

/** One that stands beside them, narrower when there are many. */
@Composable
private fun SmallKeepsake(keepsake: Keepsake, back: BackPaint?, shadow: Boolean, modifier: Modifier) {
    val haze = back?.soft
    KeepsakeFace(keepsake, modifier.widthIn(max = 34.dp).aspectRatio(2 / 3f).drawBehind { if (haze != null) soft(KeepsakeShade.of(keepsake, size.width.toDp()), size.toRect(), haze.alpha, haze.copy(alpha = 1f)) }, shadow)
}

/** The color of what's soft around each thing, when that's what is behind them. */
private val BackPaint.soft: Color? get() = haze.takeIf { kind == BackPaint.Kind.Haze }
