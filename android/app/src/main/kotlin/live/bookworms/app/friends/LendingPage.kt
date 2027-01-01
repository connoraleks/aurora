package live.bookworms.app.friends

import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.lazy.grid.LazyGridScope
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import kotlinx.coroutines.coroutineScope
import kotlinx.coroutines.launch
import live.bookworms.app.R
import live.bookworms.app.clubs.WithYourCopies
import live.bookworms.app.design.Chevron
import live.bookworms.app.design.Choice
import live.bookworms.app.design.EmptyNote
import live.bookworms.app.design.EvenGrid
import live.bookworms.app.design.Hint
import live.bookworms.app.design.OpenRow
import live.bookworms.app.design.SmallPill
import live.bookworms.app.design.TextIcon
import live.bookworms.app.design.Theme
import live.bookworms.app.design.TitledCard
import live.bookworms.app.design.Waiting
import live.bookworms.app.design.reaching
import live.bookworms.app.design.seen
import live.bookworms.app.library.Held
import live.bookworms.app.library.LabeledBook
import live.bookworms.app.library.OutOfDate
import live.bookworms.app.library.SectionView
import live.bookworms.app.library.ShelfModel
import live.bookworms.app.library.ShelfName
import live.bookworms.app.library.ShelfPill
import live.bookworms.app.library.ShelfRoom
import live.bookworms.app.library.WhenSlow
import live.bookworms.app.library.labeledCovers
import live.bookworms.app.library.line
import live.bookworms.app.library.shelfRoom
import live.bookworms.app.search.Cover
import live.bookworms.app.shell.GridPage
import live.bookworms.rules.FreeToSend
import live.bookworms.rules.FriendCopy
import live.bookworms.rules.Lender
import live.bookworms.rules.Lending
import live.bookworms.rules.Words

/**
 * What your friends would lend you (LendingShelfView on the iPhone): their paper books and comics on one bookcase
 * that looks like your own, what's free to ask for first, then what's out. Under it stand books out of copyright to send to anyone.
 */
@Composable
fun LendingPage(store: LendingStore, shelf: ShelfModel, doors: PeopleDoors, today: () -> String, share: (SharedBook) -> Unit, back: () -> Unit) {
    val known by store.shelf.collectAsStateWithLifecycle()
    val mine by store.mine.collectAsStateWithLifecycle()
    val free by store.free.collectAsStateWithLifecycle()
    val books by shelf.books.collectAsStateWithLifecycle()
    /** One friend's copies only, by their id. */
    var friend by rememberSaveable { mutableStateOf<String?>(null) }
    Shown { store.loadShelf() }
    Shown { store.load() }
    Shown { store.loadFree() }
    Shown { shelf.load() }
    val room = shelfRoom(emptyMap())
    WithYourCopies(books) {
        GridPage(back, "Friends' lending shelf", again = {
            coroutineScope {
                launch { shelf.load(force = true) }
                launch { store.load(force = true) }
                launch { store.loadFree(force = true) }
                store.loadShelf(force = true)
            }
        }) { width ->
            val copies = known.copies
            when {
                copies != null -> {
                    known.old?.let { line("old") { OutOfDate(it, Modifier.padding(bottom = 8.dp), "lending shelf", "your friends'") } }
                    val lenders = Lending.friends(copies)
                    val one = lenders.find { it.person.id == friend }.takeIf { lenders.size > 1 }
                    if (lenders.size > 1) line("friend") { Row(Modifier.padding(top = 8.dp)) { ShelfPill(one?.person?.displayName ?: EVERYONE, one?.count ?: copies.size, whose(lenders, copies.size, one) { friend = it }, what = "Friend") } }
                    if (copies.isEmpty()) line("empty") { EmptyNote(Lending.EMPTY_TITLE, Lending.EMPTY) { SmallPill("Open your Library", doors.lending.library) } }
                    val day = today()
                    for (one in Lending.shelves(if (one == null) copies else copies.filter { it.owner.id == one.person.id })) section(one.title, one.copies, day, room(width), doors)
                }
                known.old != null -> line("failed") { NotLoaded(known.old, "what friends lend") { store.loadShelf(force = true) } }
                else -> line("waiting") { WhenSlow { Waiting("Loading your friends' lending shelf") } }
            }
            val yours = mine.lending.orEmpty().size
            if (copies != null && yours > 0) line("yours") { ToYours("${Words.counted(yours, "book")} of yours on your own lending shelf", doors.lending.yours) }
            // What stands over it is known by then, so it doesn't move away.
            if (copies != null || known.old != null) free.run { this.books.let { all ->
                if (all == null && old != null) line("free failed") { Box(Modifier.padding(top = 20.dp)) { NotLoaded(old, "the free books") { store.loadFree() } } }
                else if (!all.isNullOrEmpty()) line("free") { FreeCard(all, doors.book, share) }
            } }
        }
    }
}

