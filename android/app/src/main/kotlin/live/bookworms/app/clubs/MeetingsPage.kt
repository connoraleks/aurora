package live.bookworms.app.clubs

import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.padding
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Modifier
import androidx.compose.ui.unit.dp
import androidx.lifecycle.Lifecycle
import androidx.lifecycle.compose.LocalLifecycleOwner
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import androidx.lifecycle.repeatOnLifecycle
import live.bookworms.app.R
import live.bookworms.app.design.EmptyNote
import live.bookworms.app.design.Lines
import live.bookworms.app.design.RoundButton
import live.bookworms.app.design.TitledCard
import live.bookworms.app.design.Waiting
import live.bookworms.app.friends.NotLoaded
import live.bookworms.app.library.OutOfDate
import live.bookworms.app.library.WhenSlow
import live.bookworms.app.shell.SubPage

/** When a club meets (MeetingsView on the iPhone): what's coming, where you say whether you come, and what's over. */
@Composable
fun MeetingsPage(model: MeetingsModel, club: ClubModel, me: String, doors: ClubDoors, back: () -> Unit) {
    val about by club.page.collectAsStateWithLifecycle()
    val known by model.page.collectAsStateWithLifecycle()
    val life = LocalLifecycleOwner.current
    LaunchedEffect(model, life) { life.repeatOnLifecycle(Lifecycle.State.RESUMED) { model.load() } }
    var planning by rememberSaveable { mutableStateOf(false) }
    InItsColor(about.club) {
        SubPage(back, "Meetings", width = 720.dp, glow = clubLight(about.club), again = { model.load() }, end = about.club?.takeIf { it.role.isAdmin }?.let { { RoundButton(R.drawable.plus, "Schedule a meeting", { planning = true }) } }) {
            val its = about.club ?: return@SubPage NoClub(about, club::again)
            val coming = known.coming
            when {
                coming != null -> {
                    known.old?.let { OutOfDate(it, what = "meetings", whose = "these") }
                    if (coming.isEmpty()) EmptyNote("Nothing scheduled", if (its.role.isAdmin) "Schedule the next meeting and members can RSVP." else "An admin will schedule the next one.")
                    else TitledCard("Upcoming") {
                        Lines(coming, { it.id }) { meeting ->
                            Column(Modifier.padding(bottom = 10.dp), verticalArrangement = Arrangement.spacedBy(2.dp)) {
                                MeetingRow(meeting) { doors.meeting(its.id, meeting.id) }
                                ComingPills(meeting, me) { model.answer(meeting.id, it) }
                            }
                        }
                    }
                }
                known.old != null -> NotLoaded(known.old, "meetings") { model.load() }
                else -> WhenSlow { Waiting("Loading the meetings") }
            }
            val past = known.past
            if (!past.isNullOrEmpty()) TitledCard("Past") { Lines(past, { it.id }) { meeting -> MeetingRow(meeting) { doors.meeting(its.id, meeting.id) } } }
            // One way to try again is enough.
            else if (coming != null && past == null) known.pastOld?.let { NotLoaded(it, "past meetings") { model.load() } }
        }
    }
    if (planning) about.club?.let { MeetingSheet(model, it, null) { planning = false } }
}
