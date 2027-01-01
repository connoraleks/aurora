package live.bookworms.app.clubs

import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.key
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.unit.dp
import androidx.lifecycle.Lifecycle
import androidx.lifecycle.compose.LocalLifecycleOwner
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import androidx.lifecycle.repeatOnLifecycle
import kotlinx.coroutines.coroutineScope
import kotlinx.coroutines.launch
import live.bookworms.app.R
import live.bookworms.app.data.Club
import live.bookworms.app.data.MyShelf
import live.bookworms.app.data.OpenRound
import live.bookworms.app.data.ShelfRow
import live.bookworms.app.design.Beside
import live.bookworms.app.design.CardAction
import live.bookworms.app.design.Choice
import live.bookworms.app.design.ChoiceMenu
import live.bookworms.app.design.EmptyNote
import live.bookworms.app.design.Hint
import live.bookworms.app.design.Problem
import live.bookworms.app.design.RowDivider
import live.bookworms.app.design.Saving
import live.bookworms.app.design.SmallPill
import live.bookworms.app.design.Theme
import live.bookworms.app.design.TitledCard
import live.bookworms.app.design.Waiting
import live.bookworms.app.design.reaching
import live.bookworms.app.design.rememberSaving
import live.bookworms.app.discover.OnTheirWay
import live.bookworms.app.discover.SmallPrint
import live.bookworms.app.discover.SuggestedRow
import live.bookworms.app.discover.Suggesting
import live.bookworms.app.discover.SuggestionDoors
import live.bookworms.app.discover.SuggestionMoves
import live.bookworms.app.discover.WithMoves
import live.bookworms.app.friends.NotLoaded
import live.bookworms.app.friends.PersonRow
import live.bookworms.app.library.OutOfDate
import live.bookworms.app.library.Outcome
import live.bookworms.app.library.WhenSlow
import live.bookworms.app.library.upNext
import live.bookworms.app.shell.SubPage
import live.bookworms.rules.VoteStatus
import live.bookworms.rules.Words

/**
 * A club's wishlists (ClubWishlistsView on the iPhone): its members bring a list, the books on more
 * than one come first, each to put to its vote, and then what the others want to read. Until you've brought one, that's the first thing to do here.
 */
@Composable
fun WishlistsPage(model: WishlistsModel, club: ClubModel, vote: VoteModel, doors: ClubDoors, suggested: SuggestionDoors, back: () -> Unit) {
    val about by club.page.collectAsStateWithLifecycle()
    val known by model.page.collectAsStateWithLifecycle()
    val words by model.words.collectAsStateWithLifecycle()
    val books by model.shelf.books.collectAsStateWithLifecycle()
    val shelves by model.mine.all.collectAsStateWithLifecycle()
    val votes by vote.page.collectAsStateWithLifecycle()
    val life = LocalLifecycleOwner.current
    LaunchedEffect(model, vote, life) {
        life.repeatOnLifecycle(Lifecycle.State.RESUMED) {
            launch { vote.look() }
            model.load()
        }
    }
    val round = votes.open?.round
    val taking = round?.takeIf { it.status == VoteStatus.Nominating }?.let { open -> about.club?.let { OpenRound(open.id, it.id, it.name, open.title) } }
    val saving = rememberSaving("wishlists")
    InItsColor(about.club) {
        WithYourCopies(books) {
            WithMoves(model.others, suggested, Suggesting(listOfNotNull(taking)) { item, into -> model.suggest(item, into).also { if (it == Outcome.Saved) vote.look() } }) { moves ->
                SubPage(back, "Club wishlists", width = 720.dp, glow = clubLight(about.club), again = {
                    coroutineScope {
                        launch { vote.look() }
                        model.shelf.load(force = true)
                        model.load(anew = true)
                    }
                }) {
                    val its = about.club ?: return@SubPage NoClub(about, club::again)
                    Hint("Bring a list, find the books you share, and see what everyone else wants to read.")
                    val lists = known.lists ?: return@SubPage if (known.old != null) NotLoaded(known.old, "the wishlists") { model.load() } else WhenSlow { Waiting("Loading the wishlists") }
                    // A card that has nothing yet says so itself.
                    if (known.wishes != null) known.old?.let { OutOfDate(it, what = "wishlists", whose = "these") }
                    val yours = @Composable {
                        YourList(known, words.privacy, books, shelves, saving.busy, bring = { saving.run { model.bring(it) } }, stop = { saving.run { model.stop() } })
                    }
                    if (known.yours == null) yours()
                    InCommon(known, votes, its, lists.size, saving, vote, doors)
                    OthersWant(moves, lists.any { it != known.yours }, words.note) { model.others.load() }
                    if (known.yours != null) yours()
                    WhosIn(its, lists.size, lists.mapTo(HashSet()) { it.userId }, doors.person)
                }
            }
        }
    }
    (saving.answer as? Outcome.Failed)?.let { Problem(it.words) { saving.told() } }
}

