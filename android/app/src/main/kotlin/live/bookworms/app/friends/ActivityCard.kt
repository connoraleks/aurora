package live.bookworms.app.friends

import androidx.compose.animation.animateColorAsState
import androidx.compose.animation.core.tween
import androidx.compose.foundation.clickable
import androidx.compose.foundation.combinedClickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.relocation.BringIntoViewRequester
import androidx.compose.foundation.relocation.bringIntoViewRequester
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.key
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.draw.drawBehind
import androidx.compose.ui.geometry.CornerRadius
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.semantics.LiveRegionMode
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.clearAndSetSemantics
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.liveRegion
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.AnnotatedString
import androidx.compose.ui.text.SpanStyle
import androidx.compose.ui.text.buildAnnotatedString
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.withStyle
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import java.time.ZoneId
import live.bookworms.app.data.Cheered
import live.bookworms.app.data.EarnedTrophy
import live.bookworms.app.data.ReviewCard
import live.bookworms.app.design.BookCover
import live.bookworms.app.design.Hint
import live.bookworms.app.design.Lines
import live.bookworms.app.design.ProgressLine
import live.bookworms.app.design.RowDivider
import live.bookworms.app.design.StampFace
import live.bookworms.app.design.Stars
import live.bookworms.app.design.TextButton
import live.bookworms.app.design.Theme
import live.bookworms.app.design.TitledCard
import live.bookworms.app.design.Waiting
import live.bookworms.app.design.reaching
import live.bookworms.app.design.seen
import live.bookworms.app.design.tone
import live.bookworms.app.library.Held
import live.bookworms.app.library.Old
import live.bookworms.app.library.WhenSlow
import live.bookworms.app.shelves.SharedShelfRow
import live.bookworms.rules.Activity
import live.bookworms.rules.Cheers
import live.bookworms.rules.Days
import live.bookworms.rules.FriendBook
import live.bookworms.rules.Percent
import live.bookworms.rules.Person
import live.bookworms.rules.StampTone
import live.bookworms.rules.Words

/** Lines that show before you ask for the others. */
internal const val FEED_SHOWN = 8

/** What friends read, finished, thought, saved and earned, and who cheered you on, the newest first (Activity on the iPhone's Friends page). [says]: the page doesn't say yet that it couldn't be asked. [lit]: the line you came for, which comes into view and stands out while it's set. */
@Composable
internal fun ActivityCard(feed: Feed?, says: Boolean, moves: ReviewMoves, again: suspend () -> Unit, modifier: Modifier = Modifier, lit: String? = null) = TitledCard("Activity", modifier) {
    val entries = feed?.entries.orEmpty()
    when {
        feed == null -> WhenSlow { Waiting("Loading what your friends are up to") }
        entries.isEmpty() && !feed.whole -> NotLoaded(feed.trouble, "what your friends are up to", again)
        else -> {
            if (says && feed.trouble != null) Hint(
                "Some of this may be missing or out of date. ${if (feed.trouble == Old.Offline) "You're not connected." else "Couldn't load all of it."}",
                Modifier.semantics { liveRegion = LiveRegionMode.Polite },
            )
            if (entries.isEmpty()) Quiet() else Rows(entries, moves, lit)
        }
    }
}

@Composable
private fun Quiet() = Column(Modifier.semantics(mergeDescendants = true) {}, verticalArrangement = Arrangement.spacedBy(6.dp)) {
    Text("Quiet for now", color = Theme.colors.ink, style = Theme.body.copy(fontWeight = FontWeight.SemiBold))
    Hint("When friends log progress, finish or review a book, save a quote or cheer you on, it shows up here.")
}

@Composable
private fun Rows(entries: List<FeedEntry>, moves: ReviewMoves, lit: String?) = Column {
    var all by rememberSaveable { mutableStateOf(false) }
    val below = entries.indexOfFirst { it.id == lit } >= FEED_SHOWN
    LaunchedEffect(below) { if (below) all = true }
    Lines(if (all) entries else entries.take(FEED_SHOWN), { it.id }) { entry -> CameFor(entry.id == lit) {
        when (entry) {
            is FeedEntry.Progress -> Progress(entry, moves)
            is FeedEntry.Review -> Review(entry.card, moves)
            is FeedEntry.Trophy -> Earned(entry.earned, moves)
            is FeedEntry.Quotes -> Entry({ SmallCover(entry.book, 36.dp, moves.doors.book) }, entry.at) { Headline(entry.person.displayName, entry.person, entry.book, sentence("${Activity.quoteVerb(entry.count)} ", entry.book.title), moves.doors) }
            is FeedEntry.Cheered -> CheeredYou(entry.group, moves)
            is FeedEntry.Shelf -> SharedShelfRow(entry.shelf, moves)
        }
    } }
    if (entries.size > FEED_SHOWN) {
        RowDivider()
        TextButton(if (all) "Show less" else "Show ${Words.formatCount(entries.size - FEED_SHOWN)} more", { all = !all }, Modifier.fillMaxWidth(), style = Theme.callout.copy(fontWeight = FontWeight.Medium))
    }
}

