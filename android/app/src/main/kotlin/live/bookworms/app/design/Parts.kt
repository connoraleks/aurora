package live.bookworms.app.design

import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.interaction.MutableInteractionSource
import androidx.compose.foundation.interaction.collectIsFocusedAsState
import androidx.compose.foundation.interaction.collectIsPressedAsState
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.defaultMinSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.text.BasicSecureTextField
import androidx.compose.foundation.text.BasicTextField
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.foundation.text.input.InputTransformation
import androidx.compose.foundation.text.input.KeyboardActionHandler
import androidx.compose.foundation.text.input.OutputTransformation
import androidx.compose.foundation.text.input.TextFieldDecorator
import androidx.compose.foundation.text.input.TextFieldLineLimits
import androidx.compose.foundation.text.input.TextFieldState
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.Icon
import androidx.compose.material3.Text
import androidx.compose.material3.ripple
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberUpdatedState
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.runtime.snapshotFlow
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.alpha
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.SolidColor
import androidx.compose.ui.layout.layout
import androidx.compose.ui.res.painterResource
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.clearAndSetSemantics
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.selected
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.semantics.text
import androidx.compose.ui.text.AnnotatedString
import androidx.compose.ui.text.SpanStyle
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.text.buildAnnotatedString
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.text.withStyle
import androidx.compose.ui.unit.Constraints
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import live.bookworms.app.R
import live.bookworms.app.usage.LocalCounts
import live.bookworms.rules.Mode
import live.bookworms.rules.Signal
import live.bookworms.rules.Tokens
import live.bookworms.rules.Words

/** The app's round mark and name. */
@Composable
fun Wordmark(mark: Dp = 28.dp, size: Int = 22, modifier: Modifier = Modifier) {
    Row(modifier, horizontalArrangement = Arrangement.spacedBy(10.dp), verticalAlignment = Alignment.CenterVertically) {
        // The brand's own colors, whatever your theme.
        val brand = if (Theme.colors.mode == Mode.Night) Tokens.aurora else Tokens.auroraPaper
        Box(Modifier.size(mark).background(Brush.horizontalGradient(brand.map(::Color)), CircleShape))
        Text("Book Worms", style = Theme.display(size, most = 1.35f, font = Theme.serif))
    }
}

enum class PillKind { Primary, Secondary }

/**
 * The app's button. While [working] it turns and can't be tapped, and still says its name to
 * TalkBack. [fill] and [ink] are only for a button that has to look like somebody else's.
 */
@Composable
fun PillButton(
    label: String,
    onClick: () -> Unit,
    modifier: Modifier = Modifier,
    kind: PillKind = PillKind.Primary,
    enabled: Boolean = true,
    working: Boolean = false,
    fill: Color = if (kind == PillKind.Primary) Theme.colors.primary else Theme.card.surface,
    ink: Color = if (kind == PillKind.Primary) Theme.colors.primaryInk else Theme.card.ink,
    sides: Dp = 22.dp,
    icon: (@Composable () -> Unit)? = null,
) {
    val touches = remember { MutableInteractionSource() }
    val pressed by touches.collectIsPressedAsState()
    val focused by touches.collectIsFocusedAsState()
    val faded = if (Theme.colors.mode == Mode.Night) 0.5f else 0.7f
    Row(
        modifier
            .alpha(if (pressed) 0.85f else if (enabled || working) 1f else faded)
            .defaultMinSize(minHeight = 50.dp)
            .clip(CircleShape)
            .background(fill)
            .then(if (kind == PillKind.Secondary) Modifier.border(1.dp, Theme.card.line, CircleShape) else Modifier)
            .then(if (focused) Modifier.border(3.dp, Theme.colors.focus, CircleShape) else Modifier)
            .clickable(touches, ripple(color = ink), enabled = enabled && !working, role = Role.Button, onClick = onClick)
            .then(if (working) Modifier.semantics { contentDescription = label } else Modifier)
            .padding(horizontal = sides, vertical = 12.dp),
        horizontalArrangement = Arrangement.spacedBy(10.dp, Alignment.CenterHorizontally),
        verticalAlignment = Alignment.CenterVertically,
    ) {
        if (working) {
            CircularProgressIndicator(Modifier.size(22.dp), color = ink, strokeWidth = 2.5.dp)
        } else {
            icon?.invoke()
            Text(label, color = ink, style = Theme.body.copy(fontWeight = FontWeight.SemiBold), textAlign = TextAlign.Center)
        }
    }
}

/** Words that can be tapped, with room around them for a finger. */
@Composable
fun TextButton(label: String, onClick: () -> Unit, modifier: Modifier = Modifier, enabled: Boolean = true, color: Color = Theme.colors.inkMuted, style: TextStyle = Theme.callout, at: Alignment = Alignment.CenterStart) {
    Box(
        modifier.clip(RoundedCornerShape(12.dp)).clickable(enabled = enabled, role = Role.Button, onClick = onClick).defaultMinSize(48.dp, 48.dp),
        contentAlignment = at,
    ) { Text(label, Modifier.seen(), color = color, style = style) }
}

