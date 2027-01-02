package live.bookworms.app.design

import androidx.activity.compose.BackHandler
import androidx.annotation.DrawableRes
import androidx.compose.foundation.ScrollState
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.ColumnScope
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.imePadding
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.ModalBottomSheet
import androidx.compose.material3.ModalBottomSheetProperties
import androidx.compose.material3.SheetValue
import androidx.compose.material3.Text
import androidx.compose.material3.rememberBottomSheetState
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.rememberUpdatedState
import androidx.compose.runtime.saveable.Saver
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.input.nestedscroll.NestedScrollConnection
import androidx.compose.ui.input.nestedscroll.NestedScrollSource
import androidx.compose.ui.input.nestedscroll.nestedScroll
import androidx.compose.ui.input.pointer.PointerEventPass
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.res.painterResource
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.lifecycle.ViewModel
import androidx.lifecycle.viewModelScope
import androidx.lifecycle.viewmodel.compose.viewModel
import kotlinx.coroutines.launch
import kotlinx.serialization.json.Json
import live.bookworms.app.R
import live.bookworms.app.library.Outcome

/** What a sheet is for, at the end of its top line. While [working] it turns, and does nothing. It isn't [enabled] while something it needs is missing. */
class SheetAction(val label: String, val working: Boolean = false, val enabled: Boolean = true, val run: () -> Unit)

/**
 * A sheet over the page. Its top line stays while the rest scrolls, also over the keyboard. With
 * something [unsaved] every way out asks first: the ✕, a swipe, Back and a tap beside it. Once
 * it's [done] it goes by itself. [close] is called when it's off the screen. [way] is what TalkBack calls
 * the ✕, for a sheet with nothing to cancel. What's unsaved is something you wrote, or choices when
 * there's a [save] to offer. A [full] one is as high as it can be from the start,
 * so what you type in stays in place while the rest comes and goes. The [foot] stays under what scrolls,
 * and [over] lies over all of it. What has to be done [before] it goes is done first. A sheet with steps
 * has an arrow [back] to the one before, which the phone's own Back takes too. The ✕ stands at the end then,
 * so such a step has no [action]. [leaving] is what it asks when what's unsaved isn't something you wrote.
 */
@OptIn(ExperimentalMaterial3Api::class)
@Composable
fun AppSheet(
    title: String, close: () -> Unit, unsaved: Boolean = false, done: Boolean = false, action: SheetAction? = null,
    scroll: ScrollState = rememberScrollState(), way: String = "Cancel", full: Boolean = false,
    save: (() -> Unit)? = null, foot: (@Composable () -> Unit)? = null, before: Before? = null, over: (@Composable () -> Unit)? = null, back: (() -> Unit)? = null, leaving: Leaving = Leaving(), content: @Composable ColumnScope.() -> Unit,
) = OnCard {
    var asking by remember { mutableStateOf(false) }
    var going by remember { mutableStateOf(false) }
    val keep by rememberUpdatedState(unsaved)
    val first by rememberUpdatedState(before)
    val scope = rememberCoroutineScope()
    var settling by remember { mutableStateOf(false) }
    var settled by remember { mutableStateOf(false) }
    val sheet = rememberBottomSheetState(SheetValue.Hidden, setOf(SheetValue.Hidden, SheetValue.Expanded)) { to ->
        if (to == SheetValue.Hidden && keep && !going) {
            asking = true
            false
        } else if (to == SheetValue.Hidden && !going && first?.waits?.invoke() == true) {
            if (!settling) scope.launch {
                settling = true
                settled = first?.settle?.invoke() != false
                settling = false
            }
            false
        } else {
            true
        }
    }
    fun leave() {
        scope.launch { sheet.hide() }.invokeOnCompletion { if (!sheet.isVisible) close() }
    }
    LaunchedEffect(done || settled) {
        if (done || settled) {
            going = true
            sheet.hide()
            close()
        }
    }
    ModalBottomSheet(
        // Back calls this also when the sheet stays, to ask.
        onDismissRequest = { if (!sheet.isVisible) close() },
        sheetState = sheet, dragHandle = null, shape = RoundedCornerShape(topStart = 28.dp, topEnd = 28.dp),
        containerColor = Theme.card.surfaceRaised, contentColor = Theme.card.ink,
        properties = ModalBottomSheetProperties(shouldDismissOnBackPress = back == null),
    ) {
        BackHandler(back != null) { back?.invoke() }
        Box {
            Column(Modifier.fillMaxWidth().staysUnlessPulled().imePadding()) {
                Row(Modifier.fillMaxWidth().padding(start = 8.dp, end = 12.dp, top = 10.dp, bottom = 6.dp), horizontalArrangement = Arrangement.spacedBy(4.dp), verticalAlignment = Alignment.CenterVertically) {
                    val away = @Composable { TopButton(R.drawable.close, way, ::leave) }
                    if (back == null) away() else TopButton(R.drawable.back, "Back", back)
                    Text(title, Modifier.weight(1f).semantics { heading() }, textAlign = TextAlign.Center, maxLines = 2, overflow = TextOverflow.Ellipsis, style = Theme.display(20, most = 1.3f))
                    if (back != null) away() else if (action == null) Box(Modifier.size(48.dp)) else Action(action)
                }
                Column(
                    Modifier.weight(1f, fill = full).verticalScroll(scroll).padding(start = 20.dp, end = 20.dp, top = 8.dp, bottom = if (foot == null) 28.dp else 12.dp),
                    verticalArrangement = Arrangement.spacedBy(24.dp), content = content,
                )
                if (foot != null) Box(Modifier.padding(start = 20.dp, end = 20.dp, top = 8.dp, bottom = 16.dp)) { foot() }
            }
            if (over != null) Box(Modifier.matchParentSize()) { over() }
        }
    }
    if (asking) {
        val discard = {
            going = true
            leave()
        }
        if (save == null) Question(leaving.words, leaving.action, discard, keep = leaving.keep) { asking = false }
        else Question("Save your changes?", "Discard", discard, keep = "Keep editing", other = "Save" to save, loses = false) { asking = false }
    }
}

