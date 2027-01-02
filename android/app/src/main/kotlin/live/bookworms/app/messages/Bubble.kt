package live.bookworms.app.messages

import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.combinedClickable
import androidx.compose.foundation.gestures.detectTapGestures
import androidx.compose.foundation.indication
import androidx.compose.foundation.interaction.MutableInteractionSource
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.ColumnScope
import androidx.compose.foundation.layout.FlowRow
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.defaultMinSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.Text
import androidx.compose.material3.ripple
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.draw.drawBehind
import androidx.compose.ui.geometry.CornerRadius
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.PathEffect
import androidx.compose.ui.graphics.drawscope.Stroke
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.semantics.CustomAccessibilityAction
import androidx.compose.ui.semantics.LiveRegionMode
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.customActions
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.semantics.liveRegion
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.semantics.stateDescription
import androidx.compose.ui.text.AnnotatedString
import androidx.compose.ui.text.LinkAnnotation
import androidx.compose.ui.text.SpanStyle
import androidx.compose.ui.text.TextLinkStyles
import androidx.compose.ui.text.buildAnnotatedString
import androidx.compose.ui.text.font.FontStyle
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.text.style.TextDecoration
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.text.withLink
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import java.time.ZoneId
import live.bookworms.app.R
import live.bookworms.app.design.Avatar
import live.bookworms.app.design.Choice
import live.bookworms.app.design.ChoiceMenu
import live.bookworms.app.design.MenuButton
import live.bookworms.app.design.OnCard
import live.bookworms.app.design.SmallPill
import live.bookworms.app.design.TextButton
import live.bookworms.app.design.TextIcon
import live.bookworms.app.design.Theme
import live.bookworms.app.design.reaching
import live.bookworms.app.design.seen
import live.bookworms.rules.Chat
import live.bookworms.rules.ChatBook
import live.bookworms.rules.ChatLinks
import live.bookworms.rules.ChatMessage
import live.bookworms.rules.ChatReply
import live.bookworms.rules.ChatRows
import live.bookworms.rules.ChatState
import live.bookworms.rules.Discussion
import live.bookworms.rules.Percent
import live.bookworms.rules.SharedShelf
import live.bookworms.rules.WordFilter
import live.bookworms.rules.Words

/** Who reads a chat, and what the lines in it need to know of them and of the chat. [mark]: where a book stands in your own library. */
internal class ChatReader(val me: String, val inClub: Boolean, val clubId: String?, val covers: Boolean, val canWrite: Boolean, val mark: (bookId: String) -> SharedShelf.Mine?) {
    val zone: ZoneId = ZoneId.systemDefault()

    fun wrote(message: ChatMessage) = message.author?.id == me
    fun words(message: ChatMessage) = Chat.shown(message, wrote(message), covers)
    fun time(message: ChatMessage) = ChatRows.time(message.at, zone)
}

/** What a tap on a line does, besides leading somewhere. [choices] are those of its menu. [jump] goes to another message, and there's none for one that isn't here. */
internal class BubbleMoves(val doors: ChatDoors, val choices: (ChatMessage) -> List<Choice>, val reveal: (ChatMessage) -> Unit, val react: (ChatMessage, kind: String, on: Boolean) -> Unit, val jump: (id: String) -> (() -> Unit)?)

private enum class Look { Mine, Theirs, Covered, Empty }

private val Corner = RoundedCornerShape(18.dp)
private val Small @Composable get() = Theme.footnote.copy(fontSize = 12.sp, lineHeight = 16.sp)

