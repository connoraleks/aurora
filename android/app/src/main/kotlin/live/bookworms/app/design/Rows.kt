package live.bookworms.app.design

import androidx.annotation.DrawableRes
import androidx.compose.animation.animateContentSize
import androidx.compose.animation.core.animateFloatAsState
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.combinedClickable
import androidx.compose.foundation.indication
import androidx.compose.foundation.interaction.MutableInteractionSource
import androidx.compose.foundation.interaction.collectIsFocusedAsState
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.FlowRow
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.RowScope
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.defaultMinSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.offset
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.selection.selectable
import androidx.compose.foundation.selection.toggleable
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.text.BasicText
import androidx.compose.foundation.text.TextAutoSize
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.DropdownMenu
import androidx.compose.material3.DropdownMenuItem
import androidx.compose.material3.HorizontalDivider
import androidx.compose.material3.Icon
import androidx.compose.material3.RadioButton
import androidx.compose.material3.RadioButtonDefaults
import androidx.compose.material3.Switch
import androidx.compose.material3.SwitchDefaults
import androidx.compose.material3.Text
import androidx.compose.material3.ripple
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.key
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.alpha
import androidx.compose.ui.draw.clip
import androidx.compose.ui.draw.dropShadow
import androidx.compose.ui.draw.rotate
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.Shape
import androidx.compose.ui.graphics.shadow.Shadow
import androidx.compose.ui.layout.AlignmentLine
import androidx.compose.ui.layout.HorizontalAlignmentLine
import androidx.compose.ui.layout.Layout
import androidx.compose.ui.layout.layout
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.res.painterResource
import androidx.compose.ui.semantics.LiveRegionMode
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.clearAndSetSemantics
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.semantics.liveRegion
import androidx.compose.ui.semantics.onClick
import androidx.compose.ui.semantics.role
import androidx.compose.ui.semantics.selected
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.semantics.stateDescription
import androidx.compose.ui.semantics.toggleableState
import androidx.compose.ui.state.ToggleableState
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.Constraints
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.DpOffset
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.em
import androidx.compose.ui.unit.sp
import java.util.Locale
import kotlinx.coroutines.flow.map
import live.bookworms.app.R
import live.bookworms.rules.Words

/** An icon as large as the text it stands with, however large that is. */
@Composable
fun TextIcon(@DrawableRes icon: Int, size: Dp, tint: Color, modifier: Modifier = Modifier) =
    Icon(painterResource(icon), null, modifier.size(size * LocalDensity.current.fontScale.coerceIn(1f, 2f)), tint = tint)

/** Small capitals over what they name. One that [shrinks] stays on its line. */
@Composable
fun Overline(words: String, color: Color = Theme.colors.inkMuted, shrinks: Boolean = false) {
    val style = Theme.footnote.copy(color = color, fontSize = 12.sp, lineHeight = 16.sp, fontWeight = FontWeight.SemiBold, letterSpacing = if (shrinks) 0.17.em else 2.sp)
    if (shrinks) BasicText(words.uppercase(Locale.US), style = style, maxLines = 1, softWrap = false, autoSize = TextAutoSize.StepBased(6.sp, 12.sp, 0.5.sp)) else Text(words.uppercase(Locale.US), style = style)
}

@Composable
fun RowDivider(modifier: Modifier = Modifier) = HorizontalDivider(modifier, 1.dp, Theme.colors.line)

/**
 * Two things beside each other when both fit on a line, else one under the other. [equal] gives
 * each half the line, or the whole of its own, as buttons have it. Else the second stands at the end, or [inset] when it's under the first.
 */
