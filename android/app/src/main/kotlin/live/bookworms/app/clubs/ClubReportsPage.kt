package live.bookworms.app.clubs

import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.FlowRow
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.key
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontStyle
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import androidx.lifecycle.Lifecycle
import androidx.lifecycle.compose.LocalLifecycleOwner
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import androidx.lifecycle.repeatOnLifecycle
import java.time.ZoneId
import kotlinx.coroutines.launch
import live.bookworms.app.data.ClubReport
import live.bookworms.app.data.ReportStatus
import live.bookworms.app.data.Reported
import live.bookworms.app.design.Beside
import live.bookworms.app.design.EmptyNote
import live.bookworms.app.design.GlassPanel
import live.bookworms.app.design.Hint
import live.bookworms.app.design.Problem
import live.bookworms.app.design.SmallPill
import live.bookworms.app.design.Theme
import live.bookworms.app.design.Waiting
import live.bookworms.app.friends.NotLoaded
import live.bookworms.app.library.OutOfDate
import live.bookworms.app.library.Outcome
import live.bookworms.app.library.WhenSlow
import live.bookworms.app.shell.SubPage
import live.bookworms.rules.Days
import live.bookworms.rules.Words

/** What was reported in a club (ClubReportsView on the iPhone), what waits first, and what to do about each. */
@Composable
fun ClubReportsPage(reports: ClubReports, doors: ClubDoors, back: () -> Unit) {
    val known by reports.page.page.collectAsStateWithLifecycle()
    val here by reports.here.collectAsStateWithLifecycle()
    val settling by reports.settling.collectAsStateWithLifecycle()
    val life = LocalLifecycleOwner.current
    LaunchedEffect(reports, life) { life.repeatOnLifecycle(Lifecycle.State.RESUMED) { reports.load() } }
    val scope = rememberCoroutineScope()
    var problem by rememberSaveable { mutableStateOf<String?>(null) }
    val does: (suspend () -> Outcome) -> Unit = { change -> scope.launch { (change() as? Outcome.Failed)?.let { problem = it.words } } }
    val club = known.club
    InItsColor(club) {
        SubPage(back, "Reports", width = 720.dp, again = { reports.load() }) {
            when {
                club == null -> NoClub(known) { scope.launch { reports.load() } }
                !club.role.isAdmin -> EmptyNote("Only the owner and admins can see what was reported.")
                else -> {
                    val all = here.all
                    if (all != null) here.old?.let { OutOfDate(it, what = "reports", whose = "these") }
                    Hint("Reports about messages, comments and meetings in this club. Hiding a message or comment keeps it from everyone but admins.")
                    when {
                        all == null && here.old != null -> NotLoaded(here.old, "what was reported") { reports.load() }
                        all == null -> WhenSlow { Waiting("Loading what was reported") }
                        all.isEmpty() -> EmptyNote("Nothing reported", "When a member reports something here, it shows up for admins.")
                        else -> for (report in all) key(report.id) { ReportCard(report, report.id in settling, { doors.talk(club.id, it) }, { doors.meeting(club.id, it) }, { does { reports.hide(report) } }) { does { reports.settle(report, it) } } }
                    }
                }
            }
        }
    }
    problem?.let { Problem(it) { problem = null } }
}

@Composable
private fun ReportCard(report: ClubReport, busy: Boolean, talk: (clubBookId: String) -> Unit, meeting: (id: String) -> Unit, hide: () -> Unit, settle: (ReportStatus) -> Unit) = GlassPanel(Modifier.fillMaxWidth(), padding = 16.dp) {
    val open = report.status == ReportStatus.Open
    Column(verticalArrangement = Arrangement.spacedBy(10.dp)) {
        Beside(Modifier.fillMaxWidth()) {
            ClubTag(report.reason, strong = open, lines = 3)
            Text(report.status.label, color = Theme.colors.inkMuted, style = Theme.footnote)
        }
        Text("${report.reporter ?: "Someone"} reported a ${report.kind} · ${Days.shortDay(Days.dayKey(report.at, ZoneId.systemDefault().id))}", Modifier.semantics { heading() }, color = Theme.colors.inkMuted, style = Theme.footnote)
        report.details?.let { Text("“$it”", color = Theme.colors.inkMuted, style = Theme.footnote.copy(fontStyle = FontStyle.Italic)) }
        val what = report.what
        if (what != null) Said(what) else if (report.isComment) Text("The comment is past where you've read, or was deleted.", color = Theme.colors.inkMuted, style = Theme.footnote)
        what?.clubBookId?.let { SmallPill("Open discussion", { talk(it) }, says = "Open the discussion with the comment by ${what.author}") }
        report.meetingId?.let { SmallPill("Open meeting", { meeting(it) }, says = "Open the meeting ${report.reporter ?: "someone"} reported") }
        if (open) Settling(report, busy, hide, settle)
    }
}

/** What was reported, in its writer's words. */
@Composable
private fun Said(what: Reported) = Column(Modifier.fillMaxWidth().background(Theme.colors.surfaceSunken, RoundedCornerShape(12.dp)).padding(12.dp), verticalArrangement = Arrangement.spacedBy(4.dp)) {
    Text(what.author + if (what.gone) " · deleted since" else if (what.hidden) " · hidden" else "", style = Theme.footnote.copy(fontWeight = FontWeight.SemiBold))
    Text(what.words, style = Theme.footnote)
}

@Composable
private fun Settling(report: ClubReport, busy: Boolean, hide: () -> Unit, settle: (ReportStatus) -> Unit) {
    val name = "${report.reporter?.let(Words::possessive) ?: "the"} report of a ${report.kind}"
    if (busy) return Box(Modifier.size(48.dp).semantics { contentDescription = "Saving $name" }, contentAlignment = Alignment.Center) {
        CircularProgressIndicator(Modifier.size(20.dp), color = Theme.colors.accent, strokeWidth = 2.5.dp)
    }
    val what = report.what?.takeUnless { it.hidden || it.gone }
    FlowRow(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
        if (what != null) SmallPill("Hide ${report.kind}", hide, says = "Hide the ${report.kind} by ${what.author}", strong = true)
        else SmallPill("Mark handled", { settle(ReportStatus.Handled) }, says = "Mark $name as handled", strong = true)
        SmallPill("Dismiss", { settle(ReportStatus.Dismissed) }, says = "Dismiss $name")
    }
}
