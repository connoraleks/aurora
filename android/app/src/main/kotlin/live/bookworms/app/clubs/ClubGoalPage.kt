package live.bookworms.app.clubs

import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.key
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.lifecycle.Lifecycle
import androidx.lifecycle.compose.LocalLifecycleOwner
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import androidx.lifecycle.repeatOnLifecycle
import java.time.Instant
import java.time.ZoneId
import kotlinx.serialization.Serializable
import live.bookworms.app.data.ClubMember
import live.bookworms.app.data.GoalRow
import live.bookworms.app.design.Avatar
import live.bookworms.app.design.Beside
import live.bookworms.app.design.EmptyNote
import live.bookworms.app.design.GlassPanel
import live.bookworms.app.design.Hint
import live.bookworms.app.design.PillButton
import live.bookworms.app.design.PillKind
import live.bookworms.app.design.ProgressLine
import live.bookworms.app.design.RowDivider
import live.bookworms.app.design.Theme
import live.bookworms.app.design.TitledCard
import live.bookworms.app.design.Waiting
import live.bookworms.app.design.keptAsText
import live.bookworms.app.friends.NotLoaded
import live.bookworms.app.goals.Change
import live.bookworms.app.goals.Quiet
import live.bookworms.app.library.OutOfDate
import live.bookworms.app.library.WhenSlow
import live.bookworms.app.shell.SubPage
import live.bookworms.app.stats.GoalRing
import live.bookworms.rules.ClubGoal
import live.bookworms.rules.Days
import live.bookworms.rules.Percent
import live.bookworms.rules.Words

/** What the sheet is about: a year, and what its goal was when it opened. */
@Serializable
internal data class SettingGoal(val year: Int, val goal: ClubGoal.Goal?)

/** A club's goal for a year (ClubGoalView on the iPhone): how far along it is, who adds to it, and setting it. */
@Composable
fun ClubGoalPage(model: ClubGoalModel, club: ClubModel, me: String, doors: ClubDoors, back: () -> Unit) {
    val about by club.page.collectAsStateWithLifecycle()
    val known by model.page.collectAsStateWithLifecycle()
    val life = LocalLifecycleOwner.current
    LaunchedEffect(model, life) { life.repeatOnLifecycle(Lifecycle.State.RESUMED) { model.load() } }
    /** As it was when you began: the sheet stays when somebody takes the goal away meanwhile. */
    var setting by rememberSaveable(stateSaver = keptAsText<SettingGoal?>()) { mutableStateOf(null) }
    val its = about.club
    InItsColor(its) {
        SubPage(back, width = 720.dp, glow = clubLight(its), again = { model.load() }) {
            val row = known.row
            when {
                about.gone -> EmptyNote("Goal not found", "You may have left this club.")
                its == null -> NoClub(about, club::again)
                row != null -> {
                    known.old?.let { OutOfDate(it, what = "goal", whose = "this") }
                    GoalHeading(row, its.name) { doors.club(its.id) }
                    GoalCard(row, known.next, model.now()) { setting = SettingGoal(it.year, it.goal) }
                    row.goal?.let { goal ->
                        TitledCard("Who's adding to it", end = { Quiet("${Words.formatCount(row.contributors)} of ${Words.counted(row.members, "member")}") }) { WhoAdds(goal, known.leaders, me, doors.person) }
                    }
                    Quiet(ClubGoal.RULES)
                }
                known.old != null -> NotLoaded(known.old, "the goal") { model.load() }
                else -> WhenSlow { Waiting("Loading the goal") }
            }
        }
    }
    setting?.let { one -> its?.let { ClubGoalSheet(model, one, it.members.size) { setting = null } } }
}

@Composable
private fun GoalHeading(row: GoalRow, club: String, open: () -> Unit) = Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
    ClubNameLink(club, open)
    Text("${row.year} club goal", Modifier.semantics { heading() }, style = Theme.display(28))
    if (row.goal == null) Text(ClubGoal.prompt(row.year, row.canEdit), color = Theme.colors.inkMuted)
}

