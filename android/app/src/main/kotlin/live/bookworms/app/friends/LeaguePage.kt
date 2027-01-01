package live.bookworms.app.friends

import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.key
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Modifier
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import androidx.lifecycle.Lifecycle
import androidx.lifecycle.compose.LocalLifecycleOwner
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import androidx.lifecycle.repeatOnLifecycle
import java.time.Instant
import kotlinx.coroutines.coroutineScope
import kotlinx.coroutines.launch
import live.bookworms.app.clubs.ClubNameLink
import live.bookworms.app.clubs.ClubQuests
import live.bookworms.app.clubs.Part
import live.bookworms.app.clubs.QuestBars
import live.bookworms.app.clubs.YourQuestsModel
import live.bookworms.app.data.DuelWith
import live.bookworms.app.design.CardAction
import live.bookworms.app.design.Hint
import live.bookworms.app.design.Lines
import live.bookworms.app.design.Overline
import live.bookworms.app.design.PillButton
import live.bookworms.app.design.Problem
import live.bookworms.app.design.Saving
import live.bookworms.app.design.SmallPill
import live.bookworms.app.design.Theme
import live.bookworms.app.design.TitledCard
import live.bookworms.app.design.Waiting
import live.bookworms.app.design.rememberSaving
import live.bookworms.app.library.OutOfDate
import live.bookworms.app.library.Outcome
import live.bookworms.app.library.WhenSlow
import live.bookworms.app.shell.SubPage
import live.bookworms.rules.League

/** Where the league's page leads. A person goes by their username, a book and a club by their id. */
class LeagueDoors(val person: (String) -> Unit, val book: (String) -> Unit, val club: (String) -> Unit, val challenge: () -> Unit)

/** The weekly league, your duels and what your clubs read toward (LeagueView on the iPhone). It [opens with last week] from Home's card. */
@Composable
fun LeaguePage(league: LeagueStore, quests: YourQuestsModel, friends: FriendStore, me: String, doors: LeagueDoors, opensWithLast: Boolean, now: () -> Instant, back: () -> Unit) {
    val known by league.known.collectAsStateWithLifecycle()
    val lists by friends.lists.collectAsStateWithLifecycle()
    val clubs by quests.quests.collectAsStateWithLifecycle()
    var last by rememberSaveable { mutableStateOf(opensWithLast) }
    val saving = rememberSaving("league")
    val life = LocalLifecycleOwner.current
    suspend fun load(force: Boolean = false) = coroutineScope {
        launch { friends.load(force) }
        launch { quests.load() }
        league.load(force)
        if (last) league.loadLast(force)
    }
    LaunchedEffect(league, last, life) { life.repeatOnLifecycle(Lifecycle.State.RESUMED) { load() } }
    SubPage(back, "League and duels", width = 720.dp, again = { load(force = true) }) {
        Hint("Friendly competition, scored in pages read, so paper, ebooks and audiobooks all count the same.")
        LeagueCard(known, last, me, doors, saving, { last = it }, again = { load(force = true) }) { joined -> saving.run { league.join(joined) } }
        DuelsCard(known, me, lists, now(), doors, DuelMoves(saving.busy, { id, accept -> saving.run { league.answer(id, accept) } }) { id -> saving.run { league.cancel(id) } }) { league.load(force = true) }
        if (clubs.isNotEmpty()) QuestsCard(clubs, doors)
    }
    (saving.answer as? Outcome.Failed)?.let { Problem(it.words) { saving.told() } }
}

@Composable
private fun LeagueCard(known: KnownLeague, last: Boolean, me: String, doors: LeagueDoors, saving: Saving, turnTo: (last: Boolean) -> Unit, again: suspend () -> Unit, join: (Boolean) -> Unit) {
    val joined = known.joined == true
    // Who leaves comes back to this week.
    LaunchedEffect(known.joined) { if (known.joined == false) turnTo(false) }
    val places = if (last) known.last else known.places
    val (old, what) = if (last) known.lastOld to "last week" else known.old to "the league"
    Part(if (joined && last) "Last week" else "This week's league", places?.firstOrNull()?.let { League.weekLabel(it.row.weekStart) }, if (joined) ({ CardAction(if (last) "This week" else "Last week") { turnTo(!last) } }) else null) {
        Column(verticalArrangement = Arrangement.spacedBy(16.dp)) {
            when {
                known.joined == false -> {
                    known.old?.let { OutOfDate(it, what = "league", whose = "the") }
                    Text("A weekly league with your friends", style = Theme.callout.copy(fontWeight = FontWeight.SemiBold))
                    Hint("Join to see how your week compares with friends who have joined too. They see your pages, days read and finishes for the week, and nothing else.")
                    PillButton("Join the league", { join(true) }, working = saving.busy)
                }
                places == null -> if (old == null) WhenSlow { Waiting("Loading $what") } else NotLoaded(old, what, again)
                else -> {
                    old?.let { OutOfDate(it, what = if (last) "week" else "league", whose = if (last) "last" else "the") }
                    if (last) Podium(places, me, doors.person)
                    LeagueBoardView(places, me, doors.person)
                    if (places.size <= 1) Hint("Just you so far. Friends join from this page or from Settings, and show up here as soon as they do.")
                    Text(League.RULES, color = Theme.colors.inkMuted, style = Theme.footnote)
                    SmallPill("Leave the league", { join(false) }, enabled = !saving.busy)
                }
            }
        }
    }
}

@Composable
private fun DuelsCard(known: KnownLeague, me: String, lists: FriendLists?, now: Instant, doors: LeagueDoors, moves: DuelMoves, again: suspend () -> Unit) {
    val friends = lists?.friends.orEmpty().isNotEmpty()
    TitledCard("Duels", end = if (friends) ({ CardAction("Challenge a friend", onClick = doors.challenge) }) else null) {
        val duels = known.duels
        if (duels == null) return@TitledCard if (known.duelsOld == null) WhenSlow { Waiting("Loading your duels") } else NotLoaded(known.duelsOld, "your duels", again)
        known.duelsOld?.let { OutOfDate(it, what = "duels") }
        if (duels.isEmpty()) {
            Text("No duels yet", style = Theme.callout.copy(fontWeight = FontWeight.SemiBold))
            Hint(if (lists != null && !friends) "Add a friend first, then you can challenge them here." else "Challenge a friend to a week of reading, or race them through a book.")
            if (friends) PillButton("Challenge a friend", doors.challenge)
        }
        Duels("Invitations", known.invitations(me), me, now, doors, moves)
        Duels("Running", known.running(me), me, now, doors, moves)
        Duels("Recent results", known.results, me, now, doors, moves)
    }
}

@Composable
private fun Duels(title: String, duels: List<DuelWith>, me: String, now: Instant, doors: LeagueDoors, moves: DuelMoves) {
    if (duels.isEmpty()) return
    Column {
        Column(Modifier.semantics(mergeDescendants = true) { heading() }) { Overline(title) }
        Lines(duels, { it.duel.id }) { DuelCard(it, me, now, doors, moves) }
    }
}

@Composable
private fun QuestsCard(clubs: List<ClubQuests>, doors: LeagueDoors) = TitledCard("Your clubs' quests") {
    for ((club, quests) in clubs) key(club.id) {
        Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
            ClubNameLink(club.name) { doors.club(club.id) }
            QuestBars(quests, heading = false)
        }
    }
}