/** A line that may be the one you came for. */
@Composable
private fun CameFor(lit: Boolean, line: @Composable () -> Unit) {
    val view = remember { BringIntoViewRequester() }
    LaunchedEffect(lit) { if (lit) view.bringIntoView() }
    val light by animateColorAsState(if (lit) Theme.colors.accentSoft else Theme.colors.accentSoft.copy(alpha = 0f), tween(400))
    Box(Modifier.bringIntoViewRequester(view).drawBehind {
        val over = 10.dp.toPx()
        if (light.alpha > 0f) drawRoundRect(light, Offset(-over, 0f), Size(size.width + 2 * over, size.height), CornerRadius(12.dp.toPx()))
    }) { line() }
}

// The words beside a cover or a stamp lead there too, so TalkBack needn't hear it twice.
@Composable
internal fun SmallCover(book: FriendBook, width: Dp, open: (bookId: String) -> Unit) = Held(book.asSpaceBook(), Modifier.clearAndSetSemantics {}) { hold ->
    BookCover(book.title, book.author, book.coverUrl, Modifier.width(width).clip(RoundedCornerShape(4.dp)).combinedClickable(onLongClick = hold?.act) { open(book.id) }, small = true)
}

@Composable
private fun Stamp(key: String, tone: StampTone, open: () -> Unit) = Box(Modifier.clearAndSetSemantics {}) { StampFace(key, tone, 36.dp, Modifier.clip(CircleShape).clickable(onClick = open)) }

/** A line of the feed: a [picture] of what it's about, what happened, and when. [under] has the rest of the width. */
@Composable
internal fun Entry(picture: (@Composable () -> Unit)?, at: String, under: (@Composable () -> Unit)? = null, headline: @Composable () -> Unit) = Row(Modifier.fillMaxWidth().padding(vertical = 14.dp), horizontalArrangement = Arrangement.spacedBy(12.dp)) {
    picture?.invoke()
    val time = @Composable { Text(Days.shortDay(Days.dayKey(at, ZoneId.systemDefault().id)), color = Theme.colors.inkMuted, style = Theme.footnote) }
    Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(10.dp)) {
        // Large words need the whole line.
        if (Theme.largeText) {
            headline()
            time()
        } else {
            Row(horizontalArrangement = Arrangement.spacedBy(10.dp)) {
                Box(Modifier.weight(1f)) { headline() }
                time()
            }
        }
        under?.invoke()
    }
}

/** Who, which opens their page, and what they did, which opens the book. */
@Composable
internal fun Headline(name: String, person: Person, book: FriendBook, words: AnnotatedString, doors: PeopleDoors) = Headline(name, person, words, doors, "Open the book") { doors.book(book.id) }

/** The same about anything else, which [open] leads to. Without it what's under the line does. */
@Composable
internal fun Headline(name: String, person: Person, words: AnnotatedString, doors: PeopleDoors, label: String = "", open: (() -> Unit)? = null) = Column(Modifier.fillMaxWidth(), verticalArrangement = Arrangement.spacedBy(2.dp)) {
    Box(Modifier.reaching().clip(Soft).clickable(onClickLabel = "Open their page", role = Role.Button) { doors.person(person.username) }.widthIn(min = 48.dp).heightIn(min = 48.dp), contentAlignment = Alignment.BottomStart) {
        Text(name, Modifier.seen(), color = Theme.colors.ink, style = Theme.callout.copy(fontWeight = FontWeight.SemiBold))
    }
    if (open == null) Text(words, color = Theme.colors.inkMuted, style = Theme.callout) else Told(words, label, open)
}

private val Soft = RoundedCornerShape(8.dp)

@Composable
private fun Told(words: AnnotatedString, label: String, open: () -> Unit) = Box(Modifier.reaching().clip(Soft).clickable(onClickLabel = label, role = Role.Button, onClick = open).fillMaxWidth().heightIn(min = 48.dp)) {
    Text(words, Modifier.seen(), color = Theme.colors.inkMuted, style = Theme.callout)
}