/** The shape a message sits in. */
@Composable
private fun Bubble(look: Look, modifier: Modifier = Modifier, touches: MutableInteractionSource? = null, content: @Composable ColumnScope.() -> Unit) {
    val ground = when (look) {
        Look.Mine -> Modifier.background(Theme.colors.accent, Corner)
        Look.Theirs -> Modifier.background(Theme.card.surface, Corner).border(1.dp, Theme.card.line, Corner)
        Look.Empty -> Modifier.border(1.dp, Theme.colors.line, Corner)
        Look.Covered -> Modifier.dashed(Theme.colors.lineStrong)
    }
    val inside = @Composable { Column(modifier.clip(Corner).then(ground).then(if (touches == null) Modifier else Modifier.indication(touches, ripple())).padding(horizontal = 14.dp, vertical = 9.dp), verticalArrangement = Arrangement.spacedBy(4.dp), content = content) }
    if (look == Look.Theirs) OnCard(inside) else inside()
}

private fun Modifier.dashed(color: Color) = drawBehind {
    val line = 1.dp.toPx()
    drawRoundRect(color, Offset(line / 2, line / 2), Size(size.width - line, size.height - line), CornerRadius(18.dp.toPx()), Stroke(line, pathEffect = PathEffect.dashPathEffect(floatArrayOf(5.dp.toPx(), 4.dp.toPx()))))
}

/** When a stretch of talk began. */
@Composable
internal fun TimeLabel(label: String) = Text(label, Modifier.fillMaxWidth().padding(top = 16.dp, bottom = 4.dp).semantics { heading() }, color = Theme.colors.inkMuted, textAlign = TextAlign.Center, style = Small.copy(fontWeight = FontWeight.Medium))

/** The club's own news, such as a new poll. It leads to its page. */
@Composable
internal fun EventLine(message: ChatMessage, reader: ChatReader, doors: ChatDoors) {
    val words = message.event?.let { Chat.eventLine(it, if (reader.wrote(message)) "You" else message.authorName, reader.zone) } ?: return
    val place = reader.clubId?.let { Chat.eventPlace(message.event!!, it, message.author) }
    Box(
        Modifier.fillMaxWidth().then(if (place == null) Modifier else Modifier.clip(Corner).clickable(role = Role.Button) { doors.place(place) }).heightIn(min = 48.dp).padding(horizontal = 24.dp, vertical = 4.dp),
        contentAlignment = Alignment.Center,
    ) { Text(words, color = Theme.colors.inkMuted, textAlign = TextAlign.Center, textDecoration = if (place == null) null else TextDecoration.Underline, style = Small) }
}

/** What somebody said. [first]: what's over it isn't theirs, so it says who they are. [card] is the book it shares by its link. */
@Composable
internal fun MessageRow(message: ChatMessage, first: Boolean, cards: Map<String, ChatBook?>, reader: ChatReader, moves: BubbleMoves) {
    val mine = reader.wrote(message)
    val who = message.author
    val named = reader.inClub && !mine
    Row(Modifier.fillMaxWidth().padding(top = if (first) 12.dp else 4.dp), Arrangement.spacedBy(8.dp, if (mine) Alignment.End else Alignment.Start)) {
        if (named) {
            // The name over it leads to the same page, for TalkBack too.
            if (first) Avatar(who?.avatarUrl, message.authorName, Modifier.size(28.dp).then(if (who == null) Modifier else Modifier.pointerInput(who) { detectTapGestures { moves.doors.person(who.username) } }))
            else Spacer(Modifier.width(28.dp))
        }
        Column(Modifier.weight(1f, fill = false).padding(start = if (mine) 48.dp else 0.dp, end = if (mine) 0.dp else 40.dp), Arrangement.spacedBy(4.dp), if (mine) Alignment.End else Alignment.Start) {
            if (named && first) {
                val style = Small.copy(fontWeight = FontWeight.Medium)
                if (who == null) Text(message.authorName, Modifier.padding(horizontal = 4.dp), color = Theme.colors.inkMuted, style = style)
                else TextButton(message.authorName, { moves.doors.person(who.username) }, Modifier.padding(horizontal = 4.dp).reaching(), style = style)
            }
            Said(message, mine, cards, reader, moves)
            if (message.reactions.isNotEmpty()) FlowRow(horizontalArrangement = Arrangement.spacedBy(6.dp), verticalArrangement = Arrangement.spacedBy(16.dp)) {
                for (one in message.reactions) {
                    val (label, count) = (Discussion.REACTIONS[one.kind] ?: one.kind) to Words.formatCount(one.count)
                    SmallPill("$label $count", { moves.react(message, one.kind, !one.mine) }, says = "$label, $count", enabled = reader.canWrite, on = one.mine, strong = one.mine)
                }
            }
            Chat.foot(message)?.let { Text(it, Modifier.padding(horizontal = 4.dp), color = Theme.colors.inkMuted, style = Small) }
        }
    }
}

