package live.bookworms.app.clubs

import androidx.compose.animation.core.animateFloatAsState
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.sizeIn
import androidx.compose.foundation.selection.selectable
import androidx.compose.foundation.selection.toggleable
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.Checkbox
import androidx.compose.material3.CheckboxDefaults
import androidx.compose.material3.RadioButton
import androidx.compose.material3.RadioButtonDefaults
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
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.clearAndSetSemantics
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.semantics.text
import androidx.compose.ui.text.AnnotatedString
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.lifecycle.Lifecycle
import androidx.lifecycle.compose.LocalLifecycleOwner
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import androidx.lifecycle.repeatOnLifecycle
import live.bookworms.app.R
import live.bookworms.app.data.Poll
import live.bookworms.app.data.PollOption
import live.bookworms.app.design.Choice
import live.bookworms.app.design.EmptyNote
import live.bookworms.app.design.GlassPanel
import live.bookworms.app.design.MenuButton
import live.bookworms.app.design.PillButton
import live.bookworms.app.design.Problem
import live.bookworms.app.design.Question
import live.bookworms.app.design.Theme
import live.bookworms.app.design.Waiting
import live.bookworms.app.design.reaching
import live.bookworms.app.design.rememberSaving
import live.bookworms.app.design.seen
import live.bookworms.app.friends.NotLoaded
import live.bookworms.app.friends.holding
import live.bookworms.app.library.OutOfDate
import live.bookworms.app.library.Outcome
import live.bookworms.app.library.WhenSlow
import live.bookworms.app.shell.SubPage
import live.bookworms.rules.Words

/** What a club asks itself (PollsView on the iPhone), the latest first, where you vote and ask something yourself. */
@Composable
fun PollsPage(model: PollsModel, club: ClubModel, me: String, doors: ClubDoors, back: () -> Unit) {
    val about by club.page.collectAsStateWithLifecycle()
    val known by model.page.collectAsStateWithLifecycle()
    val life = LocalLifecycleOwner.current
    LaunchedEffect(model, life) { life.repeatOnLifecycle(Lifecycle.State.RESUMED) { model.load() } }
    var asking by rememberSaveable { mutableStateOf(false) }
    var deleting by rememberSaveable { mutableStateOf<String?>(null) }
    val saving = rememberSaving("polls")
    InItsColor(about.club) {
        SubPage(back, "Polls", width = 720.dp, glow = clubLight(about.club), again = { model.load() }) {
            val its = about.club ?: return@SubPage NoClub(about, club::again)
            PillButton("Start a poll", { asking = true })
            val polls = known.polls
            when {
                polls != null -> {
                    known.old?.let { OutOfDate(it, what = "polls", whose = "these") }
                    if (polls.isEmpty()) EmptyNote("No polls yet", "Ask the club anything: when to meet, snacks, the next genre.")
                    for (poll in polls) key(poll.id) {
                        PollCard(poll, me, poll.isOpen(model.now()), doors.person, if (poll.byId != me && !its.role.isAdmin) null else { open ->
                            listOfNotNull(
                                if (open) Choice("Close poll", R.drawable.lock, enabled = !saving.busy) { saving.run { model.close(poll.id) } } else null,
                                Choice("Delete poll", R.drawable.remove, danger = true, enabled = !saving.busy) { deleting = poll.id },
                            )
                        }) { model.vote(poll.id, it) }
                    }
                }
                known.old != null -> NotLoaded(known.old, "polls") { model.load() }
                else -> WhenSlow { Waiting("Loading the polls") }
            }
        }
    }
    if (asking && about.club != null) PollSheet(model) { asking = false }
    deleting?.let { id -> Question("Delete this poll?", "Delete poll", { saving.run { model.delete(id) } }, "Its votes go with it.", close = { deleting = null }) }
    (saving.answer as? Outcome.Failed)?.let { Problem(it.words) { saving.told() } }
}

