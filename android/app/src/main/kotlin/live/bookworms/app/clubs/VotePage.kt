package live.bookworms.app.clubs

import androidx.compose.foundation.ScrollState
import androidx.compose.foundation.border
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.offset
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.selection.toggleable
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.material3.Icon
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
import androidx.compose.ui.draw.alpha
import androidx.compose.ui.draw.clip
import androidx.compose.ui.res.painterResource
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.clearAndSetSemantics
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.role
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import java.time.Instant
import java.time.ZoneId
import kotlin.math.round
import kotlinx.coroutines.coroutineScope
import kotlinx.coroutines.launch
import live.bookworms.app.R
import live.bookworms.app.data.Club
import live.bookworms.app.data.ClubMember
import live.bookworms.app.data.Nomination
import live.bookworms.app.data.RoundDetail
import live.bookworms.app.data.Wish
import live.bookworms.app.data.wishes
import live.bookworms.app.design.Avatar
import live.bookworms.app.design.CardAction
import live.bookworms.app.design.Choice
import live.bookworms.app.design.Hint
import live.bookworms.app.design.Lines
import live.bookworms.app.design.MenuButton
import live.bookworms.app.design.PillButton
import live.bookworms.app.design.Problem
import live.bookworms.app.design.Question
import live.bookworms.app.design.RowDivider
import live.bookworms.app.design.Say
import live.bookworms.app.design.SmallPill
import live.bookworms.app.design.Theme
import live.bookworms.app.design.TitledCard
import live.bookworms.app.design.Waiting
import live.bookworms.app.design.reaching
import live.bookworms.app.design.rememberSaving
import live.bookworms.app.design.seen
import live.bookworms.app.discover.SmallPrint
import live.bookworms.app.friends.NotLoaded
import live.bookworms.app.library.OutOfDate
import live.bookworms.app.library.Outcome
import live.bookworms.app.library.Pickers
import live.bookworms.app.library.ShelfModel
import live.bookworms.app.library.WhenSlow
import live.bookworms.app.push.PushAskCard
import live.bookworms.app.share.PictureStudio
import live.bookworms.app.shell.SubPage
import live.bookworms.rules.BookVote
import live.bookworms.rules.Days
import live.bookworms.rules.PushAsk
import live.bookworms.rules.PutForward
import live.bookworms.rules.VoteMember
import live.bookworms.rules.VoteStatus
import live.bookworms.rules.Words

/** What's asked before the round moves on. */
private enum class RoundAsks { Open, Close, Back, Cancel }

/** What the page does about the open round. [busy] while one of it is on its way. */
private class RoundMoves(val busy: Boolean, val ask: (RoundAsks) -> Unit, val nominate: () -> Unit, val withdraw: (Nomination) -> Unit, val remove: (Nomination) -> Unit)

private fun ClubMember.voter() = VoteMember(userId, name, role.isAdmin)
private fun RoundDetail.puts() = nominations.map { PutForward(it.byId, it.club) }


/**
 * How a club picks its next book (VoteView on the iPhone): everybody nominates, ranks, and the count
 * decides. Who runs the club opens and closes each step, and starts it with the books on your wishlists.
 */
