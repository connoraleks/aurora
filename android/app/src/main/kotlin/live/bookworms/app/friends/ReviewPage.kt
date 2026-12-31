package live.bookworms.app.friends

import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.semantics.clearAndSetSemantics
import androidx.compose.ui.unit.dp
import androidx.lifecycle.Lifecycle
import androidx.lifecycle.compose.LocalLifecycleOwner
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import androidx.lifecycle.repeatOnLifecycle
import java.time.Instant
import java.time.ZoneId
import live.bookworms.app.data.Cheered
import live.bookworms.app.data.GlowBook
import live.bookworms.app.data.ReviewCard
import live.bookworms.app.design.BookCover
import live.bookworms.app.design.EmptyNote
import live.bookworms.app.design.GlassPanel
import live.bookworms.app.design.SmallPill
import live.bookworms.app.design.Theme
import live.bookworms.app.design.TitledCard
import live.bookworms.app.design.Waiting
import live.bookworms.app.design.rememberGlow
import live.bookworms.app.library.Old
import live.bookworms.app.library.OutOfDate
import live.bookworms.app.library.WhenSlow
import live.bookworms.app.shell.SubPage
import live.bookworms.rules.Days

/**
 * A review with what others said to it, and the box to say something yourself (ReviewView on the
 * iPhone). Whoever can see the review may answer. [asked]: you had asked to see it past your
 * spoiler shield where you came from.
 */
@Composable
internal fun ReviewPage(model: ReviewModel, activity: ActivityStore, asked: Boolean, covers: Boolean, doors: PeopleDoors, now: () -> Instant = Instant::now, back: () -> Unit) {
    val page by model.page.collectAsStateWithLifecycle()
    val cheering by activity.cheering.collectAsStateWithLifecycle()
    val me = activity.userId
    var shown by rememberSaveable { mutableStateOf(asked) }
    val draft = rememberDraft()
    val life = LocalLifecycleOwner.current
    LaunchedEffect(model, life) { life.repeatOnLifecycle(Lifecycle.State.RESUMED) { model.load() } }
    val thread = page.thread
    // One that isn't there takes no reply, so there's nothing to keep.
    val leave = leaving(draft, back).let { asks -> if (thread == null) back else asks }
    val light = thread?.card?.book?.let { book -> book.coverUrl?.let { rememberGlow(remember(book) { listOf(GlowBook(book.id, book.title, it)) }) } }
    val at = moment(now)
    SubPage(leave, width = 720.dp, again = model::load, glow = light) {
        when {
            thread != null -> {
                page.old?.let { OutOfDate(it, what = "review", whose = "this") }
                val card = thread.card.let { it.copy(cheers = cheering.over(Cheered.Review(it.id), it.cheers, thread.at)) }
                Said(card, ReviewMoves(me, covers, doors, activity::cheer), shown, at) { shown = true }
                if (!card.waits && !card.isCovered(me, shown)) TitledCard("Replies") {
                    Replies(thread.replies, card.user, "Reviewer", me, covers, at, draft, ReplyMoves(model::answer, model::remove, model::report, doors.person))
                }
            }
            page.gone -> EmptyNote("That review isn't there anymore", "It was taken down, or its book was made private.")
            page.old != null -> EmptyNote(if (page.old == Old.Offline) "You're not connected. Connect to see this review." else "Couldn't load this review.") { SmallPill("Try again", model::again) }
            else -> WhenSlow { Waiting("Loading the review") }
        }
    }
}

/** What they said themselves. */
@Composable
private fun Said(card: ReviewCard, moves: ReviewMoves, shown: Boolean, now: Instant, show: () -> Unit) = GlassPanel(Modifier.fillMaxWidth()) {
    Column(verticalArrangement = Arrangement.spacedBy(12.dp)) {
        Row(horizontalArrangement = Arrangement.spacedBy(12.dp)) {
            // The words beside it lead there too, so TalkBack needn't hear it twice.
            Box(Modifier.clearAndSetSemantics {}) { BookCover(card.book.title, card.book.author, card.book.coverUrl, Modifier.width(44.dp).clip(RoundedCornerShape(4.dp)).clickable { moves.doors.book(card.book.id) }, small = true) }
            Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(6.dp)) {
                ReviewHeadline(card, moves)
                Text(Days.noteTime(Days.instant(card.at), now, ZoneId.systemDefault()), color = Theme.colors.inkMuted, style = Theme.footnote)
            }
        }
        ReviewWords(card, moves, shown, show, page = true)
    }
}