@Composable
fun Beside(modifier: Modifier = Modifier, gap: Dp = 10.dp, under: Dp = gap, equal: Boolean = false, inset: Dp = 0.dp, content: @Composable () -> Unit) = Layout(content, modifier) { parts, room ->
    val between = gap.roundToPx()
    val wants = parts.map { it.maxIntrinsicWidth(Constraints.Infinity) }
    val fits = !room.hasBoundedWidth || (if (equal) wants.max() * parts.size else wants.sum()) + between * (parts.size - 1) <= room.maxWidth
    val width = if (room.hasBoundedWidth) room.maxWidth else (if (equal) wants.max() * parts.size else wants.sum()) + between * (parts.size - 1)
    if (fits) {
        val placed = parts.mapIndexed { i, part ->
            if (equal) ((width - between * (parts.size - 1)) / parts.size).let { part.measure(Constraints(minWidth = it, maxWidth = it)) } else part.measure(Constraints(maxWidth = wants[i]))
        }
        val height = placed.maxOfOrNull { it.height } ?: 0
        layout(width, height) {
            placed.forEachIndexed { i, part ->
                val x = if (equal) i * (part.width + between) else if (i == 0) 0 else width - part.width
                part.placeRelative(x, (height - part.height) / 2)
            }
        }
    } else {
        val placed = parts.map { it.measure(Constraints(minWidth = if (equal) width else 0, maxWidth = width)) }
        val step = under.roundToPx()
        layout(width, placed.sumOf { it.height } + step * (placed.size - 1).coerceAtLeast(0)) {
            var y = 0
            placed.forEachIndexed { i, part ->
                part.placeRelative(if (i == 0) 0 else inset.roundToPx(), y)
                y += part.height + step
            }
        }
    }
}

private val SeenTop = HorizontalAlignmentLine(::minOf)
private val SeenBottom = HorizontalAlignmentLine(::maxOf)

/** What shows of something a finger can hit that is larger. Goes on that part, inside a [reaching]. */
fun Modifier.seen() = layout { part, room ->
    val placed = part.measure(room)
    layout(placed.width, placed.height, mapOf(SeenTop to 0, SeenBottom to placed.height)) { placed.place(0, 0) }
}

/** Takes no more height than what's [seen] of it: something small a finger can still hit, that reaches over its neighbors and doesn't push them away. */
fun Modifier.reaching() = layout { part, room ->
    val placed = part.measure(room)
    val top = placed[SeenTop].takeIf { it != AlignmentLine.Unspecified } ?: 0
    val bottom = placed[SeenBottom].takeIf { it != AlignmentLine.Unspecified } ?: placed.height
    layout(placed.width, bottom - top) { placed.place(0, -top) }
}

/** What floats over a page: the tabs, a round button, a note. */
@Composable
internal fun Modifier.floating(shape: Shape) =
    dropShadow(shape, Shadow(radius = 22.dp, color = Color.Black, offset = DpOffset(0.dp, 6.dp), alpha = 0.28f))
        .background(Theme.card.surfaceRaised, shape)
        .border(1.dp, Theme.card.line, shape)

/** A round button that floats over the page. [name] is what TalkBack says, and [value] what it stands at. It's [filled] while it has something on. */
@Composable
fun RoundButton(@DrawableRes icon: Int, name: String, onClick: () -> Unit, modifier: Modifier = Modifier, value: String? = null, filled: Boolean = false) = OnCard {
    val touches = remember { MutableInteractionSource() }
    val focused by touches.collectIsFocusedAsState()
    Box(
        modifier.size(LocalIconMetrics.current.round).then(if (filled) Modifier.background(Theme.colors.primary, CircleShape) else Modifier.floating(CircleShape)).clip(CircleShape)
            .then(if (focused) Modifier.border(3.dp, Theme.colors.focus, CircleShape) else Modifier)
            .clickable(touches, ripple(), role = Role.Button, onClick = onClick)
            .semantics {
                contentDescription = name
                if (value != null) stateDescription = value
            },
        contentAlignment = Alignment.Center,
    ) { Icon(painterResource(icon), null, Modifier.size(LocalIconMetrics.current.glyph), tint = if (filled) Theme.colors.primaryInk else Theme.colors.ink) }
}