/** Asks before what you did in a sheet is lost. [action] loses it. */
class Leaving(val words: String = "Discard what you wrote?", val action: String = "Discard", val keep: String = "Keep writing")

/** What a sheet does before it goes: [settle] what [waits]. It stays when that's false. */
class Before(val waits: () -> Boolean, val settle: suspend () -> Boolean)

/**
 * Scrolling back past the top of what's in a sheet pulls the sheet along. With a finger that closes
 * it, but TalkBack and a mouse wheel would leave it halfway down or off the screen, still open.
 */
@Composable
fun Modifier.staysUnlessPulled(): Modifier {
    val pull = remember { Pull() }
    return nestedScroll(pull).pointerInput(pull) {
        awaitPointerEventScope { while (true) pull.finger = awaitPointerEvent(PointerEventPass.Initial).changes.any { it.pressed } }
    }
}

private class Pull : NestedScrollConnection {
    var finger = false

    override fun onPostScroll(consumed: Offset, available: Offset, source: NestedScrollSource) = if (source == NestedScrollSource.UserInput && !finger) available else Offset.Zero
}

@Composable
private fun TopButton(@DrawableRes icon: Int, says: String, onClick: () -> Unit) =
    IconButton(onClick, Modifier.size(48.dp).semantics { contentDescription = says }) { Icon(painterResource(icon), null, Modifier.size(24.dp), tint = Theme.colors.ink) }

@Composable
private fun Action(action: SheetAction) = Box(contentAlignment = Alignment.Center) {
    if (action.working) {
        Box(Modifier.size(64.dp, 48.dp).semantics { contentDescription = action.label }, contentAlignment = Alignment.Center) {
            CircularProgressIndicator(Modifier.size(22.dp), color = Theme.colors.accent, strokeWidth = 2.5.dp)
        }
    } else {
        TextButton(action.label, action.run, Modifier.padding(horizontal = 8.dp), action.enabled, color = if (action.enabled) Theme.colors.accent else Theme.colors.inkFaint, style = Theme.body.copy(fontWeight = FontWeight.SemiBold))
    }
}

/** What the sheet called [name] is saving. */
@Composable
fun rememberSaving(name: String): Saving = viewModel(key = name) { Saving() }.also { LaunchedEffect(it) { it.shown() } }

/**
 * What a sheet is saving. It lives with the page under the sheet, so it goes on and its [answer]
 * waits while the phone turns.
 */
open class Saving : ViewModel() {
    var busy by mutableStateOf(false)
        private set

    /** What came of the last [run]. */
    var answer by mutableStateOf<Outcome?>(null)
        private set
    private var tell: ((String) -> Unit)? = null

    /** What's being saved, or was, comes from before the sheet was opened again. */
    private var before = false

    /** The sheet can go. Not when it's saved what came before, and there's something [unsaved] since. */
    fun done(unsaved: Boolean) = answer == Outcome.Saved && !(before && unsaved)

    /** The sheet is there, for the first time or once more. What's still being saved is told in it. */
    fun shown() {
        if (tell == null) return
        tell = null
        before = busy
    }

    /** A second tap while the first is on its way does nothing. */
    fun run(work: suspend () -> Outcome) {
        if (busy) return
        busy = true
        answer = null
        tell = null
        before = false
        viewModelScope.launch {
            try {
                val came = work()
                val away = tell
                if (away == null) answer = came else if (came is Outcome.Failed) away(came.words)
            } finally {
                busy = false
            }
        }
    }

    /** The [answer] is dealt with. */
    fun told() {
        answer = null
    }

    /** The sheet is gone. When what's still being saved fails, [tell] says so. */
    fun left(tell: (String) -> Unit) {
        this.tell = tell
        answer = null
    }
}

/** Keeps what a page holds while the phone turns, as the text it's sent in. */
inline fun <reified T> keptAsText(): Saver<T, String> = Saver({ Json.encodeToString(it) }, { Json.decodeFromString(it) })