/** Its words in their bubble, and the book they share under it. */
@Composable
private fun Said(message: ChatMessage, mine: Boolean, cards: Map<String, ChatBook?>, reader: ChatReader, moves: BubbleMoves) {
    val words = reader.words(message)
    val told = Modifier.semantics(mergeDescendants = true) { stateDescription = "${if (mine) "You" else message.authorName}, ${reader.time(message)}" }
    when (message.state) {
        ChatState.Deleted, ChatState.Hidden -> Bubble(Look.Empty, told) { Text(Chat.gone(message.state), color = Theme.colors.inkMuted, fontStyle = FontStyle.Italic, style = Theme.footnote) }
        ChatState.Covered -> Bubble(Look.Covered, told) {
            Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                TextIcon(R.drawable.lock, 16.dp, Theme.colors.inkMuted)
                Text(Chat.coverLine(message.book?.title ?: "a book", message.percent ?: 100.0), color = Theme.colors.inkMuted, style = Theme.footnote)
            }
            if (message.canReveal) TextButton("Show anyway", { moves.reveal(message) }, color = Theme.colors.accent, style = Theme.footnote.copy(fontWeight = FontWeight.SemiBold))
        }
        ChatState.Open -> {
            val link = remember(words) { ChatLinks.shared(words) }
            val book = link?.let { cards[it.id] }
            val left = if (book == null) words else link.words
            var open by remember { mutableStateOf(false) }
            val choices = moves.choices(message)
            val head = @Composable {
                MessageHead(message, reader) { kind, on ->
                    open = false
                    moves.react(message, kind, on)
                }
            }
            val spoken = left.isNotEmpty() || book == null || message.reply != null || message.book != null
            if (spoken) Pressed({ open = true }, choices, mine, told) { touches ->
                Spoken(message, left, mine, reader, moves, Modifier.seen(), touches)
                ChoiceMenu(open, { open = false }, choices, head)
            }
            // A tap on the book opens it, so what has no words gets a button for its menu.
            if (book != null) Row(verticalAlignment = Alignment.CenterVertically) {
                BookLinkCard(book, reader.mark(book.id), Modifier.weight(1f, fill = false).then(told), hold = { open = true }) { moves.doors.book(book.id) }
                if (!spoken) MenuButton("More about this message", open, { open = it }, choices = choices, head = head)
            }
        }
    }
}

/** A bubble whose menu opens with a tap, or a finger that stays. TalkBack also has the plain [choices] right on it. */
@Composable
private fun Pressed(open: () -> Unit, choices: List<Choice>, mine: Boolean, told: Modifier, content: @Composable (MutableInteractionSource) -> Unit) {
    val touches = remember { MutableInteractionSource() }
    Box(
        Modifier.reaching().then(told).combinedClickable(touches, null, onClickLabel = "Open its menu", onLongClick = open, onClick = open)
            .semantics { customActions = choices.filter { it.more == null }.map { CustomAccessibilityAction(it.label) { it.pick(); true } } }.defaultMinSize(48.dp, 48.dp),
        contentAlignment = if (mine) Alignment.CenterEnd else Alignment.CenterStart,
    ) { content(touches) }
}