/** A small pill in a card. It takes a finger above and below what shows of it. [says] is for TalkBack when the words alone don't tell, and one that stays pressed is [on] or not. A [strong] one is filled: what most will want, or what's picked. [fresh] is how much is new behind it. */
@Composable
fun SmallPill(label: String, onClick: () -> Unit, modifier: Modifier = Modifier, @DrawableRes icon: Int? = null, @DrawableRes after: Int? = null, says: String? = null, enabled: Boolean = true, on: Boolean? = null, strong: Boolean = false, fresh: Int = 0) {
    val touches = remember { MutableInteractionSource() }
    val focused by touches.collectIsFocusedAsState()
    Box(
        modifier.reaching()
            .clickable(touches, null, enabled, role = Role.Button, onClick = onClick)
            .semantics {
                if (says != null) contentDescription = says
                if (on != null) stateDescription = if (on) "On" else "Off"
            }
            .defaultMinSize(48.dp, 48.dp),
        contentAlignment = Alignment.Center,
    ) {
        OnCard {
            val ink = if (strong) Theme.colors.primaryInk else Theme.colors.ink
            Row(
                Modifier.seen().clip(CircleShape).background(if (strong) Theme.colors.primary else Theme.card.surface).border(if (focused) 3.dp else 1.dp, if (focused) Theme.colors.focus else Theme.card.line, CircleShape)
                    .indication(touches, ripple()).alpha(if (enabled) 1f else 0.7f).padding(horizontal = 14.dp, vertical = 7.dp),
                horizontalArrangement = Arrangement.spacedBy(6.dp), verticalAlignment = Alignment.CenterVertically,
            ) {
                if (icon != null) TextIcon(icon, 16.dp, ink)
                Text(label, Modifier.weight(1f, fill = false), color = ink, style = Theme.footnote.copy(fontWeight = FontWeight.SemiBold))
                if (fresh > 0) Fresh(fresh, onStrong = strong)
                if (after != null) TextIcon(after, 16.dp, ink)
            }
        }
    }
}

/** "3 new", filled. On what's filled already it's the other way around. */
@Composable
fun Fresh(count: Int, onStrong: Boolean = false) = Badge(Words.fresh(count), onStrong)

/** The same with other [words]. TalkBack [says] what they're about. */
@Composable
fun Badge(words: String, onStrong: Boolean = false, says: String? = null) = Text(
    words, (if (says == null) Modifier else Modifier.clearAndSetSemantics { contentDescription = says }).background(if (onStrong) Theme.colors.primaryInk else Theme.colors.accent, CircleShape).padding(horizontal = 7.dp),
    color = if (onStrong) Theme.colors.primary else Theme.colors.accentInk, maxLines = 1, style = Theme.footnote.copy(fontSize = 12.sp, fontWeight = FontWeight.Bold, fontFeatureSettings = "tnum"),
)

/** A line in a list of a card: an icon, its [label], a [value] beside or under it, and what stands at the end. */
@Composable
fun RowLabel(@DrawableRes icon: Int?, label: String, value: String? = null, valueStyle: TextStyle = Theme.callout, color: Color = Theme.colors.ink, end: @Composable () -> Unit) {
    Row(Modifier.fillMaxWidth().heightIn(min = 48.dp).padding(vertical = 6.dp), horizontalArrangement = Arrangement.spacedBy(12.dp), verticalAlignment = Alignment.CenterVertically) {
        if (icon != null) TextIcon(icon, 22.dp, Theme.colors.inkMuted)
        Beside(Modifier.weight(1f), under = 2.dp) {
            Text(label, color = color, style = Theme.callout.copy(fontWeight = FontWeight.SemiBold))
            if (value != null) Text(value, color = Theme.colors.inkMuted, style = valueStyle)
        }
        end()
    }
}

