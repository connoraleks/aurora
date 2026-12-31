package live.bookworms.app.friends

import androidx.activity.compose.BackHandler
import androidx.compose.foundation.clickable
import androidx.compose.foundation.gestures.detectTapGestures
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.FlowRow
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.offset
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.foundation.text.input.InputTransformation
import androidx.compose.foundation.text.input.TextFieldState
import androidx.compose.foundation.text.input.clearText
import androidx.compose.foundation.text.input.maxLengthTrim
import androidx.compose.foundation.text.input.rememberTextFieldState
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
import androidx.compose.ui.draw.clip
import androidx.compose.ui.hapticfeedback.HapticFeedbackType
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.platform.LocalHapticFeedback
import androidx.compose.ui.res.painterResource
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.input.KeyboardCapitalization
import androidx.compose.ui.unit.dp
import java.time.Instant
import java.time.ZoneId
import live.bookworms.app.R
import live.bookworms.app.book.ReportSheet
import live.bookworms.app.book.Tag
import live.bookworms.app.data.Reply
import live.bookworms.app.design.Avatar
import live.bookworms.app.design.Beside
import live.bookworms.app.design.Choice
import live.bookworms.app.design.ChoiceMenu
import live.bookworms.app.design.FormPart
import live.bookworms.app.design.GlassField
import live.bookworms.app.design.Hint
import live.bookworms.app.design.Lines
import live.bookworms.app.design.PillButton
import live.bookworms.app.design.Problem
import live.bookworms.app.design.Question
import live.bookworms.app.design.Saving
import live.bookworms.app.design.TextButton
import live.bookworms.app.design.Theme
import live.bookworms.app.design.rememberSaving
import live.bookworms.app.design.reaching
import live.bookworms.app.design.seen
import live.bookworms.app.library.Outcome
import live.bookworms.rules.Days
import live.bookworms.rules.Person
import live.bookworms.rules.ReportReason
import live.bookworms.rules.Reviews
import live.bookworms.rules.WordFilter
import live.bookworms.rules.Words

/** What can be done with replies, whatever they're under. */
class ReplyMoves(val send: suspend (words: String) -> Outcome, val remove: suspend (id: String) -> Outcome, val report: suspend (id: String, ReportReason, details: String) -> Outcome, val person: (username: String) -> Unit)

/** A reply that's being written. The page holds it, so it's still there when the replies go and come back. */
class Draft(val text: TextFieldState, val saving: Saving) {
    /** Leaving would lose it. One that's on its way goes on. */
    val waits get() = !saving.busy && text.text.isNotBlank()
}

/** The one of this page. */
@Composable
fun rememberDraft(): Draft {
    val text = rememberTextFieldState()
    val saving = rememberSaving("reply")
    LaunchedEffect(saving.answer) {
        if (saving.answer != Outcome.Saved) return@LaunchedEffect
        text.clearText()
        saving.told()
    }
    return remember(text, saving) { Draft(text, saving) }
}

/** The way [back], which asks first when a [draft] would be lost. */
@Composable
internal fun leaving(draft: Draft, back: () -> Unit): () -> Unit {
    var asks by rememberSaveable { mutableStateOf(false) }
    BackHandler(draft.waits) { asks = true }
    if (asks) Question("Discard what you wrote?", "Discard", back, keep = "Keep writing") { asks = false }
    return { if (draft.waits) asks = true else back() }
}

/** The database takes no more. */
private val Most = InputTransformation.maxLengthTrim(Reviews.MOST_IN_REPLY)

/** How many letters before the end they're counted. */
private const val NEAR = 200

/**
 * The replies under a friend's review, or a shelf they shared, and the box for yours (ReplyThread
 * on the iPhone). [owner] is whose it is: they have the [badge], and may take any reply away.
 */
@Composable
internal fun Replies(replies: List<Reply>, owner: Person, badge: String, me: String, covers: Boolean, now: Instant, draft: Draft, moves: ReplyMoves) {
    val mine = owner.id == me
    var deleting by rememberSaveable { mutableStateOf<String?>(null) }
    var reporting by rememberSaveable { mutableStateOf<String?>(null) }
    val removing = rememberSaving("remove reply")
    Column(verticalArrangement = Arrangement.spacedBy(14.dp)) {
        if (replies.isEmpty()) Hint(if (mine) "No replies yet." else "No replies yet. Be the first.")
        else Lines(replies, { it.id }) { reply ->
            val own = reply.author.id == me
            val delete = { deleting = reply.id }
            val report = { reporting = reply.id }
            ReplyRow(reply, badge.takeIf { reply.author.id == owner.id }, covers, now, moves.person, if (mine && !own) ({ delete to report }) else null) {
                if (own) TextButton("Delete", delete, enabled = !removing.busy, style = Small) else if (!mine) TextButton("Report", report, style = Small)
            }
        }
        Answer(if (mine) "Answer your friends…" else "Reply to ${Words.firstName(owner.displayName)}…", draft, moves.send)
    }
    deleting?.let { id -> Question("Delete this reply?", "Delete", { removing.run { moves.remove(id) } }, "It's deleted for good.") { deleting = null } }
    reporting?.let { id -> ReportSheet("Report reply", { reason, details -> moves.report(id, reason, details) }) { reporting = null } }
    (removing.answer as? Outcome.Failed)?.let { Problem(it.words) { removing.told() } }
}

