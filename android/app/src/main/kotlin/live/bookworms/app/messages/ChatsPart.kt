package live.bookworms.app.messages

import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.lazy.LazyListScope
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.foundation.text.input.clearText
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalFocusManager
import androidx.compose.ui.semantics.clearAndSetSemantics
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.input.ImeAction
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import java.time.Instant
import java.time.ZoneId
import kotlinx.coroutines.launch
import live.bookworms.app.R
import live.bookworms.app.design.Avatar
import live.bookworms.app.design.Badge
import live.bookworms.app.design.BookCover
import live.bookworms.app.design.ClearButton
import live.bookworms.app.design.EmptyNote
import live.bookworms.app.design.GlassField
import live.bookworms.app.design.GlassPanel
import live.bookworms.app.design.Lines
import live.bookworms.app.design.PillButton
import live.bookworms.app.design.PillKind
import live.bookworms.app.design.SmallPill
import live.bookworms.app.design.TextIcon
import live.bookworms.app.design.Theme
import live.bookworms.app.design.TouchRow
import live.bookworms.app.design.Waiting
import live.bookworms.app.friends.NotLoaded
import live.bookworms.app.library.OutOfDate
import live.bookworms.app.library.WhenSlow
import live.bookworms.app.shell.Headed
import live.bookworms.rules.Ages
import live.bookworms.rules.Chat
import live.bookworms.rules.Conversation
import live.bookworms.rules.Person
import live.bookworms.rules.Words

/** To a chat by its id, or to the one with somebody, whether or not there's one yet. */
class MessageDoors(val chat: (conversation: String) -> Unit, val write: (Person) -> Unit)

/**
 * Your clubs' chats and your messages with friends, the newest first (MessagesView on the iPhone). A new one is
 * [begun][begin] from here, and one that's there is looked for by name. [covers]: others' swear words are covered.
 */
internal fun LazyListScope.chatsPart(store: ChatsStore, me: String, shown: ChatsShown, covers: Boolean, now: Instant, open: (String) -> Unit, begin: () -> Unit) {
    item("heading") {
        Headed(COLUMN, { Text("Messages", Modifier.semantics { heading() }, style = Theme.display(28)) }) {
            SmallPill("New message", begin, icon = R.drawable.edit, strong = true)
        }
    }
    val chats = shown.chats
    val trouble = shown.trouble
    val looking = shown.words.isNotEmpty() || store.text.text.isNotBlank()
    if (!chats.isNullOrEmpty() || looking) item("box") { LookFor(store) }
    when {
        chats == null -> item("waiting") { if (trouble == null) WhenSlow { Waiting("Loading your messages", COLUMN) } else NotLoaded(trouble, "your messages", store::load) }
        else -> {
            if (trouble != null) item("old") { OutOfDate(trouble, COLUMN, what = "messages") }
            when {
                chats.isNotEmpty() -> item("chats") {
                    GlassPanel(COLUMN, padding = 0.dp) {
                        Box(Modifier.padding(horizontal = 18.dp, vertical = 4.dp)) { Lines(chats, { it.id }) { ChatRow(it, me, covers, now, hushed = it.id in shown.hushed) { open(it.id) } } }
                    }
                }
                looking -> item("nobody") { Box(COLUMN) { EmptyNote("Nobody by that name", "You haven't written with them yet.") { PillButton("New message", begin) } } }
                // With trouble it isn't known that there still are none.
                trouble == null -> item("none") { Box(COLUMN) { EmptyNote("No messages yet", "Write to a friend, or join a club and its chat shows up here.") { PillButton("Message a friend", begin) } } }
            }
            if (shown.more && chats.isNotEmpty()) item("more") {
                val scope = rememberCoroutineScope()
                Box(COLUMN, contentAlignment = Alignment.Center) { PillButton(if (shown.adding) "Loading…" else "Show more", { scope.launch { store.more() } }, kind = PillKind.Secondary, enabled = !shown.adding) }
            }
        }
    }
}

/** A line of text stays one that's easy to read. */
private val COLUMN = Modifier.widthIn(max = 720.dp).fillMaxWidth()

@Composable
private fun LookFor(store: ChatsStore) {
    val keys = LocalFocusManager.current
    val find = { store.find(store.text.text.toString()) }
    GlassField(
        store.text, "Search friends and clubs", COLUMN, keyboard = KeyboardOptions(autoCorrectEnabled = false, imeAction = ImeAction.Search),
        onChange = { find() }, onSubmit = { keys.clearFocus() },
        start = { TextIcon(R.drawable.tab_search, 20.dp, Theme.card.inkMuted, Modifier.padding(end = 8.dp)) },
        end = {
            if (store.text.text.isNotEmpty()) ClearButton {
                store.text.clearText()
                find()
            }
        },
    )
}

/** Who it's with, what was said last and when, and how much of it is new. [hushed]: what was said last isn't for you. */
@Composable
private fun ChatRow(one: Conversation, me: String, covers: Boolean, now: Instant, hushed: Boolean, open: () -> Unit) = TouchRow(open) {
    val large = Theme.largeText
    Picture(one)
    val name = @Composable { room: Modifier ->
        Text(one.name, room, color = Theme.colors.ink, maxLines = if (large) 2 else 1, overflow = TextOverflow.Ellipsis, style = Theme.callout.copy(fontWeight = if (one.waits > 0) FontWeight.Bold else FontWeight.SemiBold))
    }
    val last = @Composable { room: Modifier ->
        Text(if (hushed) "" else Chat.preview(one, me, covers, ZoneId.systemDefault()), room, color = if (one.waits > 0) Theme.colors.ink else Theme.colors.inkMuted, maxLines = if (large) 2 else 1, overflow = TextOverflow.Ellipsis, style = Theme.footnote)
    }
    val age = @Composable { one.last?.let { Small(Ages.short(it.at, now), Ages.spoken(it.at, now)) } ?: Unit }
    val waits = @Composable {
        if (one.muted) Small("Muted") else if (one.waits > 0) Badge(Words.upTo99(one.waits), says = Words.fresh(one.waits))
    }
    Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(2.dp)) {
        if (large) {
            // The words have all of the width.
            name(Modifier)
            last(Modifier)
            Beside(age, waits)
        } else {
            Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                name(Modifier.weight(1f).alignByBaseline())
                Box(Modifier.alignByBaseline()) { age() }
            }
            Row(horizontalArrangement = Arrangement.spacedBy(8.dp), verticalAlignment = Alignment.CenterVertically) {
                last(Modifier.weight(1f))
                waits()
            }
        }
    }
}

@Composable
private fun Beside(start: @Composable () -> Unit, end: @Composable () -> Unit) = Row(Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.SpaceBetween, verticalAlignment = Alignment.CenterVertically) {
    Box { start() }
    Box { end() }
}

@Composable
private fun Small(words: String, says: String? = null) = Text(words, if (says == null) Modifier else Modifier.clearAndSetSemantics { contentDescription = says }, color = Theme.colors.inkMuted, maxLines = 1, style = Theme.footnote)

/** Your friend, or the book the club reads. The row says who and what. */
@Composable
private fun Picture(one: Conversation) = Box(Modifier.width(40.dp).clearAndSetSemantics {}, contentAlignment = Alignment.Center) {
    val book = one.club?.book
    if (book != null) BookCover(book.title, book.authors.firstOrNull(), book.coverUrl, Modifier.width(30.dp), small = true) else Avatar(one.friend?.avatarUrl, one.name, Modifier.size(40.dp))
}