/** A row that goes somewhere, or opens a sheet. One that does its thing right there doesn't [lead] on. */
@Composable
fun ActionRow(@DrawableRes icon: Int?, label: String, value: String? = null, lead: Boolean = true, enabled: Boolean = true, color: Color = Theme.colors.ink, onClick: () -> Unit) =
    Box(Modifier.clip(RoundedCornerShape(12.dp)).clickable(enabled, role = Role.Button, onClick = onClick)) {
        RowLabel(icon, label, value, color = if (enabled) color else Theme.colors.inkMuted) { if (lead) Chevron() }
    }

/** A row that opens in place, with its [content] under it. */
@Composable
fun FoldRow(@DrawableRes icon: Int, label: String, value: String? = null, content: @Composable () -> Unit) {
    var open by rememberSaveable { mutableStateOf(false) }
    Column(Modifier.fillMaxWidth().animateContentSize()) {
        Fold(open, { open = !open }) { RowLabel(icon, label, value) { Chevron(open) } }
        if (open) Column(Modifier.fillMaxWidth().padding(top = 4.dp, bottom = 16.dp), verticalArrangement = Arrangement.spacedBy(12.dp)) { content() }
    }
}

/** The line that opens and closes something. */
@Composable
fun Fold(open: Boolean, onClick: () -> Unit, modifier: Modifier = Modifier, says: String? = null, content: @Composable () -> Unit) = Box(
    modifier.clip(RoundedCornerShape(12.dp)).clickable(role = Role.Button, onClick = onClick).heightIn(min = 48.dp).semantics(mergeDescendants = true) {
        if (says != null) contentDescription = says
        stateDescription = if (open) "Expanded" else "Collapsed"
    },
    contentAlignment = Alignment.CenterStart,
) { content() }

/** Points on, and down once what it stands for is open. */
@Composable
fun Chevron(open: Boolean = false, modifier: Modifier = Modifier) {
    val turn by animateFloatAsState(if (open) 90f else 0f, label = "chevron")
    TextIcon(R.drawable.forward, 20.dp, Theme.colors.inkFaint, modifier.rotate(turn))
}

/**
 * A switch with a line that says what it does now. The whole row takes the tap. Until it's known
 * whether it's [on], something turns in the switch's place, so what's under the row doesn't move.
 */
@Composable
fun SwitchRow(label: String, note: String?, on: Boolean?, change: (Boolean) -> Unit, modifier: Modifier = Modifier, @DrawableRes icon: Int? = null, enabled: Boolean = true) {
    Row(
        modifier.fillMaxWidth().clip(RoundedCornerShape(12.dp)).then(if (on == null) Modifier else Modifier.toggleable(on, enabled, Role.Switch, onValueChange = change)).heightIn(min = 48.dp).padding(vertical = 8.dp),
        horizontalArrangement = Arrangement.spacedBy(12.dp), verticalAlignment = Alignment.CenterVertically,
    ) {
        if (icon != null) TextIcon(icon, 22.dp, Theme.colors.inkMuted)
        Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(2.dp)) {
            // One that can't be switched on now reads dimmer, like its switch.
            Text(label, color = if (enabled || on == true) Theme.colors.ink else Theme.colors.inkMuted, style = Theme.callout.copy(fontWeight = FontWeight.SemiBold))
            if (note != null) Text(note, color = Theme.colors.inkMuted, style = Theme.footnote)
        }
        // As wide and high as a switch.
        if (on == null) Box(Modifier.size(52.dp, 32.dp), contentAlignment = Alignment.Center) {
            CircularProgressIndicator(Modifier.size(20.dp), color = Theme.colors.accent, strokeWidth = 2.5.dp)
        } else AppSwitch(on, enabled)
    }
}

/** One answer of a few, with a [note] on what it means. */
@Composable
fun RadioRow(label: String, on: Boolean, note: String? = null, enabled: Boolean = true, pick: () -> Unit) = Row(
    Modifier.fillMaxWidth().selectable(on, enabled, role = Role.RadioButton, onClick = pick).heightIn(min = 52.dp).padding(horizontal = 16.dp, vertical = 8.dp),
    horizontalArrangement = Arrangement.spacedBy(12.dp), verticalAlignment = Alignment.CenterVertically,
) {
    Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(2.dp)) {
        Text(label, color = if (enabled) Theme.colors.ink else Theme.colors.inkMuted)
        if (note != null) Text(note, color = Theme.colors.inkMuted, style = Theme.footnote)
    }
    RadioButton(on, null, enabled = enabled, colors = RadioButtonDefaults.colors(Theme.colors.accent, Theme.colors.fieldEdge))
}