@Composable
internal fun VotePage(model: VoteModel, club: ClubModel, showing: ShowingModel, reads: ClubReads, shelf: ShelfModel, studio: PictureStudio, me: String, doors: ClubDoors, pickers: Pickers, now: () -> Instant = Instant::now, back: () -> Unit) {
    val vote by model.page.collectAsStateWithLifecycle()
    val scroll = rememberScrollState()
    val saving = rememberSaving("vote")
    var removing by rememberSaveable { mutableStateOf<String?>(null) }
    /** The round a book is being found for. */
    var nominating by rememberSaveable { mutableStateOf<String?>(null) }
    var starting by rememberSaveable { mutableStateOf(false) }
    /** The books to start one with, once somebody changed what's ticked. */
    var ticked by rememberSaveable { mutableStateOf<Set<String>?>(null) }
    val open = vote.open
    /** About the round as it is now: another step, or another round, is another question. */
    var asks by rememberSaveable(open?.round?.id, open?.round?.status) { mutableStateOf<RoundAsks?>(null) }
    LaunchedEffect(open?.round?.id) { if (open != null) ticked = null }
    val adding = rememberSaving("start the club's book")
    val own = bookMoves(doors, adding)
    val zone = ZoneId.systemDefault()
    val startWith = (ticked ?: vote.wishes.filter { it.wantedBy.size > 1 }.mapTo(LinkedHashSet()) { it.book.id }).let { on -> vote.wishes.map { it.book.id }.filter { it in on } }
    val ask: suspend () -> Unit = {
        coroutineScope {
            launch { showing.load() }
            model.load()
        }
    }
    InTheClub(club, shelf, me, ask) { at ->
        val its = at.known.club
        val share = sharing(showing, its?.name, onVote = true, open?.nominations?.isNotEmpty(), studio)
        SubPage(back, "Pick the next book", width = 720.dp, scroll = scroll, glow = at.light, again = ask) {
            if (its == null) return@SubPage NoClub(at.known, club::again)
            Hint("Nominate, rank, and let the count decide.")
            if (!vote.known) return@SubPage if (vote.old != null) NotLoaded(vote.old, "the vote") { model.load() } else WhenSlow { Waiting("Loading the vote") }
            vote.old?.let { OutOfDate(it, what = "vote", whose = "this") }
            // What won is news for a week and until it's started, unless the next round is open already.
            val won = vote.last?.takeIf { open == null }?.let { last -> last.chosen?.let { WonBook(last, it, its, at, now().atZone(zone).toLocalDate().toString(), zone) } }
                ?.takeIf { BookVote.winnerIsNews(it.detail.round.closedAt?.let(Days::instant), its.placeOf(it.chosen.book.id), now()) }
            // Voting was closed from the page's end.
            Turned(won != null, scroll) {}
            if (won != null) key(won.detail.round.id) { NewWinner(won, doors, own, saving.busy) { book, day -> saving.run { reads.start(book, its.current?.id, day) } } }
            if (open == null) NoRound(vote, its, me, startWith, doors, { starting = true }) { id -> ticked = startWith.toSet().let { if (id in it) it - id else it + id } }
            else key(open.round.id) {
                OpenRound(open, vote, its, me, doors, model, scroll, share, { saving.run { model.cast(vote.order) } }, RoundMoves(saving.busy, { asks = it }, { nominating = open.round.id }, { one -> saving.run { model.withdraw(one.id) } }) { removing = it.id })
                PushAskCard(PushAsk.Place.Vote)
                if (open.round.status == VoteStatus.Nominating) FromWishlists(open, vote, its, me, doors, saving.busy) { wish -> saving.run { model.nominate(open.round.id, wish) } }
            }
            if (won == null) vote.last?.let { LastRound(it, its, doors) }
        }
        if (its == null) return@InTheClub
        nominating?.let { NominateSheet(it, model, its, vote, pickers) { nominating = null } }
        if (starting) StartRoundSheet(model, startWith) { starting = false }
    }
    if (open != null) asks?.let { AskOfRound(it, open, vote, me, { asks = null }) { work -> saving.run { model.work() } } }
    open?.nominations?.find { it.id == removing }?.let { one ->
        Question("Remove ${one.book.title}?", "Remove", { saving.run { model.withdraw(one.id) } }, if (one.club) "It's here from the club's wishlists." else "${one.by?.displayName ?: "Another member"} nominated it.") { removing = null }
    }
    for (one in listOf(saving, adding)) (one.answer as? Outcome.Failed)?.let { Problem(it.words) { one.told() } }
}

/** What each of them is about to do. Only what can't be undone is red. */
@Composable
private fun AskOfRound(asks: RoundAsks, open: RoundDetail, vote: KnownVote, me: String, close: () -> Unit, run: (suspend VoteModel.() -> Outcome) -> Unit) = when (asks) {
    RoundAsks.Open -> BookVote.openVotingQuestion(vote.here.map { it.voter() }, open.puts(), me).let { Question(it.question, "Open voting", { run { advance(open.round) } }, it.detail, danger = false, close = close) }
    RoundAsks.Close -> Question("Close voting and pick the winner?", "Close voting", { run { advance(open.round) } }, "${BookVote.votedLine(open.votesIn, vote.everyone)} Nobody can vote after this, and the winner becomes one of the club's books.", danger = false, close = close)
    RoundAsks.Back -> Question(BookVote.BACK_QUESTION, "Go back", { run { goBack(open.round.id) } }, BookVote.backDetail(open.votesIn), danger = false, close = close)
    RoundAsks.Cancel -> Question("Cancel this round?", "Cancel round", { run { cancel(open.round.id) } }, "Its nominations and votes are deleted.", keep = "Keep it", close = close)
}

