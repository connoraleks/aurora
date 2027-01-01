package live.bookworms.app.clubs

import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.shape.RoundedCornerShape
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
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import androidx.lifecycle.Lifecycle
import androidx.lifecycle.compose.LocalLifecycleOwner
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import androidx.lifecycle.repeatOnLifecycle
import kotlinx.coroutines.launch
import live.bookworms.app.R
import live.bookworms.app.book.AuthorNames
import live.bookworms.app.book.FinishPlaces
import live.bookworms.app.book.ReportSheet
import live.bookworms.app.data.GlowBook
import live.bookworms.app.data.ShelfRow
import live.bookworms.app.data.Talk
import live.bookworms.app.design.Beside
import live.bookworms.app.design.CardAction
import live.bookworms.app.design.Chevron
import live.bookworms.app.design.EmptyNote
import live.bookworms.app.design.FieldButton
import live.bookworms.app.design.GlassPanel
import live.bookworms.app.design.Hint
import live.bookworms.app.design.Overline
import live.bookworms.app.design.Problem
import live.bookworms.app.design.ProgressLine
import live.bookworms.app.design.Question
import live.bookworms.app.design.SmallPill
import live.bookworms.app.design.TextButton
import live.bookworms.app.design.TextIcon
import live.bookworms.app.design.Theme
import live.bookworms.app.design.Waiting
import live.bookworms.app.design.copyWords
import live.bookworms.app.design.keptAsText
import live.bookworms.app.design.reaching
import live.bookworms.app.design.rememberGlow
import live.bookworms.app.design.rememberSaving
import live.bookworms.app.design.seen
import live.bookworms.app.library.LocalBookMenu
import live.bookworms.app.library.Old
import live.bookworms.app.library.OutOfDate
import live.bookworms.app.library.Outcome
import live.bookworms.app.library.ShelfModel
import live.bookworms.app.library.WhenSlow
import live.bookworms.app.share.PictureStudio
import live.bookworms.app.share.SharePictureSheet
import live.bookworms.app.shell.LongPage
import live.bookworms.rules.About
import live.bookworms.rules.Chapter
import live.bookworms.rules.Chapters
import live.bookworms.rules.Comment
import live.bookworms.rules.Discussion
import live.bookworms.rules.FinishTime
import live.bookworms.rules.FinishTimes
import live.bookworms.rules.Moment
import live.bookworms.rules.Passages
import live.bookworms.rules.Percent

/** What's open over the page, about the comment with that id. */
private enum class OnTalk { Delete, Report }

/**
 * What a club says about one of its books (DiscussionView on the iPhone), in the book's own order
 * and never further than you've read: how far that is and what it opens, a way to say something,
 * and then what was said. [shield] turns a copy's spoiler shield on or off.
 */
