package live.bookworms.app.friends

import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.FlowRow
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.key
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.SolidColor
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import live.bookworms.app.design.Overline
import live.bookworms.app.design.ProgressLine
import live.bookworms.app.design.SmallPill
import live.bookworms.app.design.StampFace
import live.bookworms.app.design.Theme
import live.bookworms.app.design.TitledCard
import live.bookworms.app.design.tone
import live.bookworms.rules.Achievements
import live.bookworms.rules.Trophy
import live.bookworms.rules.TrophyKind
import live.bookworms.rules.Words


/**
 * The achievements on a page (TrophyCaseView on the iPhone): three in front, the pinned ones first, and
 * the rest by what they're for. Nobody's [firstName] is yours. Then those still to earn are among them,
 * with how far along you are. [open] shows one up close.
 */
@Composable
internal fun TrophyCase(all: List<Trophy>, firstName: String?, open: (Trophy) -> Unit) {
    var more by rememberSaveable { mutableStateOf(false) }
    val yours = firstName == null
    val front = Achievements.front(all)
    val listed = Achievements.shown(all, yours)
    TitledCard("Achievements", end = { Text("${Words.formatCount(all.count { it.earned })} earned", color = Theme.colors.inkMuted, style = Theme.footnote) }) {
        if (front.isEmpty()) Text(if (yours) "Log some reading to earn your first stamp." else "$firstName hasn't earned any yet.", color = Theme.colors.inkMuted, style = Theme.callout)
        else InFront(front, open)
        if (listed.size > front.size) {
            SmallPill(if (more) "Hide" else if (yours) "See all achievements" else "See all", { more = !more })
            if (more) TrophyList(listed, yours, open)
        }
    }
}

/** Three across, or with large text one on each line, where its name has room. */
@Composable
private fun InFront(front: List<Trophy>, open: (Trophy) -> Unit) {
    if (Theme.largeText) {
        Column { for (one in front) key(one.key) { Stamped(one, open) { StampRow(one, 56.dp) { Name(one, TextAlign.Start) } } } }
    } else {
        Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
            for (one in front) key(one.key) {
                Stamped(one, open, Modifier.weight(1f)) {
                    Column(Modifier.fillMaxWidth(), Arrangement.spacedBy(6.dp), Alignment.CenterHorizontally) {
                        StampFace(one.key, one.tone, 72.dp)
                        Name(one, TextAlign.Center)
                    }
                }
            }
            // One or two stand where they would with three.
            repeat(Achievements.FRONT - front.size) { Spacer(Modifier.weight(1f)) }
        }
    }
}

@Composable
private fun Stamped(one: Trophy, open: (Trophy) -> Unit, modifier: Modifier = Modifier, content: @Composable () -> Unit) =
    Box(modifier.clip(RoundedCornerShape(12.dp)).clickable(role = Role.Button) { open(one) }.heightIn(min = 48.dp).semantics { contentDescription = "${one.name}, ${one.earnedText.orEmpty()}" }.padding(vertical = 4.dp)) { content() }

@Composable
private fun Name(one: Trophy, align: TextAlign) = Column(horizontalAlignment = if (align == TextAlign.Center) Alignment.CenterHorizontally else Alignment.Start) {
    Text(one.name, textAlign = align, style = Theme.footnote.copy(fontWeight = FontWeight.SemiBold))
    if (one.levelCount > 1) Text("Level ${one.level} of ${one.levelCount}", color = Theme.colors.inkMuted, textAlign = align, style = Theme.footnote.copy(fontSize = 12.sp, lineHeight = 16.sp))
}

@Composable
private fun StampRow(one: Trophy, size: Dp, words: @Composable () -> Unit) = Row(Modifier.fillMaxWidth(), Arrangement.spacedBy(12.dp), Alignment.CenterVertically) {
    StampFace(one.key, one.tone, size)
    Box(Modifier.weight(1f)) { words() }
}

/** All of them by kind, each a row that shows it up close. */
@Composable
internal fun TrophyList(all: List<Trophy>, yours: Boolean, open: (Trophy) -> Unit) = Column(verticalArrangement = Arrangement.spacedBy(16.dp)) {
    for (kind in TrophyKind.entries) {
        val here = all.filter { it.kind == kind }
        if (here.isNotEmpty()) Column {
            Box(Modifier.padding(bottom = 4.dp).semantics(mergeDescendants = true) { heading() }) { Overline(kind.title) }
            for (one in here) key(one.key) { TrophyRow(one, yours) { open(one) } }
        }
    }
}

@Composable
private fun TrophyRow(one: Trophy, yours: Boolean, open: () -> Unit) = Box(Modifier.clip(RoundedCornerShape(12.dp)).clickable(role = Role.Button, onClick = open).heightIn(min = 48.dp).padding(vertical = 6.dp)) {
    StampRow(one, 44.dp) {
        val next = one.next.takeIf { yours }
        Column(Modifier.fillMaxWidth(), Arrangement.spacedBy(2.dp)) {
            FlowRow(horizontalArrangement = Arrangement.spacedBy(4.dp)) {
                Text(one.name, style = Theme.callout.copy(fontWeight = FontWeight.SemiBold))
                if (one.levelCount > 1 && one.earned) Text("· Level ${one.level}", color = Theme.colors.inkMuted, style = Theme.callout)
            }
            Text(next?.goal ?: one.earnedText.orEmpty(), color = Theme.colors.inkMuted, style = Theme.footnote)
            if (next != null) ProgressLine(next.fraction * 100, Modifier.padding(top = 4.dp), fill = SolidColor(Theme.colors.accent))
        }
    }
}
