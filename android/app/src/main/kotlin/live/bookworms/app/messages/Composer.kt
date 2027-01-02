package live.bookworms.app.messages

import android.view.KeyEvent
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.ColumnScope
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.material3.Icon
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.key
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.alpha
import androidx.compose.ui.draw.clip
import androidx.compose.ui.focus.FocusRequester
import androidx.compose.ui.focus.focusRequester
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.hapticfeedback.HapticFeedbackType
import androidx.compose.ui.input.key.Key
import androidx.compose.ui.input.key.KeyEventType
import androidx.compose.ui.input.key.isShiftPressed
import androidx.compose.ui.input.key.key
import androidx.compose.ui.input.key.onPreviewKeyEvent
import androidx.compose.ui.input.key.type
import androidx.compose.ui.platform.LocalHapticFeedback
import androidx.compose.ui.res.painterResource
import androidx.compose.ui.semantics.LiveRegionMode
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.liveRegion
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.input.KeyboardCapitalization
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import live.bookworms.app.R
import live.bookworms.app.design.Choice
import live.bookworms.app.design.ChoiceMenu
import live.bookworms.app.design.GlassField
import live.bookworms.app.design.OnCard
import live.bookworms.app.design.Theme
import live.bookworms.app.design.floating
import live.bookworms.rules.Chat
import live.bookworms.rules.ChatPlace
import live.bookworms.rules.Conversation
import live.bookworms.rules.Meetings

private val Round = RoundedCornerShape(27.dp)

/** What floats over the foot of a chat. */
@Composable
internal fun FootPanel(edge: Color = Theme.card.line, content: @Composable ColumnScope.() -> Unit) = OnCard {
    Column(Modifier.fillMaxWidth().padding(bottom = 6.dp).floating(Round).border(1.dp, edge, Round).clip(Round).padding(3.dp), content = content)
}

/**
 * The box to write in. The book button ties a message to a book: whoever hasn't reached your place in it
 * sees that something is waiting, not the words. The book stays picked for the next message, since one
 * spoiler tends to follow another, and a line in the box always says so.
 */
@Composable
internal fun Composer(model: ChatModel, chat: Conversation, about: ChatPlace?) {
    val focus = remember { FocusRequester() }
    val touch = LocalHapticFeedback.current
    val words = model.draft.text
    val long = Meetings.tooLong("${words.trim()}", Chat.LIMIT)
    val send = { if (model.send()) touch.performHapticFeedback(HapticFeedbackType.Confirm) }
    val answers = model.replyTo
    LaunchedEffect(answers?.id) { if (answers != null) focus.requestFocus() }
    FootPanel(if (long == null) Theme.card.fieldEdge else Theme.card.danger) {
        if (answers != null) Strip("Replying to ${answers.authorName}", answers.body.orEmpty(), "Stop replying") { model.replyTo = null }
        if (about != null) Strip("About ${about.title}", Chat.coverHint(about.percent), "Not about ${about.title}", whole = true) { model.about = null }
        if (long != null) Text(long, Modifier.padding(start = 14.dp, end = 14.dp, top = 8.dp).semantics { liveRegion = LiveRegionMode.Polite }, color = Theme.colors.danger, style = Theme.footnote)
        // On a small phone the words get what's left.
        Row(Modifier.weight(1f, fill = false), verticalAlignment = Alignment.Bottom) {
            if (chat.books.isNotEmpty()) BookButton(chat.books, about) { model.about = it } else Spacer(Modifier.width(13.dp))
            GlassField(
                model.draft, "Message", Modifier.onPreviewKeyEvent {
                    // A keyboard of its own sends with it. The one on the screen starts a new line.
                    if (it.type != KeyEventType.KeyDown || it.key != Key.Enter && it.key != Key.NumPadEnter || it.isShiftPressed || it.nativeKeyEvent.flags and KeyEvent.FLAG_SOFT_KEYBOARD != 0) return@onPreviewKeyEvent false
                    send()
                    true
                },
                name = "Message ${chat.name}", lines = 6, least = 1, bare = true, style = Theme.callout, keyboard = KeyboardOptions(KeyboardCapitalization.Sentences), around = Modifier.weight(1f).focusRequester(focus),
            )
            if (words.isNotBlank()) Box(
                Modifier.size(48.dp).clip(CircleShape).clickable(long == null, role = Role.Button, onClick = send).semantics { contentDescription = "Send" }, contentAlignment = Alignment.Center,
            ) {
                Box(Modifier.size(38.dp).alpha(if (long == null) 1f else 0.4f).background(Theme.colors.primary, CircleShape), contentAlignment = Alignment.Center) { Icon(painterResource(R.drawable.send), null, Modifier.size(22.dp), tint = Theme.colors.primaryInk) }
            } else Spacer(Modifier.width(13.dp))
        }
    }
}

/** Which of its [books] the message is about, each with how far you are in it. */
@Composable
private fun BookButton(books: List<ChatPlace>, about: ChatPlace?, pick: (ChatPlace?) -> Unit) = Box {
    var open by remember { mutableStateOf(false) }
    Box(
        Modifier.size(48.dp).clip(CircleShape).background(if (about == null) Color.Transparent else Theme.colors.accentSoft).clickable(role = Role.Button) { open = true }
            .semantics { contentDescription = about?.let { "About ${it.title}. Change the book" } ?: "Say which book this is about" },
        contentAlignment = Alignment.Center,
    ) { Icon(painterResource(R.drawable.book), null, Modifier.size(22.dp), tint = if (about == null) Theme.colors.inkMuted else Theme.colors.accent) }
    ChoiceMenu(open, { open = false }, books.mapIndexed { i, book -> Choice(book.title, under = "Which book is this about?".takeIf { i == 0 }, picked = book.id == about?.id, note = Chat.placeLine(book.percent)) { pick(book) } } +
        listOfNotNull(about?.let { Choice("Not about a book", apart = true) { pick(null) } }))
}

/** A line over the box on what's being written, and a way to take that off it ([clear]). [whole]: none of the [detail] is left out. */
@Composable
private fun Strip(title: String, detail: String, clear: String, whole: Boolean = false, act: () -> Unit) = Row(Modifier.fillMaxWidth().padding(start = 14.dp), verticalAlignment = Alignment.CenterVertically) {
    Column(Modifier.weight(1f).padding(vertical = 6.dp).semantics(mergeDescendants = true) {}) {
        Text(title, color = Theme.colors.ink, maxLines = 1, overflow = TextOverflow.Ellipsis, style = Theme.footnote.copy(fontWeight = FontWeight.SemiBold))
        if (detail.isNotEmpty()) Text(detail, color = Theme.colors.inkMuted, maxLines = if (whole) Int.MAX_VALUE else if (Theme.largeText) 2 else 1, overflow = TextOverflow.Ellipsis, style = Theme.footnote)
    }
    Box(Modifier.size(48.dp).clip(CircleShape).clickable(role = Role.Button, onClick = act).semantics { contentDescription = clear }, contentAlignment = Alignment.Center) { Icon(painterResource(R.drawable.close), null, Modifier.size(18.dp), tint = Theme.colors.inkMuted) }
}
