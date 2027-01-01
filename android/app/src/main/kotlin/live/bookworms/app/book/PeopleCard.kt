package live.bookworms.app.book

import androidx.compose.animation.animateContentSize
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.FlowRow
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.key
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.clearAndSetSemantics
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.SpanStyle
import androidx.compose.ui.text.buildAnnotatedString
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.withStyle
import androidx.compose.ui.unit.dp
import java.time.Instant
import kotlinx.coroutines.flow.StateFlow
import live.bookworms.app.R
import live.bookworms.app.clubs.ClubDoors
import live.bookworms.app.clubs.ClubStore
import live.bookworms.app.data.Me
import live.bookworms.app.data.ReviewCard
import live.bookworms.app.design.Avatar
import live.bookworms.app.design.Beside
import live.bookworms.app.design.Chevron
import live.bookworms.app.design.Fold
import live.bookworms.app.design.RowDivider
import live.bookworms.app.design.SmallPill
import live.bookworms.app.design.Stars
import live.bookworms.app.design.TextButton
import live.bookworms.app.design.Theme
import live.bookworms.app.design.TitledCard
import live.bookworms.app.design.Waiting
import live.bookworms.app.design.reaching
import live.bookworms.app.design.seen
import live.bookworms.app.friends.ActivityStore
import live.bookworms.app.friends.BuddyStore
import live.bookworms.app.friends.FriendStore
import live.bookworms.app.friends.LendingHere
import live.bookworms.app.friends.NotesStore
import live.bookworms.app.friends.PeopleDoors
import live.bookworms.app.friends.ReviewMoves
import live.bookworms.app.friends.ReviewWords
import live.bookworms.app.friends.SharedBook
import live.bookworms.rules.BookPeople
import live.bookworms.rules.Words

/** What a book's page needs to know of others: what you say to them, who they are to you, where they lead, whether swear words are [covers]ed, your [clubs], and [you]. What you sent each other is in [notes], what you read together in [buddies], the paper books that go around in [lending], and [share] sends a book. */
class BookCrowd(val activity: ActivityStore, val friends: FriendStore, val doors: PeopleDoors, val covers: Boolean, val clubs: ClubStore, val clubDoors: ClubDoors, val you: StateFlow<Me?>, val notes: NotesStore, val buddies: BuddyStore, val lending: LendingHere, val share: (SharedBook) -> Unit, val now: () -> Instant = Instant::now)

/** What a tap on the card does, besides what a review does by itself. */
internal class PeopleActs(val turnTimes: () -> Unit, val report: (userId: String) -> Unit, val share: () -> Unit, val recommend: () -> Unit)

/**
 * Your clubs that have the book, and who of your friends and clubmates has it, what they thought and how fast they read it. One
 * review is in view and everybody else is a line, so the card is short however many have it. [rows]
 * is null until it's known. [times]: where Finish times stand, for the way there from above.
 */
@Composable
internal fun PeopleCard(rows: PeopleRows?, moves: ReviewMoves, timesOpen: Boolean, acts: PeopleActs, ways: ClubWays, modifier: Modifier = Modifier, times: Modifier = Modifier) = TitledCard("With your people", modifier) {
    if (rows == null) return@TitledCard Waiting("Looking for your people")
    if (rows.isEmpty) return@TitledCard Nobody(acts)
    var all by rememberSaveable { mutableStateOf(false) }
    val parts = buildList<@Composable () -> Unit> {
        for (club in rows.clubs) add { key(club.clubBookId) { ClubOnIt(club, moves.me, ways) } }
        rows.mine?.let { add { Yours(it, moves) } }
        if (rows.shown.isNotEmpty()) add { Everybody(rows.shown, moves, acts.report) }
        if (rows.folded.isNotEmpty()) add {
            Column(Modifier.fillMaxWidth().animateContentSize()) {
                Others(rows.folded, all) { all = !all }
                if (all) Everybody(rows.folded, moves, acts.report)
            }
        }
        if (rows.times.isNotEmpty()) add { FinishTimesFold(rows.times, moves.me, timesOpen, acts.turnTimes, moves.doors, times) }
    }
    Column {
        parts.forEachIndexed { i, part ->
            if (i > 0) RowDivider()
            part()
        }
    }
}

