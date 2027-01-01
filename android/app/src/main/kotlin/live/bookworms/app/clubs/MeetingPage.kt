package live.bookworms.app.clubs

import androidx.annotation.DrawableRes
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.FlowRow
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.lifecycle.Lifecycle
import androidx.lifecycle.compose.LocalLifecycleOwner
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import androidx.lifecycle.repeatOnLifecycle
import java.time.ZoneId
import live.bookworms.app.R
import live.bookworms.app.book.ReportSheet
import live.bookworms.app.data.Meeting
import live.bookworms.app.data.Rsvp
import live.bookworms.app.design.Avatar
import live.bookworms.app.design.CardAction
import live.bookworms.app.design.Chevron
import live.bookworms.app.design.Choice
import live.bookworms.app.design.EmptyNote
import live.bookworms.app.design.GlassPanel
import live.bookworms.app.design.MenuButton
import live.bookworms.app.design.NO_BROWSER
import live.bookworms.app.design.NO_CALENDAR
import live.bookworms.app.design.Problem
import live.bookworms.app.design.Question
import live.bookworms.app.design.SmallPill
import live.bookworms.app.design.TextIcon
import live.bookworms.app.design.Theme
import live.bookworms.app.design.TitledCard
import live.bookworms.app.design.Waiting
import live.bookworms.app.design.keptAsText
import live.bookworms.app.design.openLink
import live.bookworms.app.design.reaching
import live.bookworms.app.design.rememberSaving
import live.bookworms.app.friends.NotLoaded
import live.bookworms.app.library.OutOfDate
import live.bookworms.app.library.Outcome
import live.bookworms.app.library.WhenSlow
import live.bookworms.app.shell.SubPage
import live.bookworms.rules.Coming
import live.bookworms.rules.MeetingTimes

/** What's open over the page. */
private enum class OnMeeting { Delete, Report }

/** One time a club meets (MeetingDetailView on the iPhone): when and where, whether you come, what it's about and who else comes. */
@Composable
fun MeetingPage(model: MeetingsModel, club: ClubModel, id: String, me: String, doors: ClubDoors, back: () -> Unit) {
    val about by club.page.collectAsStateWithLifecycle()
    val known by model.page.collectAsStateWithLifecycle()
    val life = LocalLifecycleOwner.current
    LaunchedEffect(model, id, life) { life.repeatOnLifecycle(Lifecycle.State.RESUMED) { model.open(id) } }
    val context = LocalContext.current
    val deleting = rememberSaving("delete the meeting")
    LaunchedEffect(deleting.answer) { if (deleting.answer == Outcome.Saved) back() }
    var over by rememberSaveable { mutableStateOf<OnMeeting?>(null) }
    /** As it was when you began: the form stays when somebody calls it off meanwhile. */
    var editing by rememberSaveable(stateSaver = keptAsText<Meeting?>()) { mutableStateOf(null) }
    var problem by rememberSaveable { mutableStateOf<String?>(null) }
    var menu by remember { mutableStateOf(false) }

    val its = about.club
    val found = known.find(id)
    // It isn't "not found" in the moment before the page closes.
    var last by remember { mutableStateOf(found) }
    if (found != null) last = found
    val meeting = found ?: last.takeIf { deleting.busy || deleting.answer == Outcome.Saved }
    val lost = meeting == null && !known.isGone(id) && known.troubleWith(id) == null && known.coming != null
    LaunchedEffect(lost) { if (lost) model.open(id) }

    val calendar = { one: Meeting, name: String -> if (!context.addToCalendar(one, name)) problem = NO_CALENDAR }
    InItsColor(its) {
        SubPage(back, width = 720.dp, glow = clubLight(its), again = { model.open(id) }, end = if (its == null || meeting == null) null else ({
            MenuButton("Meeting options", menu, { menu = it }, choices = buildList {
                add(Choice("Add to calendar", R.drawable.calendar_add) { calendar(meeting, its.name) })
                if (its.role.isAdmin) add(Choice("Edit", R.drawable.edit) { editing = meeting })
                if (its.role.isAdmin) add(Choice("Delete meeting", R.drawable.remove, danger = true, apart = true, enabled = !deleting.busy) { over = OnMeeting.Delete })
                else add(Choice("Report", R.drawable.flag, apart = true) { over = OnMeeting.Report })
            })
        })) {
            when {
                its == null -> NoClub(about, club::again)
                meeting != null -> {
                    (known.old ?: known.missed[id])?.let { OutOfDate(it, what = "meeting", whose = "this") }
                    MeetingHeading(meeting, its.name) { doors.club(its.id) }
                    GlassPanel(Modifier.fillMaxWidth()) {
                        Column(verticalArrangement = Arrangement.spacedBy(12.dp)) {
                            Text("Are you coming?", Modifier.semantics { heading() }, style = Theme.callout.copy(fontWeight = FontWeight.SemiBold))
                            ComingPills(meeting, me) { model.answer(id, it) }
                            CardAction("Add to calendar", Modifier.reaching()) { calendar(meeting, its.name) }
                        }
                    }
                    MeetingFacts(meeting, doors) { if (!context.openLink(it)) problem = NO_BROWSER }
                    WhosComing(meeting, doors.person)
                }
                known.isGone(id) -> EmptyNote("Meeting not found", "It may have been canceled.")
                known.troubleWith(id) != null -> NotLoaded(known.troubleWith(id), "this meeting") { model.open(id) }
                else -> WhenSlow { Waiting("Loading the meeting") }
            }
        }
    }
    when (over) {
        OnMeeting.Delete -> Question("Delete this meeting?", "Delete", { deleting.run { model.callOff(id) } }, "Members' RSVPs go with it.", close = { over = null })
        OnMeeting.Report -> ReportSheet("Report meeting", { reason, details -> model.report(id, reason, details) }) { over = null }
        null -> {}
    }
    editing?.let { one -> its?.let { MeetingSheet(model, it, one) { editing = null } } }
    (deleting.answer as? Outcome.Failed)?.let { Problem(it.words) { deleting.told() } }
    problem?.let { Problem(it) { problem = null } }
}