@Composable
fun DiscussionPage(
    model: DiscussionModel, club: ClubModel, shelf: ShelfModel, studio: PictureStudio, me: String, covers: Boolean, doors: ClubDoors, author: (name: String) -> Unit,
    shield: suspend (ShelfRow, on: Boolean) -> Outcome, back: () -> Unit,
) {
    val known by model.page.collectAsStateWithLifecycle()
    val about by club.page.collectAsStateWithLifecycle()
    val books by shelf.books.collectAsStateWithLifecycle()
    val life = LocalLifecycleOwner.current
    LaunchedEffect(model, club, shelf, life) {
        life.repeatOnLifecycle(Lifecycle.State.RESUMED) {
            launch { shelf.load() }
            launch { club.load() }
            model.load()
        }
    }
    val context = LocalContext.current
    val changing = rememberSaving("change the discussion")
    var picture by rememberSaveable(stateSaver = keptAsText<Moment?>()) { mutableStateOf(null) }
    var asking by rememberSaveable { mutableStateOf<Pair<OnTalk, String>?>(null) }
    var subject by rememberSaveable { mutableStateOf<String?>(null) }
    var covering by rememberSaveable { mutableStateOf(false) }
    val talk = known.talk
    val mine = remember(books, talk?.book?.id) { books?.find { it.bookId == talk?.book?.id } }
    val glow = talk?.book?.let { one -> one.coverUrl?.let { rememberGlow(remember(one) { listOf(GlowBook(one.id, one.title, it)) }) } }
    val reader = TalkReader(me, about.club?.role?.isAdmin == true, covers, known.news, mine?.totalPages ?: talk?.pages)
    var begun by rememberSaveable(stateSaver = keptAsText<Begun?>()) { mutableStateOf(null) }
    var editing by rememberSaveable(stateSaver = keptAsText<Comment?>()) { mutableStateOf(null) }
    val write = { new: Begun -> begun = new }
    val moves = TalkMoves(
        doors.person, write, edit = { editing = it }, delete = { asking = OnTalk.Delete to it.id }, hide = { comment, on -> changing.run { model.hide(comment.id, on) } }, report = { asking = OnTalk.Report to it.id }, copy = context::copyWords,
        react = model::react, reactTo = model::react, changing.busy,
    )
    val items = remember(talk) { talk?.let { Passages.arrange(Discussion.threads(it.comments), it.passages) }.orEmpty() }
    LongPage(back, "Discussion", width = 720.dp, gap = 16.dp, glow = glow, again = {
        shelf.load(force = true)
        club.load()
        model.load()
    }) {
        if (talk == null) {
            item("nothing") { if (about.gone) NoClub(about, club::again) else NoTalk(known, model::again) }
            return@LongPage
        }
        known.old?.let { item("old") { OutOfDate(it, what = "discussion", whose = "this") } }
        item("book") { TalkHeading(talk, about.club?.name, mine, doors, author, { covering = true }.takeIf { reader.runs }) { picture = it } }
        FinishTimes.fastest(known.times, me)?.let { item("times") { ClubTimes(it, known.times, me, doors.person) } }
        item("you") {
            WhereYouAre(talk, mine, books != null, known.chapters, Discussion.unlocked(talk.comments, known.news, me), { changing.run { doors.read(talk.book) } }, changing.busy) { row, on -> changing.run { shield(row, on) } }
        }
        item("write") { WriteCard(Passages.about(known.chapters, mine.percent(), reader.pages), subject, { subject = it.key }, write) }
        if (items.isEmpty()) item("empty") {
            if (talk.locked > 0) EmptyNote("Nothing you can see yet", "Comments further along unlock as you read.")
            else EmptyNote("No comments yet", "Start the conversation. Your comment is tagged with where you are, so nobody behind you sees spoilers.")
        }
        items(items, { it.passage?.id ?: it.threads.first().comment.id }) { TalkCard(it, reader, moves) }
    }
    if (covering && talk != null) ClubCoverSheet(talk, about.club?.name ?: "your club", model, { url -> changing.run { model.setCover(url) } }) { covering = false }
    asking?.let { (what, id) ->
        val close = { asking = null }
        when (what) {
            OnTalk.Delete -> Question("Delete your comment?", "Delete", { changing.run { model.delete(id) } }, "Replies to it stay.", close = close)
            OnTalk.Report -> ReportSheet("Report comment", { reason, details -> model.report(id, reason, details) }, close)
        }
    }
    begun?.let { one ->
        var refused by remember { mutableStateOf(false) }
        WriteCommentSheet(one, Whereabouts(mine.percent(), reader.pages, known.chapters), reader, { to, words -> model.post(to, words).also { refused = it is Outcome.Failed } }, model.notes::show) {
            begun = null
            // It can mean that you aren't in the club anymore.
            if (refused) model.again()
        }
    }
    editing?.let { one -> EditCommentSheet(one, { model.edit(one.id, it) }, model.notes::show) { editing = null } }
    picture?.let { SharePictureSheet(it, studio) { picture = null } }
    (changing.answer as? Outcome.Failed)?.let { Problem(it.words) { changing.told() } }
}

/** How far you are in your copy. All of it once you finished. */
private fun ShelfRow?.percent() = if (this == null) 0.0 else if (status == "finished") 100.0 else percent

/** Why there's no discussion on the page. */
@Composable
private fun NoTalk(known: KnownTalk, again: () -> Unit) = when {
    known.gone -> EmptyNote("Discussion not found", "The book may have been removed from the club.")
    known.old != null -> EmptyNote(if (known.old == Old.Offline) "You're not connected. Connect to see this discussion." else "Couldn't load this discussion.") { SmallPill("Try again", again) }
    else -> WhenSlow { Waiting("Loading the discussion") }
}

/** Whose it is, and about which book, whose [art] who runs the club can choose. Once the club is through with that, what they rated it can be [share]d. */
@Composable
private fun TalkHeading(talk: Talk, club: String?, mine: ShelfRow?, doors: ClubDoors, author: (String) -> Unit, art: (() -> Unit)?, share: (Moment) -> Unit) = Column(verticalArrangement = Arrangement.spacedBy(12.dp)) {
    if (club != null) Box(Modifier.reaching().clickable(onClickLabel = "Open club", role = Role.Button) { doors.club(talk.clubId) }.heightIn(min = 48.dp), contentAlignment = Alignment.CenterStart) {
        Row(Modifier.seen(), horizontalArrangement = Arrangement.spacedBy(4.dp), verticalAlignment = Alignment.CenterVertically) {
            Box(Modifier.weight(1f, fill = false)) { Overline(club) }
            Chevron()
        }
    }
    val cover = @Composable { Column(verticalArrangement = Arrangement.spacedBy(6.dp)) {
        ClubCover(talk.book, mine, 72.dp, doors.book)
        if (art != null) TextButton("Club cover art", art, Modifier.reaching(), style = Theme.footnote.copy(fontWeight = FontWeight.Medium))
    } }
    val title = @Composable { room: Modifier -> ClubTitle(talk.book, doors.book, room, size = 26, authors = { if (talk.book.authors.isNotEmpty()) AuthorNames(talk.book.authors, author) }) }
    if (Theme.largeText) {
        cover()
        title(Modifier)
    } else Row(horizontalArrangement = Arrangement.spacedBy(16.dp)) {
        cover()
        title(Modifier.weight(1f))
    }
    if (talk.finished && club != null) Moment.ClubFinish(talk.clubBookId, talk.book.id, club).let { SmallPill(it.label, { share(it) }, icon = R.drawable.share) }
}

