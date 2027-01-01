package live.bookworms.app.book

import androidx.compose.animation.animateContentSize
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.SpanStyle
import androidx.compose.ui.text.buildAnnotatedString
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.withStyle
import androidx.compose.ui.unit.dp
import live.bookworms.app.R
import live.bookworms.app.design.Avatar
import live.bookworms.app.design.Chevron
import live.bookworms.app.design.Fold
import live.bookworms.app.design.RowDivider
import live.bookworms.app.design.TextIcon
import live.bookworms.app.design.Theme
import live.bookworms.app.friends.PeopleDoors
import live.bookworms.rules.FinishTime
import live.bookworms.rules.FinishTimes
import live.bookworms.rules.Words

private val Soft = RoundedCornerShape(14.dp)

/** Who finished this book in how many days, then who is reading it now. */
@Composable
internal fun FinishTimesFold(times: List<FinishTime>, me: String, open: Boolean, turn: () -> Unit, doors: PeopleDoors, modifier: Modifier = Modifier) = Column(modifier.fillMaxWidth().animateContentSize()) {
    Fold(open, turn) {
        Row(Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.spacedBy(10.dp), verticalAlignment = Alignment.CenterVertically) {
            TextIcon(R.drawable.flag, 20.dp, Theme.colors.accent)
            Text("Finish times", Modifier.weight(1f), style = Theme.callout.copy(fontWeight = FontWeight.SemiBold))
            Chevron(open)
        }
    }
    if (open) Column(Modifier.fillMaxWidth().padding(bottom = 4.dp), verticalArrangement = Arrangement.spacedBy(10.dp)) {
        FinishPlaces(times, me, doors.person)
        Text(FinishTimes.NOTE, color = Theme.colors.inkMuted, style = Theme.footnote)
    }
}

/** Who took how many days, and then who is still at it. Each leads to that [person]. */
@Composable
internal fun FinishPlaces(times: List<FinishTime>, me: String, person: (username: String) -> Unit) {
    val done = FinishTimes.done(times)
    if (done.isNotEmpty()) Column {
        done.forEachIndexed { i, time ->
            if (i > 0) RowDivider()
            Place(time, you = time.id == me) { person(time.username) }
        }
    }
    val reading = FinishTimes.stillReading(times, me)
    if (reading.isNotEmpty()) Column(Modifier.fillMaxWidth().background(Theme.colors.accentSoft, Soft).padding(horizontal = 12.dp, vertical = 4.dp), verticalArrangement = Arrangement.spacedBy(4.dp)) {
        for (time in reading) StillReading(time) { person(time.username) }
    }
}

@Composable
private fun Place(time: FinishTime, you: Boolean, open: () -> Unit) {
    val colors = Theme.colors
    val large = Theme.largeText
    val days = @Composable { Text(FinishTimes.days(time.days ?: 1), color = colors.ink, softWrap = large, style = Theme.display(17).copy(fontFeatureSettings = "tnum")) }
    Row(
        Modifier.fillMaxWidth().clip(RoundedCornerShape(12.dp)).clickable(onClickLabel = "Open their page".takeIf { !you }, role = Role.Button, onClick = open).heightIn(min = 48.dp).padding(vertical = 10.dp),
        horizontalArrangement = Arrangement.spacedBy(12.dp), verticalAlignment = Alignment.CenterVertically,
    ) {
        val place = time.place ?: 1
        Text("$place", Modifier.widthIn(min = 18.dp).semantics { contentDescription = "Place $place" }, color = if (place == 1) colors.accent else colors.inkMuted, style = Theme.display(17).copy(fontFeatureSettings = "tnum"))
        Avatar(time.avatarUrl, time.name, Modifier.size(34.dp).then(if (you) Modifier.border(2.dp, colors.accent, CircleShape) else Modifier))
        Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(1.dp)) {
            Text(if (you) "You" else time.name, style = Theme.callout.copy(fontWeight = FontWeight.SemiBold))
            FinishTimes.format(time.format)?.let { Text(it, color = colors.inkMuted, style = Theme.footnote) }
            // Beside the name there's no room for them with large text.
            if (large) days()
        }
        if (!large) days()
    }
}

/** "Leo is on day 4, at 71%". */
@Composable
private fun StillReading(time: FinishTime, open: () -> Unit) = Row(
    Modifier.fillMaxWidth().clip(RoundedCornerShape(12.dp)).clickable(onClickLabel = "Open their page", role = Role.Button, onClick = open).heightIn(min = 48.dp),
    horizontalArrangement = Arrangement.spacedBy(10.dp), verticalAlignment = Alignment.CenterVertically,
) {
    Avatar(time.avatarUrl, time.name, Modifier.size(28.dp))
    Text(buildAnnotatedString {
        withStyle(SpanStyle(fontWeight = FontWeight.SemiBold)) { append(Words.firstName(time.name)) }
        append(" ${FinishTimes.reading(time.day, time.percent)}")
    }, style = Theme.callout)
}

/** While you read: how quickly the others got through it. Leads to Finish times. */
@Composable
internal fun PaceNote(pace: FinishTimes.Pace, open: () -> Unit) = Row(
    Modifier.fillMaxWidth().clip(Soft).background(Theme.colors.accentSoft).clickable(onClickLabel = "Show finish times", role = Role.Button, onClick = open).heightIn(min = 48.dp).padding(horizontal = 12.dp, vertical = 8.dp),
    horizontalArrangement = Arrangement.spacedBy(10.dp), verticalAlignment = Alignment.CenterVertically,
) {
    Avatar(pace.who.avatarUrl, pace.who.name, Modifier.size(28.dp))
    Text(pace.text, style = Theme.callout)
}