@Composable
private fun Nobody(acts: PeopleActs) = Beside(Modifier.fillMaxWidth()) {
    Text("None of your friends or clubs have this one yet.", color = Theme.colors.inkMuted, style = Theme.footnote)
    FlowRow(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
        SmallPill("Recommend", acts.recommend, icon = R.drawable.send)
        SmallPill("Share it", acts.share, icon = R.drawable.share)
    }
}

@Composable
private fun Everybody(rows: List<PeopleRows.Row>, moves: ReviewMoves, report: (String) -> Unit) = Column {
    rows.forEachIndexed { i, row ->
        if (i > 0) RowDivider()
        key(row.person.id) { Reader(row, moves) { report(row.person.id) } }
    }
}

/** Your own stars, with what others gave it. Your words are further up, so they aren't here again. */
@Composable
private fun Yours(card: ReviewCard, moves: ReviewMoves) = Row(Modifier.fillMaxWidth().padding(vertical = 12.dp), horizontalArrangement = Arrangement.spacedBy(12.dp)) {
    Avatar(card.user.avatarUrl, card.user.displayName, Modifier.size(PHOTO))
    Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(8.dp)) {
        Beside(Modifier.fillMaxWidth(), under = 4.dp) {
            Text("Your ${card.part.key}", style = Theme.callout.copy(fontWeight = FontWeight.SemiBold))
            card.rating?.let { Given(it) }
        }
        ReviewWords(card, moves, shown = false, {}, words = false)
    }
}

private val PHOTO = 36.dp

@Composable
private fun Given(rating: Int) = Stars(rating, Modifier.semantics { contentDescription = Words.formatStars(rating) }, size = 14.dp)

/** Where they are, their stars, and what they wrote if they did. */
@Composable
private fun Reader(row: PeopleRows.Row, moves: ReviewMoves, report: () -> Unit) = Row(Modifier.fillMaxWidth().padding(vertical = 12.dp), horizontalArrangement = Arrangement.spacedBy(12.dp)) {
    val colors = Theme.colors
    val open = { moves.doors.person(row.person.username) }
    // Asked to see it all the same, past your own spoiler shield.
    var shown by rememberSaveable { mutableStateOf(false) }
    // The name beside it leads there too, so TalkBack needn't hear it twice.
    Box(Modifier.clearAndSetSemantics {}) { Avatar(row.person.avatarUrl, row.person.displayName, Modifier.size(PHOTO).clip(CircleShape).clickable(onClick = open)) }
    Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(8.dp)) {
        Column {
            Beside(Modifier.fillMaxWidth(), under = 4.dp) {
                Box(Modifier.reaching().clip(RoundedCornerShape(8.dp)).clickable(onClickLabel = "Open their page", role = Role.Button, onClick = open).heightIn(min = 48.dp), contentAlignment = Alignment.CenterStart) {
                    Text(buildAnnotatedString {
                        withStyle(SpanStyle(fontWeight = FontWeight.SemiBold)) { append(row.person.displayName) }
                        append(" ${row.line}")
                    }, Modifier.seen(), style = Theme.callout)
                }
                row.rating?.let { Given(it) }
            }
            if (row.didntFinish) Text("Didn't finish", color = colors.inkMuted, style = Theme.footnote.copy(fontWeight = FontWeight.Medium))
            row.note?.let { Text(it, color = colors.inkMuted, style = Theme.footnote) }
        }
        row.card?.let { card ->
            ReviewWords(card, moves, shown, { shown = true })
            if (card.words != null) TextButton("Report review", report, Modifier.reaching(), style = Theme.footnote)
        }
    }
}

/** "Ana, Priya and Leo are reading it", with their faces: opens where each of them is. */
@Composable
private fun Others(rows: List<PeopleRows.Row>, open: Boolean, turn: () -> Unit) {
    val line = BookPeople.fold(rows.map { it.person.displayName to it.status }).orEmpty()
    Fold(open, turn, says = line) {
        Row(Modifier.fillMaxWidth().padding(vertical = 8.dp), horizontalArrangement = Arrangement.spacedBy(10.dp), verticalAlignment = Alignment.CenterVertically) {
            Row(horizontalArrangement = Arrangement.spacedBy((-6).dp)) { for (row in rows.take(FACES)) Avatar(row.person.avatarUrl, row.person.displayName, Modifier.size(26.dp)) }
            Text(line, Modifier.weight(1f), color = Theme.colors.inkMuted, style = Theme.callout)
            Chevron(open)
        }
    }
}

private const val FACES = 3