@Composable
private fun MeetingHeading(meeting: Meeting, club: String, open: () -> Unit) = Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
    ClubNameLink(club, open)
    Text(meeting.title, Modifier.semantics { heading() }, style = Theme.display(28))
    Text(meeting.time(), color = Theme.colors.inkMuted)
    MeetingTimes.clubTime(meeting.at, meeting.zone, ZoneId.systemDefault().id)?.let { Text("Club time: $it", color = Theme.colors.inkMuted, style = Theme.footnote) }
}

/** Where it is, how to be there from afar, what it's about, and what to know before. Nothing when there's none of that. */
@Composable
private fun MeetingFacts(meeting: Meeting, doors: ClubDoors, call: (String) -> Unit) {
    val book = meeting.book
    if (meeting.place == null && meeting.call == null && book == null && meeting.notes == null) return
    Column(Modifier.fillMaxWidth(), verticalArrangement = Arrangement.spacedBy(4.dp)) {
        meeting.place?.let { Fact(R.drawable.place, it) }
        meeting.call?.let { Fact(R.drawable.video, "Join the video call", strong = true) { call(it) } }
        if (book != null) {
            Fact(R.drawable.book, "Discussing ${book.title}", leads = true) { doors.book(book.id) }
            meeting.clubBookId?.let { SmallPill("Discussion", { doors.talk(meeting.clubId, it) }) }
        }
        meeting.notes?.let { Text(it, Modifier.padding(top = 10.dp), color = Theme.colors.inkMuted) }
    }
}

/** One line of those, which can lead somewhere. */
@Composable
private fun Fact(@DrawableRes icon: Int, words: String, strong: Boolean = false, leads: Boolean = false, open: (() -> Unit)? = null) = Row(
    Modifier.clip(RoundedCornerShape(12.dp)).then(if (open == null) Modifier else Modifier.clickable(role = Role.Button, onClick = open)).heightIn(min = if (open == null) 32.dp else 48.dp),
    horizontalArrangement = Arrangement.spacedBy(10.dp), verticalAlignment = Alignment.CenterVertically,
) {
    TextIcon(icon, 20.dp, if (strong) Theme.colors.accent else Theme.colors.inkMuted)
    Text(words, Modifier.weight(1f, fill = false), color = if (strong) Theme.colors.accent else Theme.colors.ink, style = if (strong) Theme.callout.copy(fontWeight = FontWeight.SemiBold) else Theme.callout)
    if (leads) Chevron()
}

/** Everybody by what they said, and each leads to their page. */
@Composable
private fun WhosComing(meeting: Meeting, open: (username: String) -> Unit) = TitledCard("Who's coming", end = { Text(meeting.summary(), color = Theme.colors.inkMuted, style = Theme.footnote) }) {
    if (meeting.rsvps.isEmpty()) return@TitledCard
    Column(verticalArrangement = Arrangement.spacedBy(12.dp)) {
        for (coming in Coming.entries) {
            val who = meeting.rsvps.filter { it.coming == coming }
            if (who.isNotEmpty()) Column(verticalArrangement = Arrangement.spacedBy(2.dp)) {
                Text(coming.label, Modifier.semantics { heading() }, color = Theme.colors.inkMuted, style = Theme.footnote.copy(fontWeight = FontWeight.SemiBold))
                FlowRow(horizontalArrangement = Arrangement.spacedBy(14.dp)) { for (one in who) Answered(one, open) }
            }
        }
    }
}

@Composable
private fun Answered(one: Rsvp, open: (username: String) -> Unit) {
    val name = one.person?.displayName ?: "Member"
    Row(
        Modifier.clip(RoundedCornerShape(12.dp)).then(one.person?.let { Modifier.clickable(role = Role.Button) { open(it.username) } } ?: Modifier).heightIn(min = 48.dp),
        horizontalArrangement = Arrangement.spacedBy(8.dp), verticalAlignment = Alignment.CenterVertically,
    ) {
        Avatar(one.person?.avatarUrl, name, Modifier.size(30.dp))
        Text(name, Modifier.weight(1f, fill = false), maxLines = 1, overflow = TextOverflow.Ellipsis, style = Theme.callout)
    }
}
