package live.bookworms.app.design

import android.text.InputType
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.interaction.MutableInteractionSource
import androidx.compose.foundation.interaction.collectIsFocusedAsState
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.ColumnScope
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.defaultMinSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.safeDrawingPadding
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.itemsIndexed
import androidx.compose.foundation.lazy.rememberLazyListState
import androidx.compose.foundation.relocation.BringIntoViewRequester
import androidx.compose.foundation.relocation.bringIntoViewRequester
import androidx.compose.foundation.selection.selectable
import androidx.compose.foundation.selection.selectableGroup
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.Text
import androidx.compose.material3.ripple
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.ExperimentalComposeUiApi
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.alpha
import androidx.compose.ui.draw.clip
import androidx.compose.ui.layout.Layout
import androidx.compose.ui.platform.InterceptPlatformTextInput
import androidx.compose.ui.platform.PlatformTextInputMethodRequest
import androidx.compose.ui.semantics.LiveRegionMode
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.semantics.liveRegion
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.Constraints
import androidx.compose.ui.unit.dp
import androidx.compose.ui.window.Dialog
import androidx.compose.ui.window.DialogProperties
import live.bookworms.app.R
import live.bookworms.rules.Words

/** A part of a form: what's filled in, what's [wrong] with it, which comes into view, and a [note] under it. */
@Composable
fun FormPart(note: String? = null, wrong: String? = null, content: @Composable ColumnScope.() -> Unit) {
    val view = remember { BringIntoViewRequester() }
    LaunchedEffect(wrong) { if (wrong != null) view.bringIntoView() }
    Column(Modifier.fillMaxWidth().bringIntoViewRequester(view), verticalArrangement = Arrangement.spacedBy(8.dp)) {
        content()
        if (wrong != null) Text(wrong, Modifier.semantics { liveRegion = LiveRegionMode.Assertive }, color = Theme.colors.danger, style = Theme.callout)
        if (note != null) Text(note, color = Theme.colors.inkMuted, style = Theme.footnote)
    }
}

/** One of a few, beside each other, with how much is [fresh] in each. When their words don't fit, two in a line, and then one. [name] is what's picked, for TalkBack. */
@Composable
fun <T> Segments(name: String, choices: List<T>, picked: T?, label: (T) -> String, modifier: Modifier = Modifier, enabled: Boolean = true, fresh: (T) -> Int = { 0 }, pick: (T) -> Unit) {
    val shape = RoundedCornerShape(16.dp)
    Layout(
        {
            for (choice in choices) {
                val on = choice == picked
                val count = fresh(choice)
                val touches = remember { MutableInteractionSource() }
                val focused by touches.collectIsFocusedAsState()
                val inner = RoundedCornerShape(12.dp)
                Box(
                    Modifier.clip(inner).then(if (on) Modifier.background(Theme.colors.primary, inner) else Modifier)
                        .then(if (focused) Modifier.border(3.dp, Theme.colors.focus, inner) else Modifier)
                        .selectable(on, touches, ripple(), enabled, role = Role.RadioButton) { pick(choice) }
                        .semantics { if (count > 0) contentDescription = "${label(choice)}, ${Words.fresh(count)}" }
                        .defaultMinSize(48.dp, 48.dp).padding(horizontal = 6.dp, vertical = 6.dp),
                    contentAlignment = Alignment.Center,
                ) {
                    val words = @Composable { Text(label(choice), color = if (on) Theme.colors.primaryInk else Theme.colors.ink, textAlign = TextAlign.Center, style = Theme.callout.copy(fontWeight = FontWeight.Medium)) }
                    if (count == 0) words() else Row(horizontalArrangement = Arrangement.spacedBy(6.dp), verticalAlignment = Alignment.CenterVertically) {
                        words()
                        Badge(Words.upTo99(count), onStrong = on)
                    }
                }
            }
        },
        modifier.fillMaxWidth().alpha(if (enabled) 1f else 0.4f).background(Theme.colors.surfaceSunken, shape).border(1.dp, Theme.colors.line, shape).padding(3.dp).semantics { contentDescription = name }.selectableGroup(),
    ) { parts, room ->
        val wants = parts.maxOfOrNull { it.maxIntrinsicWidth(Constraints.Infinity) } ?: 0
        val across = listOf(parts.size, 2, 1).first { it == 1 || wants * it <= room.maxWidth }
        val width = room.maxWidth / across
        val lines = parts.chunked(across).map { line ->
            val height = line.maxOf { it.minIntrinsicHeight(width) }
            line.map { it.measure(Constraints(minWidth = width, maxWidth = width, minHeight = height)) }
        }
        layout(room.maxWidth, lines.sumOf { line -> line.maxOf { it.height } }) {
            var y = 0
            for (line in lines) {
                line.forEachIndexed { i, part -> part.placeRelative(i * width, y) }
                y += line.maxOf { it.height }
            }
        }
    }
}

