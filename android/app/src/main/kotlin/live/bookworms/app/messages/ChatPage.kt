package live.bookworms.app.messages

import androidx.compose.foundation.clickable
import androidx.compose.foundation.indication
import androidx.compose.foundation.interaction.MutableInteractionSource
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.Text
import androidx.compose.material3.ripple
import androidx.compose.runtime.Composable
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.saveable.Saver
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.clearAndSetSemantics
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.Density
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.lifecycle.Lifecycle
import androidx.lifecycle.compose.LocalLifecycleOwner
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import androidx.lifecycle.repeatOnLifecycle
import java.time.Instant
import kotlinx.coroutines.launch
import live.bookworms.app.book.ReportSheet
import live.bookworms.app.data.GlowBook
import live.bookworms.app.design.Avatar
import live.bookworms.app.design.BookCover
import live.bookworms.app.design.EmptyNote
import live.bookworms.app.design.OnCard
import live.bookworms.app.design.Problem
import live.bookworms.app.design.Question
import live.bookworms.app.design.SmallPill
import live.bookworms.app.design.TextButton
import live.bookworms.app.design.Theme
import live.bookworms.app.design.Waiting
import live.bookworms.app.design.copyWords
import live.bookworms.app.design.floating
import live.bookworms.app.design.keptAsText
import live.bookworms.app.design.rememberGlow
import live.bookworms.app.design.rememberSaving
import live.bookworms.app.friends.BlockQuestion
import live.bookworms.app.library.Old
import live.bookworms.app.library.OutOfDate
import live.bookworms.app.library.Outcome
import live.bookworms.app.library.ShelfModel
import live.bookworms.app.library.WhenSlow
import live.bookworms.app.push.LocalAlerts
import live.bookworms.app.push.PushAskBanner
import live.bookworms.app.shell.FootedPage
import live.bookworms.app.shell.PageTitle
import live.bookworms.rules.AppPlace
import live.bookworms.rules.Chat
import live.bookworms.rules.ChatMessage
import live.bookworms.rules.ChatWriting
import live.bookworms.rules.Conversation
import live.bookworms.rules.SharedShelf

/** Where a chat leads. [link] gets a web address somebody wrote, and [place] what the club's news is about. */
class ChatDoors(val person: (username: String) -> Unit, val club: (id: String) -> Unit, val book: (id: String) -> Unit, val place: (AppPlace) -> Unit, val link: (address: String) -> Unit, val settings: () -> Unit)

/**
 * A club's chat, or your messages with a friend (ChatView on the iPhone). It opens at the newest, and earlier
 * ones come as you scroll up. [covers]: swear words of others are covered. It listens, and what's on it counts
 * as read, only while it's the page in front of you.
 */
@Composable
fun ChatPage(model: ChatModel, me: String, shelf: ShelfModel, doors: ChatDoors, covers: Boolean, now: () -> Instant, back: () -> Unit) {
    val shown by model.state.collectAsStateWithLifecycle()
    val books by shelf.books.collectAsStateWithLifecycle()
    val life = LocalLifecycleOwner.current
    // What you typed comes back after Android closed the app.
    rememberSaveable(model.id, saver = Saver({ it.kept() }, { kept -> model.also { it.back(kept) } })) { model.also { it.back(null) } }
    val alerts = LocalAlerts.current
    LaunchedEffect(model, life) {
        life.repeatOnLifecycle(Lifecycle.State.RESUMED) {
            alerts?.opens(model.id)
            launch { model.newest.collect { if (it != null) model.read() } }
            try {
                model.watch()
            } finally {
                alerts?.closes(model.id)
            }
        }
    }
    val chat = shown.conversation
    val said = shown.said
    val book = chat?.club?.book
    val glow = book?.coverUrl?.let { url -> rememberGlow(remember(book) { listOf(GlowBook(book.id, book.title, url)) }) }
    val reader = remember(chat, me, covers, books) { ChatReader(me, chat?.isClub == true, chat?.club?.id, covers, shown.canWrite) { id -> books?.find { it.bookId == id }?.let { SharedShelf.Mine(it.status, it.percent) } } }
    val context = LocalContext.current
    // They keep what they're about, so they stay also when it goes from the chat meanwhile.
    var editing by rememberSaveable(stateSaver = keptAsText<ChatMessage?>()) { mutableStateOf(null) }
    var deleting by rememberSaveable(stateSaver = keptAsText<ChatMessage?>()) { mutableStateOf(null) }
    var reporting by rememberSaveable(stateSaver = keptAsText<ChatMessage?>()) { mutableStateOf(null) }
    var blocks by rememberSaveable { mutableStateOf(false) }
    val asks = remember(model) { MessageAsks({ model.replyTo = it }, context::copyWords, { editing = it }, { deleting = it }) { reporting = it } }
    val removal = rememberSaving("message delete ${model.id}")
    val blocking = rememberSaving("chat block ${model.id}")
    LaunchedEffect(blocking.answer) {
        if (blocking.answer != Outcome.Saved) return@LaunchedEffect
        blocking.told()
        back()
    }
    FootedPage(
        back, glow = glow, end = if (chat == null) null else ({ ChatMore(chat, doors, model::mute) { blocks = true } }),
        title = {
            Column(horizontalAlignment = Alignment.CenterHorizontally, verticalArrangement = Arrangement.spacedBy(8.dp)) {
                if (chat != null) ChatTitle(chat, doors) else if (said == null) PageTitle("Messages")
                if (said != null) shown.trouble?.let { OnCard { OutOfDate(it, Modifier.floating(RoundedCornerShape(16.dp)).padding(horizontal = 14.dp, vertical = 8.dp), "messages") } }
            }
        },
        // With a friend, once something has been said and while there can be more. A club's own page asks for its chat.
        under = {
            if (chat?.friend != null && Chat.writingNote(chat.writing, chat.name) == null && (!said?.messages.isNullOrEmpty() || shown.going.isNotEmpty())) PushAskBanner(chat.name)
        },
        foot = if (chat == null || said == null) null else ({ Foot(model, chat, shown, doors) }),
    ) { around ->
        if (chat != null && said != null) ChatList(model, shown, reader, doors, { choices(it, chat, reader, model, asks) }, around, now)
        else Box(Modifier.fillMaxSize().padding(around).verticalScroll(rememberScrollState())) {
            val trouble = shown.trouble
            when {
                shown.gone -> EmptyNote("This chat isn't open to you anymore.")
                trouble != null -> EmptyNote(if (trouble == Old.Offline) "You're not connected. Connect to see your messages." else "Couldn't load your messages.") { SmallPill("Try again", model::again) }
                else -> WhenSlow { Waiting("Loading your messages") }
            }
        }
    }
    editing?.let { one -> EditMessageSheet(one, { model.edit(one, it) }, model.notes::show) { editing = null } }
    deleting?.let { one -> Question("Delete your message?", "Delete", { removal.run { model.delete(one) } }, "It goes for everyone.") { deleting = null } }
    reporting?.let { one -> ReportSheet("Report message", { reason, details -> model.report(one, reason, details) }, Chat.reportNote(chat?.isClub == true)) { reporting = null } }
    if (blocks && chat != null) BlockQuestion(chat.name, { blocking.run { model.block() } }) { blocks = false }
    for (saving in listOf(removal, blocking)) (saving.answer as? Outcome.Failed)?.let { Problem(it.words) { saving.told() } }
}