/** The step it's at, or one before it to look back at. Once it moves on, the next one shows. */
@Composable
private fun OpenRound(open: RoundDetail, vote: KnownVote, club: Club, me: String, doors: ClubDoors, model: VoteModel, scroll: ScrollState, share: (@Composable () -> Unit)?, cast: () -> Unit, moves: RoundMoves) {
    val round = open.round
    var looking by rememberSaveable(round.status) { mutableStateOf<Int?>(null) }
    val steps = @Composable { VoteSteps(round.status, looking) { looking = it } }
    /** The vote that was sent is open again, until another one is. */
    var changing by rememberSaveable(round.status, open.ballot) { mutableStateOf(false) }
    val sent = BookVote.ballotOrder(null, open.ballot, open.nominations.map { it.id })
    val isIn = sent.isNotEmpty() && !changing && !vote.unsent
    var said by remember { mutableStateOf<String?>(null) }
    Turned(isIn, scroll) { if (isIn) said = BookVote.VOTE_IN }
    val nominates = round.status == VoteStatus.Nominating
    val voters = vote.here.map { it.voter() }
    // In one box, so what only TalkBack hears takes no place of its own.
    Box {
        Say(said)
        if (looking != null) NominatedBefore(open, doors, steps) else VoteCard(round.title, if (nominates) BookVote.nominatingHelp(round.each, voters, me) else if (isIn) null else BookVote.votingHelp(vote.order.size, open.nominations.size - vote.order.size, sent.isNotEmpty()), steps, share) {
            when {
                nominates -> Nominations(open, vote, club.role.isAdmin, me, doors, moves)
                isIn -> BallotSent(open, sent, vote.everyone, club.role.isAdmin, moves.busy, doors.book) { changing = true }
                else -> Ballot(open, vote, sent.isNotEmpty(), scroll, moves.busy, doors.book, model::arrange, { said = it }, cast) {
                    model.dropOrder()
                    changing = false
                }
            }
            if (club.role.isAdmin) {
                RowDivider()
                val everyone = if (nominates) BookVote.nominators(voters, open.puts()).second.isEmpty() else open.votesIn >= vote.everyone
                RoundSteps(nominates, everyone, moves)
            }
        }
    }
}

@Composable
private fun Nominations(open: RoundDetail, vote: KnownVote, admin: Boolean, me: String, doors: ClubDoors, moves: RoundMoves) {
    if (open.nominations.isEmpty()) Column(verticalArrangement = Arrangement.spacedBy(4.dp)) {
        Text("No nominations yet", style = Theme.callout.copy(fontWeight = FontWeight.SemiBold))
        Hint("Be the first to suggest something.")
    } else Lines(open.nominations, { it.id }) { one ->
        NominationRow(one, doors, when {
            one.isOf(me) -> ({ SmallPill("Withdraw", { moves.withdraw(one) }, says = "Withdraw ${one.book.title}", enabled = !moves.busy) })
            admin -> ({ SmallPill("Remove", { moves.remove(one) }, says = "Remove ${one.book.title}", enabled = !moves.busy) })
            else -> null
        })
    }
    Turns(open, vote.here, me)
    val used = open.nominations.count { it.isOf(me) }
    Ending({ SmallPrint("$used of ${open.round.each} used") }) { modifier ->
        if (used >= open.round.each) Hint("You've used your nominations. Withdraw one to choose another.", modifier)
        else Box(modifier) { SmallPill("Nominate a book", moves.nominate, enabled = !moves.busy, strong = true) }
    }
}

private const val FACES = 6

/** Who has put a book forward, their faces lit, and who it waits on (VoteTurns on the iPhone). */
@Composable
private fun Turns(open: RoundDetail, here: List<ClubMember>, me: String) {
    val voters = here.map { it.voter() }
    val (done, waiting) = BookVote.nominators(voters, open.puts())
    val line = @Composable { modifier: Modifier -> Text(BookVote.nominatedLine(voters, open.puts(), me), modifier, color = Theme.colors.inkMuted, style = Theme.footnote) }
    val faces = @Composable {
        Row(Modifier.clearAndSetSemantics {}, horizontalArrangement = Arrangement.spacedBy(4.dp)) {
            for (one in (done + waiting).take(FACES)) Avatar(here.find { it.userId == one.id }?.person?.avatarUrl, one.name, Modifier.size(28.dp).alpha(if (one in done) 1f else 0.35f))
        }
    }
    if (Theme.largeText) Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
        faces()
        line(Modifier)
    } else Row(horizontalArrangement = Arrangement.spacedBy(12.dp), verticalAlignment = Alignment.CenterVertically) {
        faces()
        line(Modifier.weight(1f))
    }
}