/** Which list you bring, what the club sees of it, and another instead. */
@Composable
private fun YourList(known: KnownWishlists, privacy: String?, books: List<ShelfRow>?, shelves: List<MyShelf>?, busy: Boolean, bring: (shelfId: String?) -> Unit, stop: () -> Unit) = TitledCard("Your wishlist") {
    val yours = known.yours
    var picking by remember { mutableStateOf(false) }
    val name = yours?.let { if (it.collectionId == null) "Want to read" else shelves?.find { shelf -> shelf.id == it.collectionId }?.name ?: "a shelf" }
    Hint(listOfNotNull(if (name == null) "Pick a list to bring." else "You're bringing $name.", privacy).joinToString(" "))
    val unread = remember(books) { books?.filter { it.status != "finished" }?.mapTo(HashSet()) { it.id } }
    fun List<String>.left() = unread?.let { here -> " (${count { it in here }})" }.orEmpty()
    val choices = listOf(Choice("Want to read${books?.let { " (${it.upNext().size})" }.orEmpty()}", picked = yours != null && yours.collectionId == null) { bring(null) }) +
        (shelves?.map { shelf -> Choice("${shelf.name}${shelf.books.left()}", picked = yours != null && yours.collectionId == shelf.id) { bring(shelf.id) } } ?: listOf(Choice("Your shelves", note = "They couldn't be loaded.", enabled = false)))
    Beside {
        Box {
            SmallPill(if (yours == null) "Bring my wishlist" else "Switch list", { picking = true }, after = R.drawable.down, enabled = !busy, strong = yours == null)
            ChoiceMenu(picking, { picking = false }, choices)
        }
        if (yours != null) SmallPill("Stop bringing it", stop, enabled = !busy)
    }
}

/** The books on two lists or more, the most wanted first. While the club takes nominations each can go into its [votes], and who runs it puts the top of them there at once. */
@Composable
private fun InCommon(known: KnownWishlists, votes: KnownVote, club: Club, lists: Int, saving: Saving, vote: VoteModel, doors: ClubDoors) {
    val round = votes.open?.round
    val inIt = votes.open?.nominations.orEmpty().mapTo(HashSet()) { it.book.id }
    val wishes = known.wishes?.map { if (it.book.id in inIt) it.copy(nominated = true) else it }
    val takes = round?.status == VoteStatus.Nominating
    TitledCard("Wanted by more than one of you", end = wishes?.takeIf { it.isNotEmpty() }?.let { { SmallPrint(Words.counted(it.size, "book")) } }) {
        when {
            wishes == null -> Hint(if (known.old == null) "Looking for books you share…" else "Couldn't load the books you share. Pull down to try again.")
            wishes.isNotEmpty() -> Column {
                if (club.role.isAdmin && votes.known && (round == null || takes) && wishes.any { !it.inClub && !it.nominated }) {
                    TheTop(starts = round == null, saving.busy) { count -> saving.run { vote.nominateTop(count).also { if (it == Outcome.Saved) vote.notes.show("Added to the vote.") } } }
                    RowDivider()
                }
                wishes.forEachIndexed { at, wish ->
                    key(wish.key) {
                        if (at > 0) RowDivider()
                        val put = round?.takeIf { takes && !wish.inClub && !wish.nominated }
                        Ending(put?.let { { SmallPill("Nominate", { saving.run { vote.nominate(it.id, wish) } }, says = "Nominate ${wish.book.title}", enabled = !saving.busy) } }) {
                            WishedBook(wish, club, lists, it, place = at + 1, open = doors.book)
                        }
                    }
                }
            }
            lists < 2 -> Hint("Once two or more of you bring a list, the books you have in common show up here.")
            known.yours != null -> Hint("No book is on two lists yet. Tap + on one below and it moves up here.")
            else -> Hint("No book is on two lists yet. Bring yours to see what you share.")
        }
        if (round != null) CardAction(if (takes) "${round.title}: see nominations" else "Voting is open: rank the books", Modifier.reaching()) { doors.vote(club.id) }
    }
}

/** The most wanted ones into the vote, or into a new one. */
@Composable
private fun TheTop(starts: Boolean, busy: Boolean, put: (count: Int) -> Unit) = Beside(Modifier.fillMaxWidth().padding(bottom = 14.dp)) {
    var count by rememberSaveable { mutableIntStateOf(5) }
    var picking by remember { mutableStateOf(false) }
    Row(horizontalArrangement = Arrangement.spacedBy(10.dp), verticalAlignment = Alignment.CenterVertically) {
        Text(if (starts) "Start a vote with the top" else "Add the top", Modifier.weight(1f, fill = false), color = Theme.colors.inkMuted, style = Theme.footnote)
        Box {
            SmallPill("$count", { picking = true }, after = R.drawable.down, says = "How many books: $count", enabled = !busy)
            ChoiceMenu(picking, { picking = false }, listOf(3, 5, 8, 10).map { Choice("$it", picked = it == count) { count = it } })
        }
    }
    SmallPill(if (starts) "Start the vote" else "Add", { put(count) }, enabled = !busy, strong = true)
}

/** What suits you from their lists, then each list. [any]: somebody else brought one. */
@Composable
private fun OthersWant(moves: SuggestionMoves, any: Boolean, note: String?, again: () -> Unit) {
    val rows = moves.now.rows
    when {
        rows != null -> for (row in rows) key(row.key) { SuggestedRow(row, moves) }
        moves.now.failed -> EmptyNote("Couldn't load what the others want to read") { SmallPill("Try again", again) }
        any -> OnTheirWay("Finding books you might like…")
    }
    if (rows != null && note != null) SmallPrint(note)
}

@Composable
private fun WhosIn(club: Club, lists: Int, who: Set<String>, open: (username: String) -> Unit) = TitledCard("Who's in", end = { SmallPrint("$lists of ${club.members.size}") }) {
    if (lists == 0) return@TitledCard Hint("Nobody has brought a list yet.")
    Column { for (one in club.members) if (one.userId in who) one.person?.let { person -> key(one.userId) { PersonRow(person, { open(person.username) }) } } }
}