@Composable
private fun Spoken(message: ChatMessage, words: String, mine: Boolean, reader: ChatReader, moves: BubbleMoves, told: Modifier, touches: MutableInteractionSource? = null) = Bubble(if (mine) Look.Mine else Look.Theirs, told, touches) {
    val ink = if (mine) Theme.colors.accentInk else Theme.colors.ink
    message.reply?.let { Quote(it, mine, reader, moves.jump(it.id)) }
    message.book?.let { book ->
        TextButton(
            book.title + message.percent?.let { " · ${Percent.text(it)}" }.orEmpty(), { moves.doors.book(book.id) }, Modifier.reaching(),
            color = if (mine) ink else Theme.colors.accent, style = Small.copy(fontWeight = FontWeight.SemiBold),
        )
    }
    if (words.isNotEmpty()) Text(linked(words, moves.doors.link), color = ink, style = Theme.callout)
}

/** What it answers. A tap [goes][jump] there. */
@Composable
private fun Quote(reply: ChatReply, mine: Boolean, reader: ChatReader, jump: (() -> Unit)?) {
    val ink = if (mine) Theme.colors.accentInk else Theme.colors.inkMuted
    val name = reply.authorName ?: Chat.FORMER
    val words = reply.body?.let { WordFilter.shown(it, reader.covers) } ?: Chat.gone(reply.state)
    val line = if (mine) ink else Theme.colors.lineStrong
    Box(
        if (jump == null) Modifier else Modifier.reaching().clip(RoundedCornerShape(8.dp)).clickable(onClickLabel = "Go to it", role = Role.Button, onClick = jump).defaultMinSize(48.dp, 48.dp).semantics { contentDescription = "In reply to $name: $words" },
        contentAlignment = Alignment.CenterStart,
    ) {
        Column(Modifier.seen().drawBehind { drawRoundRect(line, size = Size(2.dp.toPx(), size.height), cornerRadius = CornerRadius(1.dp.toPx())) }.padding(start = 10.dp)) {
            Text(name, color = ink, style = Small.copy(fontWeight = FontWeight.SemiBold))
            Text(words, color = ink, maxLines = 2, overflow = TextOverflow.Ellipsis, style = Small)
        }
    }
}

/** With the web addresses in it as links. */
private fun linked(words: String, open: (String) -> Unit): AnnotatedString = buildAnnotatedString {
    for (part in ChatLinks.parts(words)) {
        if (part.isLink) withLink(LinkAnnotation.Clickable("link", TextLinkStyles(SpanStyle(textDecoration = TextDecoration.Underline))) { open(part.text) }) { append(part.text) } else append(part.text)
    }
}

/** A message you just wrote, until the chat has it. */
@Composable
internal fun OutgoingRow(one: Outgoing, reader: ChatReader, moves: BubbleMoves, again: () -> Unit, drop: () -> Unit) = Column(Modifier.fillMaxWidth().padding(start = 48.dp, top = 12.dp), Arrangement.spacedBy(4.dp), Alignment.End) {
    val as_ = remember(one) { ChatMessage(one.clientId, "", body = one.body, book = one.book, reply = one.replyTo) }
    Spoken(as_, one.body, true, reader, moves, Modifier.semantics(mergeDescendants = true) { stateDescription = "You" })
    if (one.problem == null) {
        Text("Sending…", Modifier.padding(horizontal = 4.dp), color = Theme.colors.inkMuted, style = Small)
        return@Column
    }
    Text(one.problem, Modifier.semantics { liveRegion = LiveRegionMode.Polite }, color = Theme.colors.danger, textAlign = TextAlign.End, style = Theme.footnote)
    FlowRow(Modifier.padding(top = 4.dp), horizontalArrangement = Arrangement.spacedBy(8.dp), verticalArrangement = Arrangement.spacedBy(16.dp)) {
        SmallPill("Try again", again)
        SmallPill("Remove", drop)
    }
}