@Composable
internal fun sentence(verb: String, title: String, end: String = "", gain: String? = null): AnnotatedString = buildAnnotatedString {
    append(verb)
    withStyle(SpanStyle(color = Theme.colors.ink, fontWeight = FontWeight.SemiBold)) { append(title) }
    append(end)
    if (gain != null) withStyle(Theme.footnote.toSpanStyle().copy(fontWeight = FontWeight.Medium)) { append("  $gain") }
}

@Composable
private fun Progress(entry: FeedEntry.Progress, moves: ReviewMoves) {
    val log = entry.log
    val done = log.percent >= 100
    Entry({ SmallCover(log.book, 36.dp, moves.doors.book) }, log.at, {
        if (!done) ProgressLine(log.percent, Modifier.widthIn(max = 220.dp), height = 3.dp)
        CheerBar(Cheers.tally(log.cheers, moves.me), { cheer, give -> moves.cheer(Cheered.Log(log.id), cheer, give) })
    }) {
        Headline(
            entry.person.displayName, entry.person, log.book,
            if (done) sentence("finished ", log.book.title, " 🎉") else sentence("is ${Percent.text(log.percent)} through ", log.book.title, gain = Activity.gain(entry.gain, log.percent)), moves.doors,
        )
    }
}

/** "**Ana Reyes** earned **Bookworm, Level 3**", with its stamp. */
@Composable
private fun Earned(earned: EarnedTrophy, moves: ReviewMoves) {
    val open = { moves.doors.trophy(earned.user, earned.key) }
    Entry({ Stamp(earned.key, earned.tone, open) }, earned.at, {
        CheerBar(Cheers.tally(earned.cheers, moves.me), { cheer, give -> moves.cheer(Cheered.Trophy(earned.id), cheer, give) })
    }) { Headline(earned.user.displayName, earned.user, sentence("earned ", earned.title), moves.doors, "Open the trophy", open) }
}

@Composable
private fun Review(card: ReviewCard, moves: ReviewMoves) {
    var shown by rememberSaveable { mutableStateOf(false) }
    Entry({ SmallCover(card.book, 36.dp, moves.doors.book) }, card.at, { ReviewWords(card, moves, shown, { shown = true }, lines = 6) }) { ReviewHeadline(card, moves) }
}

/** "**Ana Reyes** finished **Emma** 🎉", with the stars under it. Your own says "You". */
@Composable
internal fun ReviewHeadline(card: ReviewCard, moves: ReviewMoves) = Column(verticalArrangement = Arrangement.spacedBy(6.dp)) {
    Headline(if (card.user.id == moves.me) "You" else card.user.displayName, card.user, card.book, sentence("${card.verb} ", card.book.title, if (card.verb == "finished") " 🎉" else ""), moves.doors)
    card.rating?.let { Stars(it, Modifier.semantics { contentDescription = Words.formatStars(it) }, size = 14.dp) }
}

/** "**Ana and Leo** cheered your progress in Emma", with which cheers, and where you were. */
@Composable
private fun CheeredYou(group: Cheers.Group, moves: ReviewMoves) = Entry(
    group.latest.trophy?.let { { Stamp(it.key, StampTone.Gold) { moves.doors.trophy(null, it.key) } } } ?: group.latest.book?.let { { SmallCover(it, 36.dp, moves.doors.book) } }, group.latest.at,
) {
    Column(verticalArrangement = Arrangement.spacedBy(6.dp)) {
        val words = buildAnnotatedString {
            withStyle(SpanStyle(color = Theme.colors.ink, fontWeight = FontWeight.SemiBold)) { append(group.names) }
            append(" cheered ${group.latest.subject}")
        }
        val (copy, book) = group.latest.copy to group.latest.book
        val trophy = group.latest.trophy
        val shelf = group.latest.shelf
        when {
            trophy != null -> Told(words, "Open your trophy") { moves.doors.trophy(null, trophy.key) }
            shelf != null -> Told(words, "Open your shelf") { moves.doors.shelf(shelf.id, false) }
            copy != null && book != null -> Told(words, "Open your review") { moves.doors.review(copy.id, false) }
            book != null -> Told(words, "Open the book") { moves.doors.book(book.id) }
            group.people.size == 1 -> Told(words, "Open their page") { moves.doors.person(group.people.single().username) }
            else -> Text(words, color = Theme.colors.inkMuted, style = Theme.callout)
        }
        Text(
            listOfNotNull(group.cheers.joinToString(" ") { it.emoji }, group.place).joinToString(" · "),
            Modifier.semantics { contentDescription = listOfNotNull(group.cheers.joinToString { it.label }, group.place).joinToString() }, color = Theme.colors.inkMuted, style = Theme.footnote,
        )
    }
}