/** Moves the round on, which stands out once [everyone] had a turn. What's seldom needed is behind the ⋯. */
@Composable
private fun RoundSteps(nominates: Boolean, everyone: Boolean, moves: RoundMoves) {
    var more by remember { mutableStateOf(false) }
    Row(Modifier.fillMaxWidth().reaching(), verticalAlignment = Alignment.CenterVertically) {
        Box(Modifier.weight(1f).seen()) { SmallPill(if (nominates) "Open voting" else "Close voting", { moves.ask(if (nominates) RoundAsks.Open else RoundAsks.Close) }, enabled = !moves.busy, strong = everyone) }
        MenuButton("More for this round", more, { more = it }, Modifier.offset(x = 12.dp), enabled = !moves.busy, choices = listOfNotNull(
            if (nominates) null else Choice("Back to nominations", R.drawable.back) { moves.ask(RoundAsks.Back) },
            Choice("Cancel round", R.drawable.remove, danger = true) { moves.ask(RoundAsks.Cancel) },
        ))
    }
}

/** The wishlists' books are there to choose from until voting opens. */
@Composable
private fun FromWishlists(open: RoundDetail, vote: KnownVote, club: Club, me: String, doors: ClubDoors, busy: Boolean, put: (Wish) -> Unit) {
    val can = open.nominations.count { it.isOf(me) } < open.round.each
    TitledCard(if (can && vote.wishes.isNotEmpty()) "Choose from your wishlists" else "On your wishlists") {
        if (vote.wishes.isEmpty()) Hint(if (vote.lists.isEmpty()) "When members bring a list, its books show here." else "Every book on them is already here or a club book.")
        else Wanted(vote, club, doors.book, busy, put.takeIf { can })
        ToWishlists(vote, me) { doors.wishlists(club.id) }
    }
}

@Composable
private fun ToWishlists(vote: KnownVote, me: String, open: () -> Unit) = CardAction(if (vote.lists.any { it.userId == me }) "See everyone's wishlists" else "Bring your wishlist, and its books show here", onClick = open)

/** What the club wants to read. Who runs it ticks the books to start a round [with], everybody else sees what could be next. */
@Composable
private fun NoRound(vote: KnownVote, club: Club, me: String, with: List<String>, doors: ClubDoors, start: () -> Unit, tick: (bookId: String) -> Unit) {
    val admin = club.role.isAdmin
    val none = vote.wishes.isEmpty()
    VoteCard(if (admin) "Start a round" else "No round open", when {
        admin -> if (none) "Members suggest books, then you open voting." else "Pick what to vote on, from your wishlists. Everyone can add more before voting opens."
        none -> "An admin can start the next round."
        else -> "An admin starts the next one. This is what the club wants to read so far."
    }) {
        if (!none) Lines(vote.wishes, { it.key }) { wish ->
            Row(verticalAlignment = Alignment.CenterVertically) {
                if (admin) Tick("Vote on ${wish.book.title}", wish.book.id in with) { tick(wish.book.id) }
                WishedBook(wish, club, vote.lists.size, Modifier.weight(1f), open = doors.book)
            }
        }
        if (admin) PillButton(if (with.isEmpty()) "Start a round" else "Start with ${Words.counted(with.size, "book")}", start)
        Column {
            ToWishlists(vote, me) { doors.wishlists(club.id) }
            if (admin) CardAction("Choose a book without a vote") { doors.books(club.id) }
        }
    }
}

@Composable
private fun Tick(says: String, on: Boolean, turn: () -> Unit) = Box(
    Modifier.offset(x = (-12).dp).size(48.dp).clip(CircleShape).toggleable(on, role = Role.Checkbox) { turn() }.semantics { contentDescription = says }, contentAlignment = Alignment.Center,
) {
    if (on) Icon(painterResource(R.drawable.check_circle), null, Modifier.size(26.dp), tint = Theme.colors.accent)
    else Box(Modifier.size(22.dp).border(2.dp, Theme.colors.inkMuted, CircleShape))
}
