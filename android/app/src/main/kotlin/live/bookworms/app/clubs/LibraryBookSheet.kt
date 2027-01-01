package live.bookworms.app.clubs

import androidx.annotation.DrawableRes
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.FlowRow
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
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
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import java.time.Instant
import java.time.ZoneId
import live.bookworms.app.R
import live.bookworms.app.book.CopyTile
import live.bookworms.app.data.Club
import live.bookworms.app.data.LibraryBook
import live.bookworms.app.data.ShelfRow
import live.bookworms.app.design.AppSheet
import live.bookworms.app.design.GlassPanel
import live.bookworms.app.design.Hint
import live.bookworms.app.design.Lines
import live.bookworms.app.design.NO_BROWSER
import live.bookworms.app.design.Problem
import live.bookworms.app.design.Question
import live.bookworms.app.design.RowDivider
import live.bookworms.app.design.SmallPill
import live.bookworms.app.design.TextIcon
import live.bookworms.app.design.Theme
import live.bookworms.app.design.TitledCard
import live.bookworms.app.design.openLink
import live.bookworms.app.design.rememberSaving
import live.bookworms.app.discover.SmallPrint
import live.bookworms.app.library.Outcome
import live.bookworms.app.usage.LocalCounts
import live.bookworms.rules.Signal
import live.bookworms.rules.BookWords
import live.bookworms.rules.ClubLibrary
import live.bookworms.rules.Days

/** The sheet of the book with this [id]. It goes when the book isn't in the library anymore. */
@Composable
internal fun OpenedInLibrary(id: String, model: ClubLibraryModel, known: KnownLibrary, club: Club?, books: List<ShelfRow>?, me: String, doors: ClubDoors, now: () -> Instant, close: () -> Unit) {
    val here = known.find(club, id)
    // What it was stays on the sheet while that goes.
    val last = remember(id) { arrayOfNulls<Pair<InLibrary, Club>>(1) }
    if (here != null && club != null) last[0] = here to club
    val shown = last[0]
    if (shown == null) {
        if (known.free != null) LaunchedEffect(id) { close() }
        return
    }
    LibraryBookSheet(shown.first, shown.second, model, known, books, me, doors, now, gone = here == null, close)
}

/**
 * One book of the club's library (ClubLibraryBookSheet on the iPhone): how you'd open it, and where
 * everyone is. A free one opens for anyone. One the club reads needs a copy of your own, and nobody else sees whether you have it.
 */
@Composable
private fun LibraryBookSheet(one: InLibrary, club: Club, model: ClubLibraryModel, known: KnownLibrary, books: List<ShelfRow>?, me: String, doors: ClubDoors, now: () -> Instant, gone: Boolean, close: () -> Unit) {
    val book = one.book
    val free = one.free
    val mine = books?.find { it.bookId == book.id }
    val saving = rememberSaving("the club library")
    var problem by rememberSaveable { mutableStateOf<String?>(null) }
    var removing by rememberSaveable { mutableStateOf(false) }
    AppSheet(if (one.read == null) "Free for everyone" else if (one.read.current) "The club is reading" else "Up next", close, done = gone, way = "Close") {
        Header(one, mine, me, doors.book)
        if (free != null) FreeEditions(free) { problem = it }
        YourCopy(one, mine, books != null, bookMoves(doors, saving))
        InTheClub(one, club, known, mine, me, doors, now, remove = if (free != null && (free.addedBy == me || club.role.isAdmin)) ({ removing = true }) else null)
        SmallPrint(if (free != null) ClubLibrary.FREE_NOTE else "Everyone reads their own copy. The club only sees your progress.")
    }
    if (removing && free != null) {
        Question("Take ${book.title} out of the club library?", "Remove", { saving.run { model.remove(free) } }, "Anyone reading it keeps their copy and their place.") { removing = false }
    }
    ((saving.answer as? Outcome.Failed)?.words ?: problem)?.let {
        Problem(it) {
            saving.told()
            problem = null
        }
    }
}

/** "Mary Shelley · 1818 · You're at 42%". */
@Composable
private fun Header(one: InLibrary, mine: ShelfRow?, me: String, open: (bookId: String) -> Unit) {
    val book = one.book
    val facts = listOfNotNull(book.authors.joinToString().ifEmpty { null }, one.free?.year?.takeIf { one.read == null }?.toString(), ClubLibrary.yourPlaceText(mine?.inClub(me)))
    val cover = @Composable { ClubCover(book, mine, 72.dp, open) }
    val title = @Composable { room: Modifier -> ClubTitle(book, open, room, authors = { Hint(facts.joinToString(" · ")) }) }
    if (Theme.largeText) Column(verticalArrangement = Arrangement.spacedBy(12.dp)) {
        cover()
        title(Modifier)
    } else Row(horizontalArrangement = Arrangement.spacedBy(14.dp), verticalAlignment = Alignment.CenterVertically) {
        cover()
        title(Modifier.weight(1f))
    }
}