private val Small @Composable get() = Theme.footnote.copy(fontWeight = FontWeight.Medium)

/** The box, and the button that sends what's in it. */
@Composable
private fun Answer(label: String, draft: Draft, send: suspend (String) -> Outcome) {
    val busy = draft.saving.busy
    val length = draft.text.text.length
    FormPart(wrong = (draft.saving.answer as? Outcome.Failed)?.words) {
        GlassField(draft.text, label, lines = 6, enabled = !busy, keyboard = KeyboardOptions(KeyboardCapitalization.Sentences), typed = Most)
        Beside(Modifier.fillMaxWidth()) {
            // Only once the end is near.
            Text(if (length > Reviews.MOST_IN_REPLY - NEAR) "$length/${Reviews.MOST_IN_REPLY}" else "", color = Theme.colors.inkMuted, style = Theme.footnote)
            PillButton("Reply", { draft.text.text.toString().let { words -> draft.saving.run { send(words) } } }, enabled = draft.text.text.isNotBlank(), working = busy)
        }
    }
}

/** Who said it, when, and what. Its [menu] deletes or reports it, also when the line is held; without one that's what stands at the [end]. */
@Composable
private fun ReplyRow(reply: Reply, badge: String?, covers: Boolean, now: Instant, person: (String) -> Unit, menu: (() -> Pair<() -> Unit, () -> Unit>)?, end: @Composable () -> Unit) {
    val name = reply.author.displayName
    var open by remember { mutableStateOf(false) }
    val touch = LocalHapticFeedback.current
    val held = if (menu == null) Modifier else Modifier.pointerInput(Unit) {
        detectTapGestures(onLongPress = {
            touch.performHapticFeedback(HapticFeedbackType.LongPress)
            open = true
        })
    }
    val does = @Composable {
        if (menu == null) end() else Box {
            Box(Modifier.size(48.dp).clip(CircleShape).clickable(role = Role.Button) { open = true }.semantics { contentDescription = "More for ${Words.possessive(name)} reply" }, contentAlignment = Alignment.Center) {
                Icon(painterResource(R.drawable.more), null, Modifier.size(22.dp), tint = Theme.colors.inkMuted)
            }
            val (delete, report) = menu()
            ChoiceMenu(open, { open = false }, listOf(Choice("Delete", R.drawable.remove, danger = true, pick = delete), Choice("Report", R.drawable.flag, apart = true, pick = report)))
        }
    }
    Row(held.fillMaxWidth().padding(vertical = 10.dp)) {
        Box(
            Modifier.reaching().size(48.dp).clip(CircleShape).clickable(role = Role.Button) { person(reply.author.username) }.semantics { contentDescription = "${Words.possessive(name)} page" },
            contentAlignment = Alignment.CenterStart,
        ) { Avatar(reply.author.avatarUrl, name, Modifier.seen().size(30.dp)) }
        Column(Modifier.weight(1f).padding(end = if (Theme.largeText) 0.dp else 10.dp)) {
            Column(Modifier.fillMaxWidth().semantics(mergeDescendants = true) {}, verticalArrangement = Arrangement.spacedBy(3.dp)) {
                FlowRow(horizontalArrangement = Arrangement.spacedBy(6.dp), verticalArrangement = Arrangement.spacedBy(2.dp), itemVerticalAlignment = Alignment.CenterVertically) {
                    Text(name, color = Theme.colors.ink, style = Theme.callout.copy(fontWeight = FontWeight.SemiBold))
                    if (badge != null) Tag(badge)
                    Text(Days.noteTime(Days.instant(reply.at), now, ZoneId.systemDefault()), color = Theme.colors.inkMuted, style = Theme.footnote)
                }
                Text(WordFilter.shown(reply.body, covers), color = Theme.colors.inkMuted, style = Theme.callout)
            }
            // Large words need the whole line.
            if (Theme.largeText) does()
        }
        if (!Theme.largeText) Box(Modifier.offset(y = (-14).dp)) { does() }
    }
}
