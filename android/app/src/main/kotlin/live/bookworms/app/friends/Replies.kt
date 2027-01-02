package live.bookworms.app.friends

import androidx.activity.compose.BackHandler
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.text.input.TextFieldState
import androidx.compose.foundation.text.input.clearText
import androidx.compose.foundation.text.input.rememberTextFieldState
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Modifier
import androidx.compose.ui.unit.dp
import java.time.Instant
import live.bookworms.app.book.ReportSheet
import live.bookworms.app.book.Tag
import live.bookworms.app.data.Reply
import live.bookworms.app.design.Avatar
import live.bookworms.app.design.Hint
import live.bookworms.app.design.Lines
import live.bookworms.app.design.Problem
import live.bookworms.app.design.Question
import live.bookworms.app.design.Saving
import live.bookworms.app.design.Theme
import live.bookworms.app.design.rememberSaving
import live.bookworms.app.library.Outcome
import live.bookworms.rules.Person
import live.bookworms.rules.ReportReason
import live.bookworms.rules.Reviews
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

/** The way [back], which asks first when a [draft] would be lost that can still be [sent]. */
@Composable
internal fun leaving(draft: Draft, back: () -> Unit, sent: Boolean = true): () -> Unit = leaving(draft.waits && sent, back)

/** The way [back], which asks first while words that were written [waits] to be sent. */
@Composable
internal fun leaving(waits: Boolean, back: () -> Unit): () -> Unit {
    var asks by rememberSaveable { mutableStateOf(false) }
    BackHandler(waits) { asks = true }
    if (asks) Question("Discard what you wrote?", "Discard", back, keep = "Keep writing") { asks = false }
    return { if (waits) asks = true else back() }
}

/** How many letters before the end they're counted. */
private const val NEAR = 200

/**
 * The replies under a friend's review, or a shelf they shared, and the box for yours (ReplyThread
 * on the iPhone). [owner] is whose it is: they have the [badge], and may take any reply away.
 * [none] is what it says without any. Who may only read them has no box ([write]).
 */
@Composable
internal fun Replies(replies: List<Reply>, owner: Person, badge: String, me: String, covers: Boolean, now: Instant, draft: Draft, moves: ReplyMoves, none: String = if (owner.id == me) "No replies yet." else "No replies yet. Be the first.", most: Int = Reviews.MOST_IN_REPLY, write: Boolean = true) {
    val mine = owner.id == me
    var deleting by rememberSaveable { mutableStateOf<String?>(null) }
    var reporting by rememberSaveable { mutableStateOf<String?>(null) }
    val removing = rememberSaving("remove reply")
    Column(verticalArrangement = Arrangement.spacedBy(14.dp)) {
        if (replies.isEmpty()) Hint(none)
        else Lines(replies, { it.id }) { reply ->
            val who = reply.author
            val does = SaidMoves("reply", "Delete", { deleting = reply.id }, { reporting = reply.id }, who.id == me, mine, removing.busy)
            SaidRow(
                who.displayName, reply.at, reply.body, covers, now, does, Modifier.padding(vertical = 10.dp), Theme.colors.inkMuted, open = { moves.person(who.username) },
                beside = if (who.id == owner.id) ({ Tag(badge) }) else null,
            ) { Avatar(who.avatarUrl, who.displayName, Modifier.size(30.dp)) }
        }
        if (write) WriteBox(draft, if (mine) "Answer your friends…" else "Reply to ${Words.firstName(owner.displayName)}…", most, NEAR, "Reply", send = moves.send)
    }
    deleting?.let { id -> Question("Delete this reply?", "Delete", { removing.run { moves.remove(id) } }, "It's deleted for good.") { deleting = null } }
    reporting?.let { id -> ReportSheet("Report reply", { reason, details -> moves.report(id, reason, details) }) { reporting = null } }
    (removing.answer as? Outcome.Failed)?.let { Problem(it.words) { removing.told() } }
}