/** One question and its answers. Who may look after it has [choices]. */
@Composable
private fun PollCard(poll: Poll, me: String, open: Boolean, person: (username: String) -> Unit, choices: ((open: Boolean) -> List<Choice>)?, vote: (optionId: String) -> Unit) {
    var menu by remember { mutableStateOf(false) }
    GlassPanel(Modifier.fillMaxWidth().holding(if (choices == null) null else ({ menu = true }))) {
        Column(verticalArrangement = Arrangement.spacedBy(10.dp)) {
            Row {
                Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(4.dp)) {
                    Text(poll.question, Modifier.semantics { heading() }, style = Theme.body.copy(fontWeight = FontWeight.SemiBold))
                    PollFacts(poll, open, person)
                }
                if (choices != null) Box(Modifier.reaching()) { MenuButton("Poll options", menu, { menu = it }, Modifier, choices(open)) }
            }
            for (option in poll.options) Answer(poll, option, option.id in poll.picksOf(me), open) { vote(option.id) }
            Text("${Words.counted(poll.voters, "person", "people")} voted", color = Theme.colors.inkMuted, style = Theme.footnote)
        }
    }
}

/** Who asked, how many you may pick, and whether it's over. */
@Composable
private fun PollFacts(poll: Poll, open: Boolean, person: (username: String) -> Unit) = Row(horizontalArrangement = Arrangement.spacedBy(6.dp), verticalAlignment = Alignment.CenterVertically) {
    val style = Theme.footnote.copy(color = Theme.colors.inkMuted)
    poll.by?.let { who ->
        Box(Modifier.weight(1f, fill = false).reaching().clip(RoundedCornerShape(12.dp)).clickable(role = Role.Button) { person(who.username) }.sizeIn(minWidth = 48.dp, minHeight = 48.dp), contentAlignment = Alignment.CenterStart) {
            Text(who.displayName, Modifier.seen(), maxLines = 1, overflow = TextOverflow.Ellipsis, style = style.copy(fontWeight = FontWeight.SemiBold))
        }
        Text("·", Modifier.clearAndSetSemantics {}, style = style)
    }
    Text(listOfNotNull(if (poll.many) "Pick any" else "Pick one", if (open) null else "Closed").joinToString(" · "), style = style)
}

/** One answer, filled as far as its part of all the votes. */
@Composable
private fun Answer(poll: Poll, option: PollOption, mine: Boolean, open: Boolean, vote: () -> Unit) {
    val count = poll.count(option.id)
    val share by animateFloatAsState(count / maxOf(1, poll.votes.size).toFloat(), label = "share")
    val shape = RoundedCornerShape(12.dp)
    val fill = if (mine) Theme.colors.accentSoft else Theme.colors.surfaceSunken
    Row(
        Modifier.fillMaxWidth().clip(shape).drawBehind { drawRect(fill, size = size.copy(width = size.width * share)) }.border(1.dp, Theme.colors.line, shape)
            .then(if (poll.many) Modifier.toggleable(mine, open, Role.Checkbox) { vote() } else Modifier.selectable(mine, open, Role.RadioButton, onClick = vote))
            .heightIn(min = 48.dp).padding(horizontal = 14.dp, vertical = 10.dp),
        horizontalArrangement = Arrangement.spacedBy(12.dp), verticalAlignment = Alignment.CenterVertically,
    ) {
        if (poll.many) Checkbox(mine, null, enabled = open, colors = CheckboxDefaults.colors(Theme.colors.accent, Theme.colors.fieldEdge, Theme.colors.accentInk, disabledCheckedColor = Theme.colors.inkMuted, disabledUncheckedColor = Theme.colors.fieldEdge))
        else RadioButton(mine, null, enabled = open, colors = RadioButtonDefaults.colors(Theme.colors.accent, Theme.colors.fieldEdge, Theme.colors.inkMuted, Theme.colors.fieldEdge))
        Text(option.label, Modifier.weight(1f), style = Theme.callout)
        Text("$count", Modifier.clearAndSetSemantics { text = AnnotatedString(Words.counted(count, "vote")) }, color = Theme.colors.inkMuted, style = Theme.footnote)
    }
}