/** How far along it is, and next year's under it. Who runs the club sets both. */
@Composable
private fun GoalCard(row: GoalRow, next: GoalRow?, now: Instant, set: (GoalRow) -> Unit) = GlassPanel(Modifier.fillMaxWidth()) {
    Column(verticalArrangement = Arrangement.spacedBy(16.dp)) {
        val goal = row.goal
        if (goal != null) GoalRingLines(goal, row.mine, Days.dayKey("$now", ZoneId.systemDefault().id), large = true)
        else if (!row.canEdit) Column(verticalArrangement = Arrangement.spacedBy(6.dp)) {
            Text("No goal yet", style = Theme.display(20))
            Hint("Ask your club's owner or an admin to set one. Your reading will count from January 1.")
        }
        // A year that's over can't be changed.
        if (row.canEdit && row.year >= ClubGoal.year(now)) {
            if (goal == null) PillButton("Set the goal", { set(row) }) else PillButton("Change the goal", { set(row) }, kind = PillKind.Secondary)
        }
        if (next != null) {
            RowDivider()
            Beside(Modifier.fillMaxWidth()) {
                Quiet(ClubGoal.ahead(next.year, next.goal))
                if (next.canEdit) Change("Set a ${next.year} goal".takeIf { next.goal == null }, "Change the ${next.year} goal") { set(next) }
            }
        }
    }
}

/** A ring that fills toward the [goal], with what it is, how far it is [today], how that's going and what's from you ([mine]). */
@Composable
internal fun GoalRingLines(goal: ClubGoal.Goal, mine: Int?, today: String, large: Boolean) {
    val pace = goal.pace(today)
    val ring = @Composable { GoalRing(goal.share.toFloat(), "${Percent.whole(goal.progress * 100.0 / goal.target)}%", if (large) 84.dp else 60.dp, if (large) 8.dp else 6.dp, if (large) Theme.callout else Theme.footnote) }
    val words = @Composable { room: Modifier ->
        Column(room, verticalArrangement = Arrangement.spacedBy(4.dp)) {
            Text(goal.title, style = Theme.display(if (large) 22 else 17))
            Quiet(goal.progressText)
            Text(pace.line, color = if (pace.status == ClubGoal.Status.Done || pace.status == ClubGoal.Status.Ahead) Theme.colors.success else Theme.colors.inkMuted, style = Theme.footnote)
            if (mine != null && mine > 0) Quiet(ClubGoal.mine(goal.kind, mine))
        }
    }
    val one = Modifier.fillMaxWidth().semantics(mergeDescendants = true) {}
    if (Theme.largeText) {
        Column(one, verticalArrangement = Arrangement.spacedBy(12.dp)) {
            ring()
            words(Modifier)
        }
    } else {
        Row(one, horizontalArrangement = Arrangement.spacedBy(16.dp), verticalAlignment = Alignment.CenterVertically) {
            ring()
            words(Modifier.weight(1f))
        }
    }
}

/** Those who added most, against the one who added the most of all. */
@Composable
private fun WhoAdds(goal: ClubGoal.Goal, leaders: List<Pair<ClubMember, Int>>, me: String, open: (username: String) -> Unit) {
    if (leaders.isEmpty()) return Quiet(if (goal.progress > 0) "Members you can see haven't added to it yet." else "Nobody has added to it yet. Log some reading and you'll be first.")
    val most = leaders.maxOf { it.second }
    Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
        for ((who, amount) in leaders) key(who.userId) {
            val person = who.person
            val way = if (person == null) Modifier.semantics(mergeDescendants = true) {} else Modifier.clickable(role = Role.Button) { open(person.username) }
            Column(Modifier.fillMaxWidth().clip(RoundedCornerShape(12.dp)).then(way).heightIn(min = 48.dp), verticalArrangement = Arrangement.spacedBy(6.dp, Alignment.CenterVertically)) {
                Beside(Modifier.fillMaxWidth(), under = 2.dp, inset = 38.dp) {
                    Row(horizontalArrangement = Arrangement.spacedBy(10.dp), verticalAlignment = Alignment.CenterVertically) {
                        Avatar(person?.avatarUrl, who.name, Modifier.size(28.dp))
                        Text(if (who.userId == me) "You" else who.name, maxLines = if (Theme.largeText) 3 else 1, overflow = TextOverflow.Ellipsis, style = Theme.callout)
                    }
                    Quiet(ClubGoal.amount(goal.kind, amount))
                }
                ProgressLine(amount * 100.0 / most, height = 6.dp, least = 6.dp)
            }
        }
    }
}
