package live.bookworms.app.friends

import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.text.SpanStyle
import androidx.compose.ui.text.buildAnnotatedString
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.text.withStyle
import androidx.compose.ui.unit.dp
import live.bookworms.app.R
import live.bookworms.app.data.Cheered
import live.bookworms.app.data.LastReply
import live.bookworms.app.data.ReviewCard
import live.bookworms.app.design.SmallPill
import live.bookworms.app.design.TextButton
import live.bookworms.app.design.Theme
import live.bookworms.app.design.reaching
import live.bookworms.app.design.seen
import live.bookworms.rules.Cheer
import live.bookworms.rules.Cheers
import live.bookworms.rules.Percent
import live.bookworms.rules.Reviews
import live.bookworms.rules.WordFilter
import live.bookworms.rules.Words

/** Where somebody's words show: who looks, whether swear words are [covers]ed, and what a tap does. */
internal class ReviewMoves(val me: String, val covers: Boolean, val doors: PeopleDoors, val cheer: (on: Cheered, cheer: Cheer, give: Boolean) -> Unit)

/** Their words and replies wait: you're partway through the same book and haven't asked to see them. */
internal fun ReviewCard.isCovered(me: String, shown: Boolean): Boolean = user.id != me && myPercent != null && !shown

/**
 * What's under a review's first line, wherever it shows (ReviewBody on the iPhone): what they
 * thought, the cheers, and the way to the replies. With [lines] a long one is cut short; it's whole
 * on its own page, which has the replies under it ([page]). [shown]: you asked to see it past your
 * spoiler shield. Without its [words] where they're on the page already: your own, at the book.
 */
@Composable
internal fun ReviewWords(card: ReviewCard, moves: ReviewMoves, shown: Boolean, show: () -> Unit, lines: Int? = null, page: Boolean = false, words: Boolean = true) = Column(verticalArrangement = Arrangement.spacedBy(10.dp)) {
    val colors = Theme.colors
    val first = Words.firstName(card.user.displayName)
    val covered = card.isCovered(moves.me, shown)
    if (card.waits) {
        Text(Reviews.waits(first), color = colors.inkMuted, style = Theme.footnote)
        return@Column Given(card, moves)
    }
    if (words) Reviews.tags(card.moods, card.pace)?.let { Text(it, color = colors.inkMuted, style = Theme.footnote) }
    val said = card.words.takeIf { words }
    // Past the warning they set themselves.
    var revealed by rememberSaveable { mutableStateOf(false) }
    when {
        covered -> Column(
            Modifier.fillMaxWidth().background(colors.surfaceSunken, Rounded).border(1.dp, colors.line, Rounded).padding(12.dp),
            verticalArrangement = Arrangement.spacedBy(10.dp),
        ) {
            Text(Reviews.shield(Percent.text(card.myPercent ?: 0.0), first, said != null), color = colors.inkMuted, style = Theme.footnote)
            SmallPill("Show anyway", show)
        }
        said == null -> {}
        card.spoilers && !revealed -> TextButton("Contains spoilers. Show review", { revealed = true }, style = Theme.footnote.copy(fontWeight = FontWeight.SemiBold))
        else -> Text(WordFilter.shown(said, moves.covers), color = colors.inkMuted, maxLines = lines ?: Int.MAX_VALUE, overflow = TextOverflow.Ellipsis, style = if (page) Theme.callout else Theme.footnote)
    }
    if (covered || page) return@Column Given(card, moves)
    val open = { moves.doors.review(card.id, shown) }
    Given(card, moves) { SmallPill(Reviews.replyLabel(card.replies), open, icon = R.drawable.comment) }
    card.last?.takeIf { card.replies > 0 }?.let { NewestReply(it, moves, open) }
}

private val Rounded = RoundedCornerShape(14.dp)

/** Yours are only counted: you don't cheer yourself. */
@Composable
private fun Given(card: ReviewCard, moves: ReviewMoves, more: @Composable () -> Unit = {}) {
    val counts = Cheers.tally(card.cheers, moves.me)
    if (card.user.id != moves.me) return CheerBar(counts, { cheer, give -> moves.cheer(Cheered.Review(card.id), cheer, give) }, more)
    CheerCounts(counts)
    more()
}

/** "**Leo** The other one first." on one line, which opens them all. */
@Composable
private fun NewestReply(last: LastReply, moves: ReviewMoves, open: () -> Unit) = Box(
    Modifier.reaching().clip(RoundedCornerShape(8.dp)).clickable(onClickLabel = "Show the replies", role = Role.Button, onClick = open).fillMaxWidth().heightIn(min = 48.dp),
    contentAlignment = Alignment.CenterStart,
) {
    Text(buildAnnotatedString {
        withStyle(SpanStyle(color = Theme.colors.ink, fontWeight = FontWeight.SemiBold)) { append(Words.firstName(last.authorName)) }
        append("  ${WordFilter.shown(last.body, moves.covers).replace('\n', ' ')}")
    }, Modifier.seen(), color = Theme.colors.inkMuted, maxLines = 1, overflow = TextOverflow.Ellipsis, style = Theme.footnote)
}