/** Who got through it in how many days, once the club has met about it. */
@Composable
private fun ClubTimes(fastest: FinishTimes.Fastest, times: List<FinishTime>, me: String, person: (String) -> Unit) = GlassPanel(Modifier.fillMaxWidth()) {
    Column(verticalArrangement = Arrangement.spacedBy(10.dp)) {
        Row(Modifier.semantics(mergeDescendants = true) {}, horizontalArrangement = Arrangement.spacedBy(10.dp)) {
            TextIcon(R.drawable.flag, 20.dp, Theme.colors.accent, Modifier.padding(top = 2.dp))
            Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(2.dp)) {
                Text(fastest.title, style = Theme.display(20))
                Hint(fastest.detail)
            }
        }
        FinishPlaces(times, me, person)
        Text(FinishTimes.CLUB_NOTE, color = Theme.colors.inkMuted, style = Theme.footnote)
    }
}

/** How far you are, and what that [unlocked]. What's further on can be asked for, and hidden again. Nothing is said about your copy while your library isn't [in][known]. */
@Composable
private fun WhereYouAre(talk: Talk, mine: ShelfRow?, known: Boolean, chapters: List<Chapter>, unlocked: String?, start: () -> Unit, busy: Boolean, shield: (ShelfRow, on: Boolean) -> Unit) {
    val locked = Discussion.locked(talk.locked, talk.nextLocked)
    if (!known && unlocked == null && locked == null) return
    val menu = LocalBookMenu.current
    val told = @Composable { words: String, color: androidx.compose.ui.graphics.Color -> Text(words, color = color, style = Theme.footnote.copy(fontWeight = FontWeight.SemiBold)) }
    GlassPanel(Modifier.fillMaxWidth()) {
        Column(verticalArrangement = Arrangement.spacedBy(12.dp)) {
            if (mine != null) {
                Text(standing(mine, chapters), style = Theme.callout)
                ProgressLine(mine.percent(), height = 6.dp)
            } else if (known) Hint("Log where you are to see discussion up to that point. Until then you only see comments about the start.")
            if (unlocked != null) told(unlocked, Theme.colors.accent)
            if (mine != null) menu?.let { SmallPill("Log progress", { it.logging(mine).pick() }) }
            else if (known) SmallPill("Start reading", start, enabled = !busy, strong = true)
            if (locked != null) ShieldBox(locked, R.drawable.lock, "Show everything".takeIf { mine?.spoilerShield == true }, busy) { shield(mine!!, false) }
            else if (mine != null && !mine.spoilerShield && mine.status != "finished") ShieldBox("Comments past your place are showing.", null, "Hide spoilers again", busy) { shield(mine, true) }
        }
    }
}

private fun standing(mine: ShelfRow, chapters: List<Chapter>): String {
    if (mine.status == "finished") return "You've finished, so everything is visible."
    if (!mine.spoilerShield) return "Spoiler shield is off: you see everything."
    val chapter = chapters.filter { it.startPercent <= mine.percent }.let { Chapters.at(it, mine.percent) } ?: return "Showing discussion up to ${Percent.text(mine.percent)}, where you are."
    return "You're in ${chapter.title}. Showing discussion up to where you are."
}

/** What the spoiler shield holds back or lets through, with the way to [change] that. */
@Composable
private fun ShieldBox(words: String, icon: Int?, change: String?, busy: Boolean, turn: () -> Unit) = Column(Modifier.fillMaxWidth().background(Theme.colors.surfaceSunken, RoundedCornerShape(12.dp)).padding(horizontal = 14.dp, vertical = 12.dp), verticalArrangement = Arrangement.spacedBy(12.dp)) {
    Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
        if (icon != null) TextIcon(icon, 18.dp, Theme.colors.inkMuted)
        Text(words, Modifier.weight(1f), color = Theme.colors.inkMuted, style = Theme.footnote)
    }
    if (change != null) CardAction(change, Modifier.reaching()) { if (!busy) turn() }
}

/** The way to say something, first on the page. What it's about can be picked before. Pages and places are named where it's written. */
@Composable
private fun WriteCard(choices: List<About>, subject: String?, pick: (About) -> Unit, write: (Begun) -> Unit) = GlassPanel(Modifier.fillMaxWidth()) {
    val picked = choices.find { it.key == subject } ?: choices.first()
    Column(verticalArrangement = Arrangement.spacedBy(12.dp)) {
        FieldButton("What did you think?", "Write a comment for the club") { write(Begun(about = picked.key)) }
        Beside(Modifier.fillMaxWidth()) {
            Text("About", color = Theme.colors.inkMuted, style = Theme.callout)
            AboutPicker(choices, picked) {
                pick(it)
                if (it.spot == null) write(Begun(about = it.key))
            }
        }
    }
}