/** The box to write in, or why there isn't one. */
@Composable
private fun Foot(model: ChatModel, chat: Conversation, shown: ChatShown, doors: ChatDoors) {
    val note = Chat.writingNote(chat.writing, chat.name) ?: return Composer(model, chat, shown.picked(model.about))
    FootPanel {
        Column(Modifier.fillMaxWidth().padding(horizontal = 18.dp, vertical = 10.dp), horizontalAlignment = Alignment.CenterHorizontally) {
            Text(note, color = Theme.colors.inkMuted, textAlign = TextAlign.Center, style = Theme.footnote)
            if (chat.writing == ChatWriting.OffMe) TextButton("Open Settings", doors.settings, color = Theme.colors.accent, style = Theme.footnote.copy(fontWeight = FontWeight.SemiBold), at = Alignment.Center)
        }
    }
}

/** Who it's with: their picture or the book the club reads, and the name. It leads to their page, or the club's. */
@Composable
private fun ChatTitle(chat: Conversation, doors: ChatDoors) = OnCard {
    val (club, friend) = chat.club to chat.friend
    val open = club?.let { { doors.club(it.id) } } ?: friend?.let { { doors.person(it.username) } }
    val now = LocalDensity.current
    val touches = remember { MutableInteractionSource() }
    // It stays over the page, so it grows only so far.
    CompositionLocalProvider(LocalDensity provides Density(now.density, now.fontScale.coerceAtMost(1.4f))) {
        Row(
            Modifier.then(if (open == null) Modifier else Modifier.clickable(touches, null, role = Role.Button, onClickLabel = if (club != null) "Open the club" else "Open their page", onClick = open)).heightIn(min = 48.dp).semantics(mergeDescendants = true) { heading() },
            horizontalArrangement = Arrangement.spacedBy(6.dp), verticalAlignment = Alignment.CenterVertically,
        ) {
            val book = club?.book
            if (now.fontScale < 1.5f) Box(Modifier.clearAndSetSemantics {}) {
                if (book != null) BookCover(book.title, book.authors.firstOrNull(), book.coverUrl, Modifier.width(28.dp), small = true) else Avatar(friend?.avatarUrl, chat.name, Modifier.size(40.dp))
            }
            Column(Modifier.weight(1f, fill = false).floating(CircleShape).clip(CircleShape).indication(touches, ripple()).heightIn(min = 40.dp).padding(horizontal = 16.dp, vertical = 3.dp), verticalArrangement = Arrangement.Center) {
                Text(chat.name, color = Theme.colors.ink, maxLines = 1, overflow = TextOverflow.Ellipsis, style = Theme.callout.copy(fontWeight = FontWeight.SemiBold, lineHeight = 18.sp))
                Subtitle(chat)
            }
        }
    }
}

/** Where the whole line doesn't fit, the book alone says more than half of both. */
@Composable
private fun Subtitle(chat: Conversation) {
    val whole = Chat.subtitle(chat, short = false) ?: return
    var cut by remember(whole) { mutableStateOf(false) }
    Text(
        if (cut) Chat.subtitle(chat, short = true) ?: whole else whole, color = Theme.colors.inkMuted, maxLines = 1, overflow = TextOverflow.Ellipsis, style = Theme.footnote.copy(fontSize = 12.sp, lineHeight = 15.sp),
        onTextLayout = { if (it.hasVisualOverflow || it.isLineEllipsized(0)) cut = true },
    )
}