/** Looks like a field with its [words] still in it. What's typed goes in a sheet that it [open]s, which TalkBack [says]. */
@Composable
fun FieldButton(words: String, says: String, open: () -> Unit) {
    val shape = RoundedCornerShape(16.dp)
    val touches = remember { MutableInteractionSource() }
    val focused by touches.collectIsFocusedAsState()
    Box(
        Modifier.fillMaxWidth().clip(shape).background(Theme.card.surface).border(if (focused) 3.dp else 1.dp, if (focused) Theme.colors.focus else Theme.card.fieldEdge, shape)
            .clickable(touches, ripple(), onClickLabel = says, role = Role.Button, onClick = open).defaultMinSize(minHeight = 54.dp).padding(horizontal = 16.dp, vertical = 14.dp),
        contentAlignment = Alignment.CenterStart,
    ) { Text(words, color = Theme.card.inkMuted) }
}

/** Shows what's picked of a long list, and opens it. [none] while nothing is. TalkBack [says] what it's for where the [name] alone doesn't. */
@Composable
fun PickField(name: String, choices: List<String>, picked: Int?, modifier: Modifier = Modifier, none: String = "Pick one", says: String = name, enabled: Boolean = true, pick: (Int) -> Unit) {
    var open by rememberSaveable { mutableStateOf(false) }
    val shape = RoundedCornerShape(16.dp)
    val touches = remember { MutableInteractionSource() }
    val focused by touches.collectIsFocusedAsState()
    val shown = picked?.let(choices::getOrNull)
    Row(
        modifier.fillMaxWidth().clip(shape).background(Theme.card.surface).border(if (focused) 3.dp else 1.dp, if (focused) Theme.colors.focus else Theme.card.fieldEdge, shape)
            .clickable(touches, ripple(), enabled, role = Role.DropdownList) { open = true }
            .semantics { contentDescription = "$says: ${shown ?: none}" }
            .defaultMinSize(minHeight = 54.dp).padding(horizontal = 16.dp, vertical = 12.dp),
        horizontalArrangement = Arrangement.spacedBy(8.dp), verticalAlignment = Alignment.CenterVertically,
    ) {
        Text(shown ?: none, Modifier.weight(1f), color = if (shown == null) Theme.colors.inkFaint else Theme.colors.ink)
        TextIcon(R.drawable.down, 20.dp, Theme.colors.inkMuted)
    }
    if (open) PickList(name, choices, picked, close = { open = false }, pick)
}

/** A long list to pick one from, open at what's picked. */
@Composable
internal fun PickList(name: String, choices: List<String>, picked: Int?, close: () -> Unit, pick: (Int) -> Unit) = Dialog(close, DialogProperties(usePlatformDefaultWidth = false)) {
    OnCard {
        val list = rememberLazyListState(((picked ?: 0) - 2).coerceAtLeast(0))
        Column(Modifier.safeDrawingPadding().padding(24.dp).widthIn(max = 440.dp).clip(RoundedCornerShape(28.dp)).background(Theme.card.surfaceRaised).padding(top = 20.dp)) {
            Text(name, Modifier.padding(start = 24.dp, end = 24.dp, bottom = 12.dp).semantics { heading() }, style = Theme.display(20))
            RowDivider()
            LazyColumn(Modifier.weight(1f, fill = false).selectableGroup(), list) {
                itemsIndexed(choices) { i, choice ->
                    Row(
                        Modifier.fillMaxWidth().selectable(i == picked, role = Role.RadioButton) {
                            close()
                            pick(i)
                        }.heightIn(min = 52.dp).padding(horizontal = 24.dp, vertical = 10.dp),
                        horizontalArrangement = Arrangement.spacedBy(12.dp), verticalAlignment = Alignment.CenterVertically,
                    ) {
                        Text(choice, Modifier.weight(1f), color = Theme.colors.ink, fontWeight = if (i == picked) FontWeight.SemiBold else null)
                        if (i == picked) TextIcon(R.drawable.check, 20.dp, Theme.colors.accent)
                    }
                }
            }
        }
    }
}

/** The fields in it get a keyboard with digits and a colon, which none of Compose's own kinds has. */
@OptIn(ExperimentalComposeUiApi::class)
@Composable
fun TimeKeyboard(content: @Composable () -> Unit) = InterceptPlatformTextInput(
    { request, next ->
        next.startInputMethod(PlatformTextInputMethodRequest { info ->
            request.createInputConnection(info).also { info.inputType = InputType.TYPE_CLASS_DATETIME or InputType.TYPE_DATETIME_VARIATION_TIME }
        })
    },
    content,
)