/** A switch without a line of its own, which it [says] to TalkBack. */
@Composable
fun BareSwitch(says: String, on: Boolean, change: (Boolean) -> Unit) = Box(
    Modifier.clip(CircleShape).toggleable(on, role = Role.Switch, onValueChange = change).size(60.dp, 48.dp).semantics { contentDescription = says }, contentAlignment = Alignment.Center,
) { AppSwitch(on) }

/** What it stands in takes the tap. */
@Composable
private fun AppSwitch(on: Boolean, enabled: Boolean = true) = Switch(
    on, null, enabled = enabled,
    colors = SwitchDefaults.colors(
        checkedTrackColor = Theme.colors.accent, checkedThumbColor = Theme.colors.accentInk, checkedBorderColor = Theme.colors.accent,
        uncheckedTrackColor = Theme.colors.surfaceSunken, uncheckedThumbColor = Theme.colors.inkMuted, uncheckedBorderColor = Theme.colors.fieldEdge,
    ),
)

/**
 * One thing a menu offers. [apart] draws a line over it, and [under] is what it and those after it
 * are about. Of several where one is on, each says whether it's the [picked] one, and one that's
 * switched by itself whether it's [on]. A [note] stands small under it. With [more] it opens a list
 * of its own in the menu's place, with a way back. One that isn't [enabled] says in its note why.
 */
class Choice(val label: String, @param:DrawableRes val icon: Int? = null, val danger: Boolean = false, val apart: Boolean = false, val under: String? = null, val picked: Boolean? = null, val on: Boolean? = null, val note: String? = null, val more: (() -> List<Choice>)? = null, val enabled: Boolean = true, val pick: () -> Unit = {})

/** The menu that opens from what it stands in a Box with, with its [head] over the choices. It closes before the pick is carried out. */
@Composable
fun ChoiceMenu(open: Boolean, close: () -> Unit, choices: List<Choice>, head: (@Composable () -> Unit)? = null) = OnCard {
    val scroll = rememberScrollState()
    DropdownMenu(open, close, Modifier.widthIn(min = 200.dp), scrollState = scroll, shape = RoundedCornerShape(18.dp), containerColor = Theme.card.surfaceRaised) {
        // Whose list is open. The menu forgets it when it closes.
        var inside by remember { mutableStateOf<String?>(null) }
        val opened = choices.find { it.label == inside }?.more
        LaunchedEffect(inside) { scroll.scrollTo(0) }
        if (opened != null) {
            DropdownMenuItem(
                { Text(inside.orEmpty().removeSuffix("…"), color = Theme.colors.inkMuted, style = Theme.callout.copy(fontWeight = FontWeight.SemiBold)) }, { inside = null },
                Modifier.semantics { onClick("Go back", null) }, leadingIcon = { TextIcon(R.drawable.back, 22.dp, Theme.colors.inkMuted) },
            )
            RowDivider(Modifier.padding(vertical = 4.dp))
        } else head?.invoke()
        for (choice in opened?.invoke() ?: choices) {
            val ink = if (!choice.enabled) Theme.colors.inkMuted else if (choice.danger) Theme.colors.danger else Theme.colors.ink
            if (choice.apart) RowDivider(Modifier.padding(vertical = 4.dp))
            if (choice.under != null) Text(choice.under, Modifier.padding(start = 14.dp, end = 14.dp, top = 8.dp, bottom = 4.dp).semantics { heading() }, color = Theme.colors.inkMuted, style = Theme.footnote.copy(fontWeight = FontWeight.SemiBold))
            DropdownMenuItem(
                {
                    // Room around a label of several lines.
                    Column(Modifier.padding(vertical = 6.dp)) {
                        Text(choice.label, color = ink, style = Theme.body)
                        if (choice.note != null) Text(choice.note, color = Theme.colors.inkMuted, style = Theme.footnote)
                    }
                },
                {
                    if (choice.more != null) {
                        inside = choice.label
                    } else {
                        close()
                        choice.pick()
                    }
                },
                Modifier.semantics {
                    if (choice.picked != null) {
                        selected = choice.picked
                        role = Role.RadioButton
                    }
                    if (choice.on != null) {
                        toggleableState = ToggleableState(choice.on)
                        role = Role.Checkbox
                    }
                },
                enabled = choice.enabled,
                leadingIcon = when {
                    choice.icon != null -> ({ TextIcon(choice.icon, 22.dp, ink) })
                    choice.picked == true || choice.on == true -> ({ TextIcon(R.drawable.check, 22.dp, Theme.colors.accent) })
                    // As far in as the one with the check.
                    choice.picked == false || choice.on == false -> ({ Spacer(Modifier.size(22.dp * LocalDensity.current.fontScale)) })
                    else -> null
                },
                trailingIcon = if (choice.more == null) null else ({ Chevron() }),
            )
        }
    }
}

