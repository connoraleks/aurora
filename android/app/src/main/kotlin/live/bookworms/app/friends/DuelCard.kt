package live.bookworms.app.friends

import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.FlowRow
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.clearAndSetSemantics
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.SpanStyle
import androidx.compose.ui.text.buildAnnotatedString
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.text.withStyle
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import java.time.Instant
import live.bookworms.app.data.DuelWith
import live.bookworms.app.design.Avatar
import live.bookworms.app.design.ProgressLine
import live.bookworms.app.design.SmallPill
import live.bookworms.app.design.Theme
import live.bookworms.rules.DuelMetric
import live.bookworms.rules.DuelSide
import live.bookworms.rules.DuelStatus
import live.bookworms.rules.Words

/** What can be done about a duel. */
internal class DuelMoves(val busy: Boolean, val answer: (id: String, accept: Boolean) -> Unit, val cancel: (id: String) -> Unit)

/** One duel from your side: with whom, what decides it, how it stands and what you can do. */
@Composable
internal fun DuelCard(all: DuelWith, me: String, now: Instant, doors: LeagueDoors, moves: DuelMoves) = Column(Modifier.fillMaxWidth().padding(vertical = 12.dp), verticalArrangement = Arrangement.spacedBy(12.dp)) {
    val (duel, other, book) = all
    val name = Words.firstName(other.displayName)
    val side = duel.side(me, name, now)
    Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
        Box(Modifier.size(48.dp).clip(CircleShape).clickable(role = Role.Button) { doors.person(other.username) }.semantics { contentDescription = other.displayName }, contentAlignment = Alignment.Center) {
            Avatar(other.avatarUrl, other.displayName, Modifier.size(38.dp))
        }
        Column(Modifier.weight(1f).align(Alignment.CenterVertically), verticalArrangement = Arrangement.spacedBy(2.dp)) {
            Text(
                buildAnnotatedString {
                    withStyle(SpanStyle(Theme.colors.ink, fontWeight = FontWeight.SemiBold)) { append(duel.title(book?.title)) }
                    append(" with $name")
                },
                color = Theme.colors.inkMuted, style = Theme.callout,
            )
            Text(side.line, color = if (side.ended == DuelSide.Ended.Won) Theme.colors.success else Theme.colors.inkMuted, style = Theme.callout)
        }
        if (side.ended == DuelSide.Ended.Won) Text("🏆", Modifier.clearAndSetSemantics {}, style = Theme.callout)
    }
    if (duel.status != DuelStatus.Pending) Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
        Score("You", side.mine, side, duel.metric, FontWeight.SemiBold)
        Score(name, side.theirs, side, duel.metric, FontWeight.Normal)
    }
    val race = duel.status == DuelStatus.Active && duel.metric == DuelMetric.Finish
    if (race || duel.status == DuelStatus.Pending) FlowRow(horizontalArrangement = Arrangement.spacedBy(8.dp), verticalArrangement = Arrangement.spacedBy(16.dp)) {
        when {
            race -> {
                if (book != null) SmallPill("Open the book", { doors.book(book.id) }, says = "Open ${book.title}")
                SmallPill("Call it off", { moves.cancel(duel.id) }, says = "Call off the race with $name", enabled = !moves.busy)
            }
            side.iChallenged -> SmallPill("Take it back", { moves.cancel(duel.id) }, says = "Take back your challenge to $name", enabled = !moves.busy)
            else -> {
                SmallPill("Accept", { moves.answer(duel.id, true) }, says = "Accept ${Words.possessive(name)} challenge", strong = true, enabled = !moves.busy)
                SmallPill("Not now", { moves.answer(duel.id, false) }, says = "Turn down ${Words.possessive(name)} challenge", enabled = !moves.busy)
            }
        }
    }
}

/** How far one of the two is. What somebody keeps to themselves has no bar. */
@Composable
private fun Score(who: String, score: Double?, side: DuelSide, metric: DuelMetric, weight: FontWeight) {
    val says = metric.says(score)
    val bar = @Composable { room: Modifier -> if (score != null) ProgressLine(metric.share(score, side) * 100.0, room, height = 6.dp) else Box(room) }
    val name = @Composable { room: Modifier -> Text(who, room, maxLines = if (Theme.largeText) 3 else 1, overflow = TextOverflow.Ellipsis, style = Theme.callout.copy(fontWeight = weight)) }
    val far = @Composable { room: Modifier -> Text(says, room, color = Theme.colors.inkMuted, textAlign = TextAlign.End, style = Theme.footnote.copy(fontFeatureSettings = "tnum")) }
    if (Theme.largeText) Column(Modifier.fillMaxWidth().clearAndSetSemantics { contentDescription = "$who: $says" }, verticalArrangement = Arrangement.spacedBy(4.dp)) {
        name(Modifier)
        bar(Modifier)
        far(Modifier)
    } else Row(Modifier.fillMaxWidth().clearAndSetSemantics { contentDescription = "$who: $says" }, horizontalArrangement = Arrangement.spacedBy(10.dp), verticalAlignment = Alignment.CenterVertically) {
        val room = with(LocalDensity.current) { 72.sp.toDp() to 64.sp.toDp() }
        name(Modifier.width(room.first))
        bar(Modifier.weight(1f))
        far(Modifier.widthIn(min = room.second))
    }
}