private const val EVERYONE = "All friends"

private fun whose(lenders: List<Lender>, all: Int, now: Lender?, pick: (id: String?) -> Unit) =
    listOf(Choice("$EVERYONE ($all)", picked = now == null) { pick(null) }) + lenders.map { Choice("${it.person.displayName} (${it.count})", picked = it == now) { pick(it.person.id) } }

/** "Ask to borrow" or "Lent out". The one that's with you is a book of yours. */
private fun LazyGridScope.section(title: String, copies: List<FriendCopy>, today: String, room: ShelfRoom, doors: PeopleDoors) {
    line("$title name") { ShelfName(SectionView(title, title, Words.counted(copies.size, "book"), emptyList())) }
    val byId = copies.associateBy { it.copyId }
    labeledCovers(title, copies.map { LabeledBook(it.book, Lending.label(it, today), glows = false, copy = "${Lending.first(it.owner)}'s copy", away = it.away, key = it.copyId) }, room) {
        if (byId.getValue(it.key).withMe) doors.book(it.book.id) else doors.lending.copy(it.key)
    }
}

@Composable
private fun ToYours(words: String, open: () -> Unit) = Box(Modifier.padding(top = 12.dp).reaching().clickable(role = Role.Button, onClick = open).heightIn(min = 48.dp), contentAlignment = Alignment.CenterStart) {
    Row(Modifier.seen(), Arrangement.spacedBy(8.dp), Alignment.CenterVertically) {
        TextIcon(R.drawable.swap, 20.dp, Theme.colors.inkMuted)
        Text(words, Modifier.weight(1f, fill = false), color = Theme.colors.inkMuted, style = Theme.callout.copy(fontWeight = FontWeight.Medium))
        Chevron()
    }
}

/** Each to send to a friend, who gets a link to the free edition. */
@Composable
private fun FreeCard(books: List<FreeToSend>, open: (bookId: String) -> Unit, share: (SharedBook) -> Unit) = TitledCard("Free to share", Modifier.padding(top = 20.dp)) {
    Hint(Lending.FREE)
    val large = Theme.largeText
    EvenGrid(books, { if (large) 1 else (it / 300.dp).toInt().coerceAtLeast(1) }, { it.book.id }, gap = 28.dp, under = 0.dp) { one ->
        val book = one.book
        val row = @Composable { modifier: Modifier ->
            Held(book.id, modifier) { hold -> OpenRow(book.title, listOfNotNull(book.authors.firstOrNull(), one.formats), { open(book.id) }, chevron = false, hold = hold) { Cover(book.title, book.authors, book.coverUrl) } }
        }
        val send = @Composable { SmallPill("Send", { share(SharedBook(book.id, book.title)) }, says = "Send ${book.title} to a friend") }
        // The largest text needs the whole width for the title.
        if (large) Column(Modifier.padding(bottom = 10.dp)) {
            row(Modifier)
            send()
        } else Row(Modifier, Arrangement.spacedBy(12.dp), Alignment.CenterVertically) {
            row(Modifier.weight(1f))
            send()
        }
    }
}
