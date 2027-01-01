package live.bookworms.app.clubs

import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.FlowRow
import androidx.compose.runtime.Composable
import androidx.compose.ui.Modifier
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.role
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import live.bookworms.app.R
import live.bookworms.app.data.Club
import live.bookworms.app.design.Hint
import live.bookworms.app.design.OpenRow
import live.bookworms.app.design.RowDivider
import live.bookworms.app.design.StampFace
import live.bookworms.app.design.TitledCard
import live.bookworms.rules.Trophies
import live.bookworms.app.goals.Quiet
import live.bookworms.rules.Quest
import live.bookworms.rules.StampTone
import live.bookworms.rules.Words

/**
 * The seals a club has earned together with the ones it's working on, and its goal for the year (ClubTrophiesCard
 * on the iPhone). There's no card without either.
 */
@Composable
internal fun TrophiesCard(club: Club, quests: List<Quest>?, goal: GoalLine?, doors: ClubDoors) {
    val trophies = quests?.takeIf { it.isNotEmpty() }?.let(Trophies::of)
    val line = goal?.takeIf { it.goal != null || club.role.isAdmin }
    if (trophies == null && line == null) return
    TitledCard("Trophies", end = trophies?.let { { Quiet("${Words.formatCount(it.earned)} earned") } }) {
        if (trophies != null) {
            FlowRow(horizontalArrangement = Arrangement.spacedBy(12.dp), verticalArrangement = Arrangement.spacedBy(12.dp)) { for (quest in trophies.seals) Seal(quest, 54.dp) }
            trophies.next?.let { Hint(it) }
        }
        if (line != null) {
            if (trophies != null) RowDivider()
            OpenRow("${line.year} club goal", listOf(line.goal?.progressText ?: "Set one"), { doors.goal(club.id) })
        }
    }
}

/** What a [quest] leaves: a gold seal once the club did it, and until then its outline. */
@Composable
internal fun Seal(quest: Quest, size: Dp) = StampFace(
    if (quest.pages) R.drawable.seal_pages else R.drawable.seal_halfway, if (quest.earned) StampTone.Gold else StampTone.Locked, size,
    Modifier.semantics {
        contentDescription = quest.says
        role = Role.Image
    },
)