/** One of a few choices, filled once it's picked. [count] is how many there are of it. */
@Composable
fun PickChip(label: String, picked: Boolean, onClick: () -> Unit, modifier: Modifier = Modifier, enabled: Boolean = true, count: Int? = null) {
    // A pill on one line, and round corners clear of the words when large text wraps.
    val shape = RoundedCornerShape(24.dp)
    val touches = remember { MutableInteractionSource() }
    val focused by touches.collectIsFocusedAsState()
    val colors = Theme.colors
    val ink = if (picked) colors.primaryInk else colors.inkMuted
    Box(
        modifier.clip(shape)
            .then(if (picked) Modifier.background(colors.primary) else Modifier.border(1.dp, colors.fieldEdge, shape))
            .then(if (focused) Modifier.border(3.dp, colors.focus, shape) else Modifier)
            .clickable(touches, ripple(color = ink), enabled, role = Role.Button, onClick = onClick)
            .semantics { selected = picked }
            .alpha(if (enabled) 1f else 0.6f)
            .defaultMinSize(48.dp, 48.dp)
            .padding(horizontal = 14.dp, vertical = 8.dp),
        contentAlignment = Alignment.Center,
    ) {
        Text(buildAnnotatedString {
            append(label)
            if (count != null) withStyle(SpanStyle(fontSize = 13.sp)) { append(" ${Words.formatCount(count)}") }
        }, color = ink, style = Theme.callout)
    }
}

/**
 * A text field in a glass well. [label] stands in it while it's empty; [name] is what TalkBack
 * calls it, also once something is typed. [before] always stands in front of what's typed.
 * [onSubmit] is the keyboard's own button, [secret] hides what's typed, and one with [lines] grows
 * with it, up to so many. The edge is red while it's [wrong]. [start] and [end] stand in the well.
 * A [bare] one has no well of its own, where what it stands in is one.
 */
@Composable
fun GlassField(
    text: TextFieldState,
    label: String,
    modifier: Modifier = Modifier,
    name: String = label,
    before: String? = null,
    enabled: Boolean = true,
    secret: Boolean = false,
    lines: Int = 1,
    /** How many of its [lines] show when it's empty. */
    least: Int = 2,
    wrong: Boolean = false,
    bare: Boolean = false,
    style: TextStyle = Theme.body,
    keyboard: KeyboardOptions = KeyboardOptions.Default,
    /** What of it is let in, and how it shows. */
    typed: InputTransformation? = null,
    shown: OutputTransformation? = null,
    onChange: () -> Unit = {},
    onSubmit: () -> Unit = {},
    start: (@Composable () -> Unit)? = null,
    end: (@Composable () -> Unit)? = null,
    /** Outside the well, such as its margins. */
    around: Modifier = Modifier,
) {
    val shape = RoundedCornerShape(16.dp)
    val touches = remember { MutableInteractionSource() }
    val focused by touches.collectIsFocusedAsState()
    val colors = Theme.card // The well is filled like one.
    val changed by rememberUpdatedState(onChange)
    LaunchedEffect(text) { snapshotFlow { text.text.toString() }.collect { changed() } }
    val well = TextFieldDecorator { field ->
        Row(
            if (bare) Modifier.defaultMinSize(minHeight = 48.dp).padding(vertical = 13.dp) else Modifier.defaultMinSize(minHeight = 54.dp)
                .background(colors.surface, shape)
                .border(if (focused || wrong) 2.dp else 1.dp, if (wrong) colors.danger else if (focused) colors.inkMuted else colors.fieldEdge, shape)
                .padding(horizontal = 16.dp, vertical = 14.dp),
            verticalAlignment = if (lines > 1) Alignment.Top else Alignment.CenterVertically,
        ) {
            start?.invoke()
            if (before != null) Text(before, Modifier.padding(end = 2.dp).clearAndSetSemantics {}, color = colors.inkFaint, style = style)
            Box(Modifier.weight(1f), contentAlignment = if (lines > 1) Alignment.TopStart else Alignment.CenterStart, propagateMinConstraints = true) {
                if (text.text.isEmpty()) Text(label, color = colors.inkFaint, style = style, modifier = Modifier.clearAndSetSemantics {})
                field()
                // The phone only tells TalkBack about what has a size and nothing on top.
                Box(Modifier.matchParentSize().semantics { this.text = AnnotatedString(name) })
            }
            end?.invoke()
        }
    }
    val ink = style.copy(color = if (enabled) colors.ink else colors.inkMuted)
    val submit = KeyboardActionHandler { onSubmit() }
    if (secret) {
        BasicSecureTextField(
            text, around.then(modifier).fillMaxWidth(), enabled = enabled, textStyle = ink, keyboardOptions = keyboard, onKeyboardAction = submit,
            interactionSource = touches, cursorBrush = SolidColor(colors.accent), decorator = well,
        )
    } else {
        BasicTextField(
            text, around.then(modifier).fillMaxWidth(), enabled = enabled, inputTransformation = typed, outputTransformation = shown, textStyle = ink, keyboardOptions = keyboard, onKeyboardAction = submit,
            lineLimits = if (lines > 1) TextFieldLineLimits.MultiLine(least, lines) else TextFieldLineLimits.SingleLine, interactionSource = touches, cursorBrush = SolidColor(colors.accent), decorator = well,
        )
    }
}