/** The ⋯ that opens a menu with [choices]. What it's about may [turn] it [open] too, when it's held. */
@Composable
fun MenuButton(says: String, open: Boolean, turn: (Boolean) -> Unit, modifier: Modifier = Modifier, choices: List<Choice>, enabled: Boolean = true, head: (@Composable () -> Unit)? = null) = Box(modifier) {
    Box(Modifier.size(48.dp).clip(CircleShape).alpha(if (enabled) 1f else 0.4f).clickable(enabled, role = Role.Button) { turn(true) }.semantics { contentDescription = says }, contentAlignment = Alignment.Center) {
        Icon(painterResource(R.drawable.more), null, Modifier.size(22.dp), tint = Theme.colors.inkMuted)
    }
    ChoiceMenu(open, { turn(false) }, choices, head)
}

/** A card with its [title], and what stands at the end of that line. */
@Composable
fun TitledCard(title: String, modifier: Modifier = Modifier, end: (@Composable () -> Unit)? = null, content: @Composable () -> Unit) = GlassPanel(modifier.fillMaxWidth()) {
    Column(verticalArrangement = Arrangement.spacedBy(14.dp)) {
        val name = @Composable { Text(title, Modifier.semantics { heading() }, style = Theme.display(20)) }
        if (end == null) name() else Beside(Modifier.fillMaxWidth()) {
            name()
            end()
        }
        content()
    }
}

/** What a list in a card holds, with a line between each two. */
@Composable
fun <T> Lines(all: List<T>, name: (T) -> Any, line: @Composable (T) -> Unit) = Column(Modifier.fillMaxWidth()) {
    all.forEachIndexed { i, one ->
        key(name(one)) {
            if (i > 0) RowDivider()
            line(one)
        }
    }
}

/** What holding a line does. [says] is for TalkBack. */
class Hold(val says: String, val act: () -> Unit)

/** A line that can be tapped and held. Where there's nothing to [open] it only says what it is. A touch has round corners, and the shadow of a cover in it isn't cut off by them. */
@Composable
fun TouchRow(open: (() -> Unit)?, modifier: Modifier = Modifier, enabled: Boolean = true, hold: Hold? = null, says: String? = null, gap: Dp = 12.dp, inset: Dp = 8.dp, content: @Composable RowScope.() -> Unit) {
    val touches = remember { MutableInteractionSource() }
    Box(modifier) {
        Box(Modifier.matchParentSize().clip(RoundedCornerShape(12.dp)).indication(touches, ripple()))
        Row(
            Modifier.fillMaxWidth().then(
                if (open == null) Modifier.semantics(mergeDescendants = true) {} else Modifier.combinedClickable(touches, null, enabled, role = Role.Button, onLongClickLabel = hold?.says, onLongClick = hold?.act, onClick = open),
            ).then(if (says == null) Modifier else Modifier.semantics { contentDescription = says }).heightIn(min = 48.dp).padding(vertical = inset),
            horizontalArrangement = Arrangement.spacedBy(gap), verticalAlignment = Alignment.CenterVertically, content = content,
        )
    }
}

