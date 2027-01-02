package live.bookworms.app.friends

import androidx.compose.foundation.clickable
import androidx.compose.foundation.gestures.detectTapGestures
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.FlowRow
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.WindowInsets
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.ime
import androidx.compose.foundation.layout.offset
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.relocation.BringIntoViewRequester
import androidx.compose.foundation.relocation.bringIntoViewRequester
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberUpdatedState
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.focus.onFocusChanged
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.hapticfeedback.HapticFeedbackType
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.layout.onSizeChanged
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.platform.LocalHapticFeedback
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.input.KeyboardCapitalization
import androidx.compose.ui.unit.dp
import java.time.Instant
import java.time.ZoneId
import live.bookworms.app.R
import live.bookworms.app.design.Beside
import live.bookworms.app.design.Choice
import live.bookworms.app.design.FormPart
import live.bookworms.app.design.GlassField
import live.bookworms.app.design.MenuButton
import live.bookworms.app.design.PillButton
import live.bookworms.app.design.TextButton
import live.bookworms.app.design.Theme
import live.bookworms.app.design.reaching
import live.bookworms.app.design.seen
import live.bookworms.app.library.Outcome
import live.bookworms.rules.Days
import live.bookworms.rules.Meetings
import live.bookworms.rules.WordFilter
import live.bookworms.rules.Words

/** What can be done with something that was said, a [thing] such as a reply: whoever's [own] it is may [take] it away, called [removal]; on your page ([mine]) you may do that with anybody's or [report] it, and elsewhere only report it. */
internal class SaidMoves(val thing: String, val removal: String, val take: () -> Unit, val report: () -> Unit, val own: Boolean, val mine: Boolean, val busy: Boolean) {
    val inMenu get() = mine && !own
}

private val Small @Composable get() = Theme.footnote.copy(fontWeight = FontWeight.Medium)

/**
 * Who said it, when, and what, with their [picture], which [open]s their page. Both that can be done
 * with somebody's words on your own page are in a menu, also when the line is held; else the one thing
 * stands at the end. [beside] stands by their name.
 */
@Composable
internal fun SaidRow(
    name: String, at: String, words: String, covers: Boolean, now: Instant, moves: SaidMoves, modifier: Modifier = Modifier, ink: Color = Theme.colors.ink,
    open: (() -> Unit)?, beside: (@Composable () -> Unit)? = null, picture: @Composable () -> Unit,
) {
    var asked by remember { mutableStateOf(false) }
    val does = @Composable {
        if (moves.inMenu) MenuButton("More for ${Words.possessive(name)} ${moves.thing}", asked, { asked = it }, choices = listOf(Choice(moves.removal, R.drawable.remove, danger = true, enabled = !moves.busy, pick = moves.take), Choice("Report", R.drawable.flag, apart = true, pick = moves.report)))
        else if (moves.own) TextButton(moves.removal, moves.take, enabled = !moves.busy, style = Small)
        else TextButton("Report", moves.report, style = Small)
    }
    SaidLine(name, open, modifier, if (moves.inMenu) ({ asked = true }) else null, does, picture) {
        FlowRow(horizontalArrangement = Arrangement.spacedBy(6.dp), verticalArrangement = Arrangement.spacedBy(2.dp), itemVerticalAlignment = Alignment.CenterVertically) {
            SaidBy(name)
            beside?.invoke()
            Text(Days.noteTime(Days.instant(at), now, ZoneId.systemDefault()), color = Theme.colors.inkMuted, style = Theme.footnote)
        }
        Text(WordFilter.shown(words, covers), color = ink, style = Theme.callout)
    }
}

/** Holding it does this, where a button for the same is at hand: TalkBack isn't told of it. */
@Composable
internal fun Modifier.holding(hold: (() -> Unit)?): Modifier {
    val touch = LocalHapticFeedback.current
    val act by rememberUpdatedState(hold)
    return if (hold == null) this else pointerInput(Unit) {
        detectTapGestures(onLongPress = {
            touch.performHapticFeedback(HapticFeedbackType.LongPress)
            act?.invoke()
        })
    }
}

/** Who said it. */
@Composable
internal fun SaidBy(name: String, modifier: Modifier = Modifier) = Text(name, modifier, color = Theme.colors.ink, style = Theme.callout.copy(fontWeight = FontWeight.SemiBold))

/**
 * How something that was said stands on a page: the [picture] of who said it, which [open]s their
 * page, the [words] that TalkBack reads in one go, with more [under] them, and what it [does] at the
 * end. [hold] is what holding it does.
 */
@Composable
internal fun SaidLine(name: String, open: (() -> Unit)?, modifier: Modifier = Modifier, hold: (() -> Unit)? = null, does: @Composable () -> Unit, picture: @Composable () -> Unit, under: @Composable () -> Unit = {}, words: @Composable () -> Unit) {
    Row(Modifier.holding(hold).then(modifier).fillMaxWidth()) {
        val leads = if (open == null) Modifier else Modifier.clip(CircleShape).clickable(role = Role.Button, onClick = open).semantics { contentDescription = "${Words.possessive(name)} page" }
        Box(Modifier.reaching().size(48.dp).then(leads), contentAlignment = Alignment.CenterStart) { Box(Modifier.seen()) { picture() } }
        Column(Modifier.weight(1f).padding(end = if (Theme.largeText) 0.dp else 10.dp)) {
            Column(Modifier.fillMaxWidth().semantics(mergeDescendants = true) {}, verticalArrangement = Arrangement.spacedBy(3.dp)) { words() }
            under()
            // Large words need the whole line.
            if (Theme.largeText) does()
        }
        if (!Theme.largeText) Box(Modifier.offset(y = (-14).dp)) { does() }
    }
}

/**
 * The box to write in, and the [button] that sends what's in it. It takes [most] letters, which are
 * counted once the end is [near]. What's longer is kept, and waits until it's shorter. All of it stays above the keyboard while it's written in.
 */
@Composable
internal fun WriteBox(draft: Draft, label: String, most: Int, near: Int, button: String, name: String = label, send: suspend (String) -> Outcome) {
    val busy = draft.saving.busy
    val length = draft.text.text.length
    val long = Meetings.tooLong("${draft.text.text.trim()}", most)
    Box(Modifier.staysWhileWriting()) {
        FormPart(wrong = long ?: (draft.saving.answer as? Outcome.Failed)?.words) {
            GlassField(draft.text, label, name = name, lines = 6, enabled = !busy, wrong = long != null, keyboard = KeyboardOptions(KeyboardCapitalization.Sentences))
            Beside(Modifier.fillMaxWidth()) {
                Text(if (length > most - near) "$length/$most" else "", color = Theme.colors.inkMuted, style = Theme.footnote.copy(fontFeatureSettings = "tnum"))
                PillButton(button, { draft.text.text.toString().let { words -> draft.saving.run { send(words) } } }, enabled = draft.text.text.isNotBlank() && long == null, working = busy)
            }
        }
    }
}

/** Keeps all of it on the screen while something in it is written in, as the keyboard comes up and as it grows. */
@Composable
internal fun Modifier.staysWhileWriting(): Modifier {
    val view = remember { BringIntoViewRequester() }
    var writing by remember { mutableStateOf(false) }
    var high by remember { mutableIntStateOf(0) }
    val keyboard = WindowInsets.ime.getBottom(LocalDensity.current)
    LaunchedEffect(writing, keyboard, high) { if (writing && keyboard > 0) view.bringIntoView() }
    return bringIntoViewRequester(view).onFocusChanged { writing = it.hasFocus }.onSizeChanged { high = it.height }
}
