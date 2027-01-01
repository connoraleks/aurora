package live.bookworms.app.clubs

import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.key
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.unit.dp
import androidx.lifecycle.Lifecycle
import androidx.lifecycle.compose.LocalLifecycleOwner
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import androidx.lifecycle.repeatOnLifecycle
import java.time.Instant
import live.bookworms.app.data.GoalRow
import live.bookworms.app.data.MyClub
import live.bookworms.app.design.GlassPanel
import live.bookworms.app.design.Hint
import live.bookworms.app.design.Overline
import live.bookworms.app.design.PillButton
import live.bookworms.app.design.PillKind
import live.bookworms.app.design.ProgressLine
import live.bookworms.app.design.Theme
import live.bookworms.app.design.TitledCard
import live.bookworms.app.design.Waiting
import live.bookworms.app.friends.NotLoaded
import live.bookworms.app.goals.Quiet
import live.bookworms.app.home.PanelShape
import live.bookworms.app.library.OutOfDate
import live.bookworms.app.library.WhenSlow
import live.bookworms.app.search.clubs
import live.bookworms.app.shell.SubPage
import live.bookworms.rules.ClubGoal

/**
 * Where bookworms.live/goal leads (ClubGoalsView on the iPhone): each of your clubs with its goal, [theOne] club's
 * own page, or when you're in none the ways to a goal, of which [your] own is one.
 */
@Composable
fun ClubGoalsPage(model: ClubGoalsModel, your: () -> Unit, doors: ClubDoors, now: () -> Instant, back: () -> Unit, theOne: @Composable (clubId: String, back: () -> Unit) -> Unit) {
    val known by model.page.collectAsStateWithLifecycle()
    val life = LocalLifecycleOwner.current
    LaunchedEffect(model, life) { life.repeatOnLifecycle(Lifecycle.State.RESUMED) { model.load() } }
    val clubs = known.clubs
    if (clubs?.size == 1) return theOne(clubs.single().id, back)
    val year = clubs?.firstNotNullOfOrNull { known.goals[it.id]?.year } ?: now().let { ClubGoal.nextYear(it) ?: ClubGoal.year(it) }
    SubPage(back, width = 720.dp, again = { model.load() }) {
        when {
            clubs == null -> if (known.old == null) WhenSlow { Waiting("Loading your clubs") } else NotLoaded(known.old, "your clubs") { model.load() }
            clubs.isEmpty() -> {
                known.old?.let { OutOfDate(it, what = "clubs") }
                GoalsHeading("Reading goal", "How much will you read in $year?")
                Way("Your goal", "Pick a number of books, pages or hours. Every format counts.") { PillButton("Set my goal", your) }
                Way("A club goal", "What members read adds up to one number. Start a club or join one, then set it from the club page.") { PillButton("Start or join a club", doors.all, kind = PillKind.Secondary) }
            }
            else -> {
                known.old?.let { OutOfDate(it, what = "goals", whose = "these") }
                GoalsHeading("Club goal", "Read $year together", "Pick a club to see its goal.")
                for (club in clubs) key(club.id) { GoalOf(club, known.goals[club.id]) { doors.goal(club.id) } }
            }
        }
    }
}

@Composable
private fun GoalsHeading(over: String, title: String, line: String? = null) = Column(verticalArrangement = Arrangement.spacedBy(6.dp)) {
    Overline(over)
    Text(title, Modifier.semantics { heading() }, style = Theme.display(28))
    if (line != null) Text(line, color = Theme.colors.inkMuted)
}

/** One way to a goal, for who is in no club yet. */
@Composable
private fun Way(title: String, detail: String, go: @Composable () -> Unit) = TitledCard(title) {
    Hint(detail)
    go()
}

/** A club and its goal, or that it has none yet. When nobody could say, only the club. */
@Composable
private fun GoalOf(club: MyClub, row: GoalRow?, open: () -> Unit) = GlassPanel(Modifier.fillMaxWidth().clip(PanelShape).clickable(role = Role.Button, onClick = open)) {
    Column(Modifier.fillMaxWidth(), verticalArrangement = Arrangement.spacedBy(8.dp)) {
        Text(club.name, style = Theme.display(17))
        val goal = row?.goal
        if (goal != null) {
            Hint(goal.title)
            ProgressLine(goal.progress * 100.0 / goal.target, height = 6.dp)
            Quiet(goal.progressText)
        } else if (row != null) Hint(if (row.canEdit) "No goal yet. Set one." else "No goal yet")
    }
}
