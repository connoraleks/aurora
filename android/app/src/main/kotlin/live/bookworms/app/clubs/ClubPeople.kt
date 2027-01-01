package live.bookworms.app.clubs

import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.key
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.semantics.LiveRegionMode
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.clearAndSetSemantics
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.semantics.liveRegion
import androidx.compose.ui.semantics.role
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.lifecycle.Lifecycle
import androidx.lifecycle.compose.LocalLifecycleOwner
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import androidx.lifecycle.repeatOnLifecycle
import kotlinx.coroutines.coroutineScope
import kotlinx.coroutines.launch
import live.bookworms.app.data.Club
import live.bookworms.app.data.ClubMember
import live.bookworms.app.design.Avatar
import live.bookworms.app.design.Beside
import live.bookworms.app.design.GlassPanel
import live.bookworms.app.design.Lines
import live.bookworms.app.design.SmallPill
import live.bookworms.app.design.Theme
import live.bookworms.app.design.Waiting
import live.bookworms.app.design.board
import live.bookworms.app.library.Old
import live.bookworms.app.library.OutOfDate
import live.bookworms.app.library.WhenSlow
import live.bookworms.app.library.label
import live.bookworms.app.shell.SubPage
import live.bookworms.rules.ClubRole
import live.bookworms.rules.ClubRoom
import live.bookworms.rules.ClubWords
import live.bookworms.rules.Race
import live.bookworms.rules.Words

/** Everyone in a club, the titles they hold, and who of them read most this week (ClubPeopleView on the iPhone). */
@Composable
fun ClubPeople(model: ClubModel, me: String, doors: ClubDoors, back: () -> Unit) {
    val known by model.page.collectAsStateWithLifecycle()
    val board by model.board.collectAsStateWithLifecycle()
    val life = LocalLifecycleOwner.current
    val scope = rememberCoroutineScope()
    suspend fun load() = coroutineScope {
        launch { model.loadBoard() }
        model.load()
    }
    LaunchedEffect(model, life) { life.repeatOnLifecycle(Lifecycle.State.RESUMED) { load() } }
    SubPage(back, "People", width = 720.dp, again = { load() }) {
        val club = known.club
        if (club == null) NoClub(known) { scope.launch { load() } } else {
            known.old?.let { OutOfDate(it, what = "club", whose = "this") }
            Members(club, doors)
            known.titles?.let { SuperlativesPart(club, it, me, doors) }
            Leaderboard(club, if (known.old == null) board else board.copy(old = board.old.takeIf { board.weeks == null }), me, doors) { scope.launch { model.loadBoard() } }
        }
    }
}

/** A card with its [title] and a word [under] it, and what can be done at the [end]. */
@Composable
internal fun Part(title: String, under: String?, end: (@Composable () -> Unit)? = null, content: @Composable () -> Unit) = GlassPanel(Modifier.fillMaxWidth()) {
    Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
        val name = @Composable {
            Column {
                Text(title, Modifier.semantics { heading() }, style = Theme.display(20))
                if (under != null) Text(under, color = Theme.colors.inkMuted, style = Theme.footnote)
            }
        }
        if (end == null) name() else Beside(Modifier.fillMaxWidth()) {
            name()
            end()
        }
        content()
    }
}

/** Who they are, or since when somebody was in it who isn't there anymore. */
internal fun ClubMember.about(): String = person?.let { "@${it.username}" } ?: ClubRoom.memberLine(null, null, null, joinedAt)

@Composable
private fun Members(club: Club, doors: ClubDoors) = Part("Members", ClubWords.members(club.members.size), if (club.role.isAdmin) ({
    Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
        SmallPill("Manage", { doors.settings(club.id) })
        SmallPill("Invite", { doors.invite(club.id) })
    }
}) else null) {
    Lines(club.members, { it.userId }) { member ->
        MemberRow(member, member.about(), member.role.label, doors.person, strong = member.role == ClubRole.Owner)
    }
}