/** Each opens its own page in the browser. */
@Composable
private fun FreeEditions(free: LibraryBook, say: (String) -> Unit) = GlassPanel(Modifier.fillMaxWidth(), padding = 14.dp) {
    Column {
        free.ebookId?.let { Edition(R.drawable.book, "Ebook", "Standard Ebooks · download it there", "Get it", "Get the ebook from Standard Ebooks", "standard_ebooks", ClubLibrary.standardEbooksPage(it), strong = true, say) }
        if (free.ebookId != null && free.audiobookId != null) RowDivider()
        free.audiobookId?.let { Edition(R.drawable.headphones, "Audiobook", "LibriVox · read by volunteers", "Listen", "Listen on LibriVox", "librivox", ClubLibrary.librivoxPage(it), strong = free.ebookId == null, say) }
    }
}

@Composable
private fun Edition(@DrawableRes icon: Int, name: String, from: String, act: String, says: String, store: String, page: String, strong: Boolean, say: (String) -> Unit) {
    val context = LocalContext.current
    val counts = LocalCounts.current
    Ending({
        SmallPill(act, {
            counts.count(Signal.storeOpened(store))
            if (!context.openLink(page)) say(NO_BROWSER)
        }, after = R.drawable.out, says = says, strong = strong)
    }) { room ->
        Row(room.padding(vertical = 10.dp), horizontalArrangement = Arrangement.spacedBy(12.dp), verticalAlignment = Alignment.CenterVertically) {
            CopyTile { TextIcon(icon, 18.dp, Theme.colors.accent) }
            Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(2.dp)) {
                Text(name, style = Theme.callout.copy(fontWeight = FontWeight.SemiBold))
                SmallPrint(from)
            }
        }
    }
}

/** What to do about your own. Nothing once you finished it, or while nobody knows whether you have it. */
@Composable
private fun YourCopy(one: InLibrary, mine: ShelfRow?, known: Boolean, moves: BookMoves) {
    val next = moves.next(one.book, mine, known) ?: return
    val begun = mine != null && mine.status != "want_to_read"
    val needsOne = !begun && one.free == null
    TitledCard(if (begun) "Your copy" else if (needsOne) "You need a copy" else "Your place") {
        Hint(
            if (begun) "Reading on paper or in another app? Log it here."
            else if (needsOne) "Get one from a library or a shop, or start if you have yours."
            else "Read or listen wherever you like, and log here how far you are.",
        )
        FlowRow(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
            if (needsOne) SmallPill("Get a copy", { moves.open(one.book.id) }, strong = true)
            SmallPill(next.label, next.run, enabled = next.enabled, strong = begun)
        }
    }
}

/** Everyone with a place in it, and who put it here. */
@Composable
private fun InTheClub(one: InLibrary, club: Club, known: KnownLibrary, mine: ShelfRow?, me: String, doors: ClubDoors, now: () -> Instant, remove: (() -> Unit)?) {
    val places = known.places(one.book.id, mine, me)
    val free = one.free
    if (places.isEmpty() && free == null) return
    TitledCard("In the club") {
        val you = club.members.find { it.userId == me }
        Lines(places.mapNotNull { copy -> (if (copy.userId == me) you else known.others[copy.userId])?.let { it to ClubLibrary.placeText(copy) } }, { it.first.userId }) { (who, at) ->
            MemberRow(who, if (who.userId == me) "You · $at" else at, null, doors.person)
        }
        if (known.copies == null) Hint("Couldn't load where everyone is.") else if (places.isEmpty()) Hint("Nobody has started it yet.")
        if (free != null) {
            if (places.isNotEmpty()) RowDivider()
            Added(free, known, me, now, remove)
        }
    }
}

/** "Ana added it Dec 20", and who may can take it off. Whoever isn't to be seen here anymore isn't named. */
@Composable
private fun Added(free: LibraryBook, known: KnownLibrary, me: String, now: () -> Instant, remove: (() -> Unit)?) {
    val zone = ZoneId.systemDefault().id
    val day = BookWords.shortDay(Days.dayKey(free.addedAt, zone), Days.dayKey(now().toString(), zone))
    val who = if (free.addedBy == me) "You" else known.others[free.addedBy]?.person?.displayName
    Ending(remove?.let { { SmallPill("Remove", it, says = "Remove ${free.book.title} from the club library") } }) { room ->
        Box(room) { SmallPrint(if (who == null) "Added $day" else "$who added it $day") }
    }
}
