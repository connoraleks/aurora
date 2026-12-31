package live.bookworms.app.friends

import androidx.compose.foundation.border
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.DisposableEffect
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.key
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.SolidColor
import androidx.compose.ui.semantics.LiveRegionMode
import androidx.compose.ui.semantics.clearAndSetSemantics
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.semantics.liveRegion
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import java.time.ZoneId
import live.bookworms.app.design.AppSheet
import live.bookworms.app.design.Beside
import live.bookworms.app.design.PillButton
import live.bookworms.app.design.PillKind
import live.bookworms.app.design.ProgressLine
import live.bookworms.app.design.Saving
import live.bookworms.app.design.SmallPill
import live.bookworms.app.design.StampFace
import live.bookworms.app.design.Theme
import live.bookworms.app.design.rememberSaving
import live.bookworms.app.design.tone
import live.bookworms.app.library.KeepsakeStanding
import live.bookworms.app.library.Outcome
import live.bookworms.app.library.ShelfLooks
import live.bookworms.app.library.label
import live.bookworms.rules.Days
import live.bookworms.rules.Keepsake
import live.bookworms.rules.Trophy
import live.bookworms.rules.Words


/** What you can do with your own: stand it in front, and set its keepsake out. [say] tells what failed once you've left. */
class TrophyMoves(val trophies: Trophies, val looks: ShelfLooks, val say: (String) -> Unit)

/** One up close, over [all] it stands with. [mine] is there on your own page. */
@Composable
internal fun TrophySheet(one: Trophy, all: List<Trophy>, mine: TrophyMoves?, close: () -> Unit) {
    var done by remember { mutableStateOf(false) }
    AppSheet(one.name, close, done = done, way = "Close") { TrophyDetails(one, all, mine, pinned = { done = true }) }
}

/**
 * One achievement set big (AchievementDetails on the iPhone): what it took and when, what the next level
 * takes, and of your own its pin and its keepsake. [named]: nothing over it says its name. [pinned] comes after it was put in front or taken from there.
 */
@Composable
internal fun TrophyDetails(one: Trophy, all: List<Trophy>, mine: TrophyMoves?, size: Dp = 120.dp, named: Boolean = false, pinned: () -> Unit = {}) = Column(Modifier.fillMaxWidth(), Arrangement.spacedBy(14.dp), Alignment.CenterHorizontally) {
    val saving = rememberSaving("trophy ${one.key}")
    if (mine != null) DisposableEffect(saving) { onDispose { saving.left(mine.say) } }
    StampFace(one.key, one.tone, size)
    if (named) Text(one.name, Modifier.semantics { heading() }, textAlign = TextAlign.Center, style = Theme.display(26))
    Column(Modifier.semantics(mergeDescendants = true) {}, Arrangement.spacedBy(6.dp), Alignment.CenterHorizontally) {
        one.earnedText?.let { Text(it, textAlign = TextAlign.Center, style = Theme.callout) }
        one.earnedAt?.takeIf { one.earned }?.let { Small("Earned ${Days.text(Days.dayKey(it, ZoneId.systemDefault().id), "MMMM d, y")}") }
    }
    one.next?.let { next ->
        Column(Modifier.widthIn(max = 420.dp).padding(horizontal = 12.dp).semantics(mergeDescendants = true) {}, Arrangement.spacedBy(6.dp), Alignment.CenterHorizontally) {
            Text((if (one.earned) "Next: " else "") + next.goal, color = Theme.colors.inkMuted, textAlign = TextAlign.Center, style = Theme.callout)
            ProgressLine(next.fraction * 100, fill = SolidColor(Theme.colors.accent))
            Small("${Words.formatCount(next.value.toInt())} of ${Words.formatCount(next.target)}")
        }
    }
    Keepsake.entries.find { it.stamp == one.key }?.let { ItsKeepsake(it, one.earned, mine, saving) }
    (saving.answer as? Outcome.Failed)?.let { Text(it.words, Modifier.semantics { liveRegion = LiveRegionMode.Polite }, color = Theme.colors.danger, textAlign = TextAlign.Center, style = Theme.footnote) }
    if (mine != null && one.earned) PillButton(if (one.pinned) "Unpin" else "Pin to front", {
        saving.run { mine.trophies.pin(one.key, !one.pinned, all.filter { it.pinned }.map { it.key }).also { if (it == Outcome.Saved) pinned() } }
    }, kind = PillKind.Secondary, enabled = !saving.busy)
}

@Composable
private fun Small(words: String) = Text(words, color = Theme.colors.inkMuted, textAlign = TextAlign.Center, style = Theme.footnote)

/** What it comes with, and on your own page the way onto your shelf and off it. Until your shelf is known there's none. */
@Composable
private fun ItsKeepsake(keepsake: Keepsake, earned: Boolean, mine: TrophyMoves?, saving: Saving) {
    val changes = mine?.looks?.takeIf { earned }
    val out = changes?.look?.collectAsStateWithLifecycle()?.value?.keepsakes?.contains(keepsake) == true
    val known = changes?.earned?.collectAsStateWithLifecycle()?.value != null
    if (changes != null) LaunchedEffect(changes) { changes.load() }
    Row(Modifier.widthIn(max = 480.dp).fillMaxWidth().border(1.dp, Theme.colors.line, RoundedCornerShape(14.dp)).padding(12.dp), Arrangement.spacedBy(12.dp), Alignment.CenterVertically) {
        Box(Modifier.clearAndSetSemantics {}) { KeepsakeStanding(keepsake, 30.dp) }
        Beside(Modifier.weight(1f), under = 4.dp) {
            Column(Modifier.semantics(mergeDescendants = true) {}, Arrangement.spacedBy(2.dp)) {
                Text("Comes with a keepsake: the ${keepsake.label.lowercase()}", style = Theme.callout)
                Text(
                    when {
                        mine == null -> "It can stand among the books on a bookcase."
                        !earned -> "Earn this stamp to set it out among your books."
                        out -> "It's on your shelf. Tap it there to move it."
                        else -> "Set it out among the books on your shelf."
                    },
                    color = Theme.colors.inkMuted, style = Theme.footnote,
                )
            }
            if (changes != null && known) SmallPill(if (out) "Put away" else "Set it out", { saving.run { if (out) changes.putAway(keepsake) else changes.setOut(keepsake) } }, enabled = !saving.busy)
        }
    }
}
