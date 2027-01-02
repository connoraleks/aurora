package live.bookworms.app.messages

import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.FlowRow
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.text.input.rememberTextFieldState
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Modifier
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import live.bookworms.app.R
import live.bookworms.app.design.Choice
import live.bookworms.app.design.ChoiceMenu
import live.bookworms.app.design.RoundButton
import live.bookworms.app.design.SmallPill
import live.bookworms.app.design.Theme
import live.bookworms.app.design.WordsSheet
import live.bookworms.app.library.Outcome
import live.bookworms.rules.Chat
import live.bookworms.rules.ChatMessage
import live.bookworms.rules.Conversation
import live.bookworms.rules.Discussion

/** What the page asks or opens for a message before anything happens to it. */
internal class MessageAsks(val reply: (ChatMessage) -> Unit, val copy: (String) -> Unit, val edit: (ChatMessage) -> Unit, val delete: (ChatMessage) -> Unit, val report: (ChatMessage) -> Unit)

/** What can be done with a [message] that's there to read, besides a reaction. */
internal fun choices(message: ChatMessage, chat: Conversation, reader: ChatReader, model: ChatModel, asks: MessageAsks): List<Choice> = buildList {
    val mine = reader.wrote(message)
    val runs = chat.club?.role?.isAdmin == true
    if (reader.canWrite) add(Choice("Reply", R.drawable.reply) { asks.reply(message) })
    add(Choice("Copy", R.drawable.copy) { asks.copy(reader.words(message)) })
    if (mine && !message.hidden) add(Choice("Edit", R.drawable.edit) { asks.edit(message) })
    if (message.book != null) {
        if (mine || runs && message.coveredByOther) add(Choice("Uncover for everyone", R.drawable.visibility) { model.uncover(message) })
    } else if (!message.hidden) when (chat.books.size) {
        0 -> {}
        1 -> add(Choice("Mark as a spoiler", R.drawable.lock) { model.cover(message, chat.books.single().id) })
        else -> add(Choice("Mark as a spoiler", R.drawable.lock, more = { chat.books.mapIndexed { i, book -> Choice(book.title, under = "Which book does it spoil?".takeIf { i == 0 }) { model.cover(message, book.id) } } }))
    }
    if (mine) {
        add(Choice("Delete", R.drawable.remove, danger = true, apart = true) { asks.delete(message) })
    } else {
        if (runs) add(Choice(if (message.hidden) "Unhide" else "Hide from the club", if (message.hidden) R.drawable.visibility else R.drawable.visibility_off, apart = true) { model.hide(message, !message.hidden) })
        add(Choice("Report", R.drawable.flag, apart = !runs) { asks.report(message) })
    }
}

/** Over the choices: when it was sent, and the reactions you can give it. */
@Composable
internal fun MessageHead(message: ChatMessage, reader: ChatReader, react: (kind: String, on: Boolean) -> Unit) = Column(Modifier.widthIn(max = 280.dp).padding(start = 14.dp, end = 14.dp, top = 8.dp, bottom = 12.dp), Arrangement.spacedBy(14.dp)) {
    Text("Sent ${reader.time(message)}", Modifier.semantics { heading() }, color = Theme.colors.inkMuted, style = Theme.footnote.copy(fontWeight = FontWeight.SemiBold))
    // As close as it takes for all four to fit in one line.
    if (reader.canWrite) FlowRow(horizontalArrangement = Arrangement.spacedBy(4.dp), verticalArrangement = Arrangement.spacedBy(16.dp)) {
        for ((kind, label) in Discussion.REACTIONS) {
            val on = message.reactions.any { it.kind == kind && it.mine }
            SmallPill(label, { react(kind, !on) }, on = on, strong = on)
        }
    }
}

/** Changes what you said. */
@Composable
internal fun EditMessageSheet(message: ChatMessage, save: suspend (String) -> Outcome, tell: (String) -> Unit, close: () -> Unit) {
    val before = message.body.orEmpty()
    WordsSheet("Edit message", "Save", "message edit ${message.id}", rememberTextFieldState(before), before, save, tell, close, box = "Message", most = Chat.LIMIT)
}

/** What can be done with the [chat] itself. */
@Composable
internal fun ChatMore(chat: Conversation, doors: ChatDoors, mute: (Boolean) -> Unit, block: () -> Unit) = Box {
    var open by remember { mutableStateOf(false) }
    RoundButton(R.drawable.more, "More", { open = true })
    ChoiceMenu(open, { open = false }, buildList {
        chat.club?.let { add(Choice("Open the club", R.drawable.groups) { doors.club(it.id) }) }
        chat.friend?.let { add(Choice("View profile", R.drawable.tab_you) { doors.person(it.username) }) }
        add(Choice(if (chat.muted) "Unmute" else "Mute", R.drawable.bell) { mute(!chat.muted) })
        if (chat.friend != null) add(Choice("Block", R.drawable.shield, danger = true, apart = true) { block() })
    })
}
