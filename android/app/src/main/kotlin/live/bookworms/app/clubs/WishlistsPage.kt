package live.bookworms.app.clubs

import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.key
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.lifecycle.Lifecycle
import androidx.lifecycle.compose.LocalLifecycleOwner
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import androidx.lifecycle.repeatOnLifecycle
import androidx.compose.ui.unit.dp
import live.bookworms.app.R
import live.bookworms.app.data.Club
import live.bookworms.app.data.MyShelf
import live.bookworms.app.data.ShelfRow
import live.bookworms.app.design.Beside
import live.bookworms.app.design.Choice
import live.bookworms.app.design.ChoiceMenu
import live.bookworms.app.design.EmptyNote
import live.bookworms.app.design.Hint
import live.bookworms.app.design.Problem
import live.bookworms.app.design.RowDivider
import live.bookworms.app.design.SmallPill
import live.bookworms.app.design.TitledCard
import live.bookworms.app.design.Waiting
import live.bookworms.app.design.rememberSaving
import live.bookworms.app.discover.OnTheirWay
import live.bookworms.app.discover.SmallPrint
import live.bookworms.app.discover.SuggestedRow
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
import live.bookworms.rules.Words

/**
 * A club's wishlists (ClubWishlistsView on the iPhone): its members bring a list, the books on more
 * than one come first, and then what the others want to read. Until you've brought one, that's the first thing to do here.
 */
@Composable
fun WishlistsPage(model: WishlistsModel, club: ClubModel, doors: ClubDoors, suggested: SuggestionDoors, back: () -> Unit) {
    val about by club.page.collectAsStateWithLifecycle()
    val known by model.page.collectAsStateWithLifecycle()
    val words by model.words.collectAsStateWithLifecycle()
    val books by model.shelf.books.collectAsStateWithLifecycle()
    val shelves by model.mine.all.collectAsStateWithLifecycle()
    val life = LocalLifecycleOwner.current
    LaunchedEffect(model, life) { life.repeatOnLifecycle(Lifecycle.State.RESUMED) { model.load() } }
    val saving = rememberSaving("wishlists")
    InItsColor(about.club) {
        WithYourCopies(books) {
            WithMoves(model.others, suggested) { moves ->
                SubPage(back, "Club wishlists", width = 720.dp, glow = clubLight(about.club), again = {
                    model.shelf.load(force = true)
                    model.load(anew = true)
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
                    InCommon(known, its, lists.size, doors.book)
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

/** The books on two lists or more, the most wanted first. */
@Composable
private fun InCommon(known: KnownWishlists, club: Club, lists: Int, open: (bookId: String) -> Unit) {
    val wishes = known.wishes
    TitledCard("Wanted by more than one of you", end = wishes?.takeIf { it.isNotEmpty() }?.let { { SmallPrint(Words.counted(it.size, "book")) } }) {
        when {
            wishes == null -> Hint(if (known.old == null) "Looking for books you share…" else "Couldn't load the books you share. Pull down to try again.")
            wishes.isNotEmpty() -> Column {
                wishes.forEachIndexed { at, wish ->
                    key(wish.key) {
                        if (at > 0) RowDivider()
                        WishedBook(wish, club, lists, place = at + 1, open = open)
                    }
                }
            }
            lists < 2 -> Hint("Once two or more of you bring a list, the books you have in common show up here.")
            known.yours != null -> Hint("No book is on two lists yet. Tap + on one below and it moves up here.")
            else -> Hint("No book is on two lists yet. Bring yours to see what you share.")
        }
    }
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