/** Only who is in the [club] now is on it. */
@Composable
private fun Leaderboard(club: Club, board: Board, me: String, doors: ClubDoors, again: () -> Unit) = Part("Leaderboard", "This week") {
    val here = remember(club) { club.members.associateBy { it.userId } }
    val weeks = board.weeks?.filter { it.userId in here }
    if (weeks != null) board.old?.let { OutOfDate(it, what = "leaderboard", whose = "this") }
    when {
        weeks == null && board.old == null -> WhenSlow { Waiting("Loading the leaderboard") }
        weeks == null -> Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
            Text(
                if (board.old == Old.Offline) "You're not connected. Connect to see the leaderboard." else "Couldn't load the leaderboard.",
                Modifier.semantics { liveRegion = LiveRegionMode.Polite }, color = Theme.colors.inkMuted, style = Theme.callout,
            )
            SmallPill("Try again", again)
        }
        weeks.isEmpty() -> Text("Nobody has logged any reading yet.", color = Theme.colors.inkMuted, style = Theme.callout)
        else -> Column {
            // Every line says for itself what its numbers are.
            if (!Theme.largeText) Numbers(Modifier.clearAndSetSemantics {}, "Reader", "Days", "Streak", "Books", Theme.footnote.copy(color = Theme.colors.inkMuted))
            weeks.forEachIndexed { index, week -> key(week.userId) { Reader(index + 1, week, here.getValue(week.userId), week.userId == me, doors.person) } }
        }
    }
}

/** Somebody's week. The whole line leads to them. */
@Composable
private fun Reader(place: Int, week: Race.Week, member: ClubMember, you: Boolean, open: (username: String) -> Unit) {
    val name = if (you) "You" else if (member.person == null) member.name else Words.firstName(member.name)
    val facts = listOf("${week.days} of 7 days", if (week.streak > 0) "${week.streak}-day streak" else "no streak", "${Words.counted(week.books, "book")} this year")
    val style = Theme.callout.copy(color = Theme.colors.ink, fontWeight = if (you) FontWeight.SemiBold else FontWeight.Normal, fontFeatureSettings = "tnum")
    val who = @Composable { room: Modifier ->
        Row(room, horizontalArrangement = Arrangement.spacedBy(8.dp), verticalAlignment = Alignment.CenterVertically) {
            Text("$place", Modifier.widthIn(min = 18.dp), color = Theme.colors.inkMuted, style = Theme.footnote.copy(fontFeatureSettings = "tnum"))
            Avatar(member.person?.avatarUrl, member.name, Modifier.size(24.dp))
            Text(name, maxLines = if (Theme.largeText) 3 else 1, overflow = TextOverflow.Ellipsis, style = style)
        }
    }
    val leads = member.person?.let { person -> Modifier.clickable(role = Role.Button) { open(person.username) } } ?: Modifier
    Box(Modifier.clip(RoundedCornerShape(12.dp)).then(leads).fillMaxWidth().heightIn(min = 48.dp), contentAlignment = Alignment.CenterStart) {
        if (Theme.largeText) Column(Modifier.padding(vertical = 6.dp), verticalArrangement = Arrangement.spacedBy(2.dp)) {
            who(Modifier)
            Text(facts.joinToString(" · "), color = Theme.colors.inkMuted, style = Theme.footnote)
        } else Box(Modifier.clearAndSetSemantics { contentDescription = "$place, $name, ${facts.joinToString()}" }) {
            Numbers(Modifier, null, "${week.days}/7", if (week.streak > 0) "🔥 ${week.streak}" else "–", "${week.books}", style, who)
        }
    }
}

/** A line of the table. The three columns are as wide as the largest number in them, so they stand under each other. */
@Composable
private fun Numbers(modifier: Modifier, title: String?, days: String, streak: String, books: String, style: TextStyle, who: (@Composable (Modifier) -> Unit)? = null) =
    Row(modifier.fillMaxWidth(), horizontalArrangement = Arrangement.spacedBy(12.dp), verticalAlignment = Alignment.CenterVertically) {
        who?.invoke(Modifier.weight(1f)) ?: Text(title.orEmpty(), Modifier.weight(1f), style = style)
        for ((words, wide) in listOf(days to 32.sp, streak to 54.sp, books to 40.sp)) Text(words, Modifier.width(with(LocalDensity.current) { wide.toDp() }), textAlign = TextAlign.End, maxLines = 1, softWrap = false, style = style)
    }