@Composable
fun ClearButton(clear: () -> Unit) = Box(
    // It reaches over the well's edge, so the well stays as high as any other.
    Modifier.layout { part, _ ->
        val placed = part.measure(Constraints.fixed(48.dp.roundToPx(), 48.dp.roundToPx()))
        layout(28.dp.roundToPx(), 24.dp.roundToPx()) { placed.place(-10.dp.roundToPx(), -12.dp.roundToPx()) }
    }.clip(CircleShape).clickable(role = Role.Button, onClick = clear).semantics { contentDescription = "Clear the search" },
    contentAlignment = Alignment.Center,
) { Icon(painterResource(R.drawable.close), null, Modifier.size(20.dp), tint = Theme.colors.inkMuted) }

/** The see-through card everything stands on. */
@Composable
fun GlassPanel(modifier: Modifier = Modifier, corner: Dp = 24.dp, padding: Dp = 20.dp, edge: Color = Theme.card.line, content: @Composable () -> Unit) {
    val shape = RoundedCornerShape(corner)
    Box(modifier.clip(shape).background(Theme.card.surface).border(1.dp, edge, shape).padding(padding)) { OnCard(content) }
}

/**
 * Asks before something is done. [action] does it, and is the only way it happens, but for
 * [other]: something else that may be meant. [message] says what comes with it. It's red unless
 * nothing is lost by it, and so is [other] when that [loses] something.
 */
@Composable
fun Question(words: String, action: String, onYes: () -> Unit, message: String? = null, keep: String = "Cancel", other: Pair<String, () -> Unit>? = null, danger: Boolean = true, loses: Boolean = danger, close: () -> Unit) = OnCard {
    val does = @Composable { label: String, danger: Boolean, act: () -> Unit ->
        TextButton(label, {
            close()
            act()
        }, Modifier.padding(start = 8.dp), color = if (danger) Theme.colors.danger else Theme.colors.ink, style = Theme.body.copy(fontWeight = FontWeight.SemiBold))
    }
    AlertDialog(
        onDismissRequest = close,
        title = { Text(words, style = Theme.display(20)) },
        text = message?.let { { Text(it, color = Theme.colors.inkMuted, style = Theme.body) } },
        confirmButton = {
            if (other == null) {
                does(action, danger, onYes)
            } else {
                Column(horizontalAlignment = Alignment.End) {
                    does(action, danger, onYes)
                    does(other.first, loses, other.second)
                }
            }
        },
        dismissButton = { TextButton(keep, close, Modifier.padding(horizontal = 8.dp), color = Theme.colors.ink) },
        containerColor = Theme.card.surfaceRaised, titleContentColor = Theme.card.ink,
    )
}

/** Says why something didn't happen: the first sentence of [words] on top, and the rest under it (ErrorAlert on the iPhone). */
@Composable
fun Problem(words: String, close: () -> Unit) {
    val counts = LocalCounts.current
    var told by rememberSaveable { mutableStateOf(false) }
    LaunchedEffect(Unit) {
        if (!told) counts.count(Signal.errorShown(counts.screen))
        told = true
    }
    Notice(words, close)
}

/** Says something in the same way that isn't a problem. */
@Composable
fun Notice(words: String, close: () -> Unit) = OnCard {
    val first = words.indexOf(". ").let { if (it < 0) words else words.take(it + 1) }
    val rest = words.drop(first.length).trim()
    AlertDialog(
        onDismissRequest = close,
        title = { Text(first, style = Theme.display(20)) },
        text = rest.ifEmpty { null }?.let { { Text(it, color = Theme.colors.inkMuted, style = Theme.body) } },
        confirmButton = { TextButton("OK", close, Modifier.padding(horizontal = 8.dp), color = Theme.colors.ink, style = Theme.body.copy(fontWeight = FontWeight.SemiBold)) },
        containerColor = Theme.card.surfaceRaised, titleContentColor = Theme.card.ink,
    )
}