/** A line of a list that opens something: what [start]s it, its [title], and [facts] and more [under] that. [fresh] is how much is new there, and [end] what else stands before where it leads. TalkBack [says] all of it, unless it's told otherwise. */
@Composable
fun OpenRow(
    title: String, facts: List<String>, open: () -> Unit, modifier: Modifier = Modifier, enabled: Boolean = true, strong: String? = null, chevron: Boolean = true,
    hold: Hold? = null, fresh: Int = 0, says: String? = null, under: @Composable () -> Unit = {}, end: @Composable () -> Unit = {}, start: @Composable () -> Unit = {},
) = TouchRow(open, modifier, enabled, hold, says) {
    start()
    RowWords(title, facts, strong, Modifier.weight(1f), under)
    if (fresh > 0) Fresh(fresh)
    end()
    if (chevron) Chevron()
}

/** A book's line in words: its [title], [facts] under that, what's [strong]er than those, and more [under] it all. */
@Composable
fun RowWords(title: String, facts: List<String>, strong: String?, modifier: Modifier = Modifier, under: @Composable () -> Unit = {}) {
    val large = Theme.largeText
    Column(modifier, verticalArrangement = Arrangement.spacedBy(2.dp)) {
        Text(title, color = Theme.colors.ink, maxLines = if (large) 5 else 2, overflow = TextOverflow.Ellipsis, style = Theme.callout.copy(fontWeight = FontWeight.SemiBold))
        val line = facts.filter { it.isNotEmpty() }.joinToString(" · ")
        if (line.isNotEmpty()) Text(line, color = Theme.colors.inkMuted, maxLines = if (large) 5 else 2, overflow = TextOverflow.Ellipsis, style = Theme.footnote)
        if (strong != null) Text(strong, color = Theme.colors.ink, style = Theme.footnote.copy(fontWeight = FontWeight.Medium))
        under()
    }
}

/** Leads to the rest of a card's list. */
@Composable
fun CardAction(label: String, modifier: Modifier = Modifier, onClick: () -> Unit) = TextButton(label, onClick, modifier, color = Theme.colors.accent, style = Theme.callout.copy(fontWeight = FontWeight.SemiBold))

/** What a page or a card says when it has nothing else to show, or has yet to be asked. */
@Composable
fun Hint(words: String, modifier: Modifier = Modifier) = Text(words, modifier, color = Theme.colors.inkMuted, style = Theme.callout)

/** A list with nothing in it: why, what would help, and the way there. */
@Composable
fun EmptyNote(title: String, detail: String? = null, actions: (@Composable () -> Unit)? = null) = GlassPanel(Modifier.fillMaxWidth()) {
    Column(verticalArrangement = Arrangement.spacedBy(14.dp)) {
        Column(Modifier.semantics(mergeDescendants = true) { liveRegion = LiveRegionMode.Polite }, verticalArrangement = Arrangement.spacedBy(6.dp)) {
            Text(title, style = Theme.display(20))
            if (detail != null) Hint(detail)
        }
        if (actions != null) FlowRow(horizontalArrangement = Arrangement.spacedBy(10.dp), verticalArrangement = Arrangement.spacedBy(10.dp)) { actions() }
    }
}

/** Something is on its way. */
@Composable
fun Waiting(says: String, modifier: Modifier = Modifier) = Box(modifier.fillMaxWidth().padding(vertical = 12.dp), contentAlignment = Alignment.Center) {
    CircularProgressIndicator(Modifier.size(28.dp).semantics { contentDescription = says }, color = Theme.colors.inkMuted, strokeWidth = 3.dp)
}
