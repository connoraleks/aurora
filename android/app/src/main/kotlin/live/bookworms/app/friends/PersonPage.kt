package live.bookworms.app.friends

import androidx.activity.compose.BackHandler
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.runtime.Composable
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.key
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.saveable.Saver
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.runtime.withFrameNanos
import androidx.compose.ui.Modifier
import androidx.compose.ui.layout.layout
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.unit.dp
import androidx.lifecycle.Lifecycle
import androidx.lifecycle.compose.LocalLifecycleOwner
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import androidx.lifecycle.repeatOnLifecycle
import live.bookworms.app.R
import live.bookworms.app.book.QuotingSheet
import live.bookworms.app.book.ReportSheet
import live.bookworms.app.data.ShelfRow
import live.bookworms.app.data.Someone
import live.bookworms.app.data.TheirReading
import live.bookworms.app.design.Beside
import live.bookworms.app.design.Choice
import live.bookworms.app.design.ChoiceMenu
import live.bookworms.app.design.EmptyNote
import live.bookworms.app.design.LocalShelfLook
import live.bookworms.app.design.PillButton
import live.bookworms.app.design.PillKind
import live.bookworms.app.design.Problem
import live.bookworms.app.design.Question
import live.bookworms.app.design.RoundButton
import live.bookworms.app.design.SmallPill
import live.bookworms.app.design.Theme
import live.bookworms.app.design.Waiting
import live.bookworms.app.design.keptAsText
import live.bookworms.app.design.page
import live.bookworms.app.design.rememberSaving
import live.bookworms.app.library.KeepsTheTop
import live.bookworms.app.library.Layout
import live.bookworms.app.library.LocalTheirs
import live.bookworms.app.library.Old
import live.bookworms.app.library.OutOfDate
import live.bookworms.app.library.Outcome
import live.bookworms.app.library.WhenSlow
import live.bookworms.app.library.line
import live.bookworms.app.library.shelfRoom
import live.bookworms.app.notifications.HeadButtons
import live.bookworms.app.share.ButtonIcon
import live.bookworms.app.share.LibraryCardSheet
import live.bookworms.app.share.PictureStudio
import live.bookworms.app.share.ReadingMatchSheet
import live.bookworms.app.share.SharePictureSheet
import live.bookworms.app.shell.GridPage
import live.bookworms.rules.BigNumber
import live.bookworms.rules.BookKind
import live.bookworms.rules.CardSide
import live.bookworms.rules.FavoriteBooks
import live.bookworms.rules.Favorites
import live.bookworms.rules.Moment
import live.bookworms.rules.Panel
import live.bookworms.rules.Person
import live.bookworms.rules.ProfileSpace
import live.bookworms.rules.ShelfLook
import live.bookworms.rules.Shelved
import live.bookworms.rules.StackRef
import live.bookworms.rules.Words

/** Where somebody's page leads. A stack without a name is what they're reading now, and numbers and [trophies] of nobody are your own. */
class PersonDoors(
    val book: (bookId: String) -> Unit, val stack: (StackRef?, among: BookKind?, Layout) -> Unit, val numbers: (NumbersReader?) -> Unit,
    /** What they finished, "all" or in a year. */ val finished: (NumbersReader?, scope: String) -> Unit, val author: (name: String) -> Unit, val trophies: (NumbersReader?) -> Unit,
    val person: (username: String) -> Unit, val club: (id: String) -> Unit, val shelf: (id: String) -> Unit, val message: (Person) -> Unit,
)

/**
 * What your own page has besides: where it leads, and [again], which asks who you are. [worn]: the app wears its theme already.
 * It goes to its top when [toTop] goes up. [change] opens a step of Customize your page over it, or with none the list of them, and [themeBook] your theme at its book. [open] is the switch that lets anyone open the page, for your library card. What you can do with your [trophies] is done over it too.
 */
class OwnPage(val worn: Boolean, val toTop: Int, val again: suspend () -> Unit, val privacy: () -> Unit, val goals: () -> Unit, val stats: () -> Unit, val themeBook: () -> Unit, val trophies: TrophyMoves, val open: @Composable () -> Unit = {}, val change: (PageStep?) -> Unit)

/** What lies over the page. */
private enum class Asking { Unfriend, Block, Report, Match, Portrait, OthersSee, Card }

/**
 * Somebody's page (PersonView on the iPhone): who they are, where you stand, and what they put on it in
 * the order they chose, their bookcase among it; and in the menu what's seldom done. A book there that's also
 * your [own] can be held for the menu of your copy, and a friend's can be given to them. The page is in their colors, and what opens over it in yours.
 * [mine] is there on the You tab, where it's your own page: others see it so too, but nothing on it is
 * for a friend, and there's no way back from it. [covers]: swear words are covered. Once they're blocked there's no page, and [leave] closes all that's open of theirs. It opens at the panel [land], once what's above it is there, and has [landed] then or when they don't show it. A friend can be challenged to a [duel].
 */
@Composable
fun PersonPage(model: PersonModel, store: FriendStore, photos: AuthorPhotos, quotes: QuotesOnPage, studio: PictureStudio, doors: PersonDoors, covers: Boolean, own: (bookId: String) -> ShelfRow?, leave: (Person) -> Unit, mine: OwnPage? = null, land: Panel? = null, landed: () -> Unit = {}, duel: (Person) -> Unit = {}, back: (() -> Unit)?) {
    val known by model.page.collectAsStateWithLifecycle()
    val view by model.view.collectAsStateWithLifecycle()
    val settled by model.settled.collectAsStateWithLifecycle()
    val palettes by model.palettes.collectAsStateWithLifecycle()
    // The shelf that's open comes back after Android closed the app.
    rememberSaveable(saver = Saver({ it.left() }, { left -> model.also { it.back(left) } })) { model }
    var options by rememberSaveable { mutableStateOf(false) }
    val lists by store.lists.collectAsStateWithLifecycle()
    val trouble by store.trouble.collectAsStateWithLifecycle()
    val life = LocalLifecycleOwner.current
    LaunchedEffect(model, life) { life.repeatOnLifecycle(Lifecycle.State.RESUMED) { model.load() } }
    if (mine == null) Shown(store)
    var asking by rememberSaveable { mutableStateOf<Asking?>(null) }
    // Goes up each time a shelf is to be shown in their bookcase.
    var toBookcase by remember { mutableIntStateOf(0) }
    val saving = rememberSaving("person")
    // What you said yes to comes after what's still being saved, and isn't dropped for it.
    val sure = rememberSaving("person sure")
    val changing = rememberSaving("person quotes")
    var quoting by rememberSaveable(stateSaver = keptAsText<PageQuoting?>()) { mutableStateOf(null) }
    // The achievement that's shown up close.
    var stamp by rememberSaveable { mutableStateOf<String?>(null) }
    val busy = saving.busy || sure.busy
    val who = known.who
    val stands = known.met?.takeIf { mine == null }?.let { lists?.standing(it.id) }
    val blocked = stands == Standing.Blocked && !busy
    LaunchedEffect(blocked) { if (blocked) known.met?.let(leave) }
    val reading = known.reading
    val shelf = view?.shelf != null
    val friend = stands is Standing.Friend
    val signing = guestbookMoves(model, doors.person)
    // Only a friend can sign, and what can't be sent needn't be kept.
    val leaves = back?.let { leaving(signing.draft, it, friend) }
    BackHandler(shelf) { model.openShelf(null) }
    val spines = view?.layout == Layout.Spines
    LaunchedEffect(spines, reading) { if (spines) model.findColors() }
    CompositionLocalProvider(LocalShelfLook provides (reading?.bookcase?.look ?: ShelfLook()), LocalTheirs provides giveable(model, known.met.takeIf { friend }, own)) {
        val room = shelfRoom(palettes)
        val books = remember(who?.space, reading?.books) { who?.space?.behind(reading?.books.orEmpty()) }
        val panels = if (who == null || books == null) null else PersonPanels(
            who, reading, books, known.numbers, known.trophies, covers, photos, doors, view?.layout ?: Layout.Covers,
            PageQuoteMoves({ one -> changing.run { quotes.of(one.book.id).pin(one.quote.id, !one.quote.pinned).also { model.again() } } }, quotes.notes::show, { own(it)?.totalPages }) { quoting = it }, mine, report = { asking = Asking.Report }, share = { asking = Asking.Portrait }, stamp = { stamp = it.key },
            guestbook = if (mine != null || friend || who.seesShelf && !known.notes.isNullOrEmpty()) ({ GuestbookPart(known.notes, known.old != null, Words.firstName(who.person.displayName), model::isYours, mine != null, friend, covers, model.clock(), signing) }) else null,
        ) {
            model.openShelf(it)
            toBookcase++
        }
        val before = panels?.before.orEmpty()
        val worn = mine?.worn == true
        Worn(who?.space, worn) { GridPage(
            leaves, null, bare = worn, end = if (mine != null) ({ HeadButtons() }) else if (who == null) null else ({ More(friend) { asking = it } }),
            again = {
                mine?.again?.invoke()
                model.load()
                if (mine == null) store.load(force = true)
            },
            frame = { grid, width, page ->
                val seen = remember { mine?.toTop }
                LaunchedEffect(mine?.toTop) { if (mine?.toTop != seen) grid.animateScrollToItem(0) }
                KeepsTheTop(grid, view, remember(room, width) { room(width) })
                // Under the page's title, what's said of the copy, who it is, and what stands before it.
                val first = if (known.old != null) 3 else 2
                LaunchedEffect(toBookcase) { if (toBookcase > 0) grid.animateScrollToItem(first + before.size) }
                val start = remember(land) { grid.firstVisibleItemIndex to grid.firstVisibleItemScrollOffset }
                val there = settled && (mine != null || lists != null || trouble != null)
                LaunchedEffect(land, there) {
                    if (land == null || !there) return@LaunchedEffect
                    // Once it's drawn, the page knows how much stands on it.
                    withFrameNanos {}
                    val after = panels?.after.orEmpty()
                    val place = before.at(land)?.let { first + it } ?: after.at(land)?.let { grid.layoutInfo.totalItemsCount - after.size + it }
                    // Whoever looks at something already stays there.
                    if (place != null && start == grid.firstVisibleItemIndex to grid.firstVisibleItemScrollOffset) grid.animateScrollToItem(place)
                    landed()
                }
                page()
            },
        ) { width ->
            fun part(key: String, content: @Composable () -> Unit) = line(key) { Box(Modifier.padding(bottom = 16.dp)) { content() } }
            fun all(parts: List<PagePart>) = parts.forEach { part(it.key) { it.content(width) } }
            when {
                who != null && panels != null -> {
                    known.old?.let { part("old") { OutOfDate(it, what = "page", whose = if (mine != null) "your" else "their") } }
                    val reader = NumbersReader(who.person.id, Words.firstName(who.person.displayName)).takeIf { mine == null }
                    part("who") {
                        val steps = Steps(add = { saving.run { store.add(who.person) } }, accept = { saving.run { model.accept(who.person) } }, end = { saving.run { model.end(who.person) } }, match = { asking = Asking.Match }, duel = { duel(who.person) }, message = { doors.message(who.person) })
                        PageHeader(who, books?.banner.orEmpty(), reading.numbers(mine != null, known.trophies.orEmpty().count { it.earned }), covers, model.clock(), {
                            when (it) {
                                BigNumber.Opens.Books -> doors.finished(reader, "all")
                                BigNumber.Opens.Year -> doors.finished(reader, "${reading?.year}")
                                BigNumber.Opens.Reading -> doors.stack(null, null, Layout.List)
                                BigNumber.Opens.Trophies -> doors.trophies(reader)
                            }
                        }, doors.club) { if (mine != null) YourSteps({ mine.change(null) }) { asking = Asking.Card } else NextSteps(who, stands, busy, steps) }
                    }
                    all(before)
                    if (panels.bookcase) {
                        val anybodys = who.open.takeIf { !who.seesShelf }
                        if (anybodys == null) theirBookcase(known, who, view, model, room(width), doors, mine?.privacy, { asking = Asking.OthersSee }) { options = true } else part("bookcase") { PublicBooks(anybodys, Words.firstName(who.person.displayName), doors.book) }
                    }
                    // Stars under the last books would stand too close to what follows.
                    if (panels.bookcase && panels.after.isNotEmpty()) line("under bookcase") { Spacer(Modifier.height(12.dp)) }
                    all(panels.after)
                }
                // You had another username until just now, and the page that goes by it is on its way.
                known.gone && mine == null -> part("gone") { EmptyNote("Profile not found", "They may have changed their username.") }
                known.old != null -> part("failed") { EmptyNote(if (known.old == Old.Offline) "You're not connected. Connect to see ${if (mine != null) "your" else "this"} page." else "Couldn't load ${if (mine != null) "your" else "this"} page.") { SmallPill("Try again", model::again) } }
                else -> part("waiting") { WhenSlow { Waiting(if (mine != null) "Loading your page" else "Loading their page") } }
            }
        } }
    }
    view?.let { if (options) TheirOptions(it, model, yours = mine != null) { options = false } }
    if (who != null) when (asking) {
        Asking.Unfriend -> Question("Unfriend ${who.person.displayName}?", "Unfriend", { sure.run { model.end(who.person) } }, "They aren't told, and you can add them again later.") { asking = null }
        Asking.Block -> BlockQuestion(who.person.displayName, { sure.run { store.block(who.person) } }) { asking = null }
        Asking.Report -> ReportSheet("Report ${who.person.displayName}", { reason, details -> model.report(who.person, reason, details) }) { asking = null }
        Asking.Match -> ReadingMatchSheet(who.person.id, studio) { asking = null }
        Asking.Portrait -> SharePictureSheet(Moment.Portrait, studio) { asking = null }
        Asking.Card -> who.person.username?.let { LibraryCardSheet(it, studio, { mine?.open?.invoke() }) { asking = null } }
        Asking.OthersSee -> OthersSee(model, { mine?.change?.invoke(PageStep.Look) }) { asking = null }
        null -> {}
    }
    known.trophies?.let { all -> all.find { it.key == stamp }?.let { TrophySheet(it, all, mine?.trophies) { stamp = null } } }
    quoting?.let { (book, what) ->
        QuotingSheet(what, book, { quotes.of(book.id) }, { quotes.chapters(book.id) }, studio, quotes.notes, { work -> changing.run { work().also { model.again() } } }, saved = model::again) { quoting = null }
    }
    listOf(saving, sure, changing).firstNotNullOfOrNull { made -> (made.answer as? Outcome.Failed)?.let { made to it } }?.let { (made, failed) -> Problem(failed.words) { made.told() } }
}

/** Before somebody is blocked. */
@Composable
internal fun BlockQuestion(name: String, block: () -> Unit, close: () -> Unit) =
    Question("Block $name?", "Block", block, "You won't see each other anywhere in Book Worms, and any friendship ends. They aren't told.", close = close)

private fun List<PagePart>.at(panel: Panel): Int? = indexOfFirst { it.key == panel.key }.takeIf { it >= 0 }

/** Which books stand behind their favorites and their name. A panel they hid adds none. */
private fun ProfileSpace.behind(shelf: List<ShelfRow>): FavoriteBooks {
    val shown = panels.visible
    return FavoriteBooks.of(if (Panel.TopBooks in shown) topBooks else emptyList(), if (Panel.Favorites in shown) favorites else Favorites(), shelf.map { Shelved(it.shelfBook(), it.bookId, it.coverUrl) })
}

/** How much they've read, by their summary, how many they have open, and their [trophies]. This year's books are always [yours] to open. */
private fun TheirReading?.numbers(yours: Boolean, trophies: Int): List<BigNumber> = this?.summary?.let { BigNumber.header(it.allTime, it.thisYear, books.count { row -> row.status == "reading" }, trophies, yours || bookcase.arranged.showDates) }.orEmpty()

@Composable
private fun More(friend: Boolean, ask: (Asking) -> Unit) = Box {
    var open by remember { mutableStateOf(false) }
    RoundButton(R.drawable.more, "More", { open = true })
    ChoiceMenu(open, { open = false }, listOfNotNull(
        if (friend) Choice("Unfriend", R.drawable.no_person) { ask(Asking.Unfriend) } else null,
        Choice("Report", R.drawable.flag, apart = friend) { ask(Asking.Report) },
        Choice("Block", R.drawable.shield, danger = true) { ask(Asking.Block) },
    ))
}

private class Steps(val add: () -> Unit, val accept: () -> Unit, val end: () -> Unit, val match: () -> Unit, val duel: () -> Unit, val message: () -> Unit)

/** On your own page. One under the other when text is large. */
@Composable
private fun YourSteps(customize: () -> Unit, card: () -> Unit) {
    @Composable
    fun Both(each: Modifier) {
        PillButton("Customize", customize, each.semantics { contentDescription = "Customize your page" }, PillKind.Secondary, icon = { ButtonIcon(R.drawable.palette, PillKind.Secondary) })
        PillButton(CardSide.TITLE, card, each, PillKind.Secondary, icon = { ButtonIcon(R.drawable.library_card, PillKind.Secondary) })
    }
    if (Theme.largeText) Column(verticalArrangement = Arrangement.spacedBy(10.dp)) { Both(Modifier.fillMaxWidth()) } else Row(horizontalArrangement = Arrangement.spacedBy(10.dp)) { Both(Modifier.weight(1f)) }
}

/** Nothing for somebody who takes no requests. A friend who keeps their library to themselves can still be challenged. */
@Composable
private fun NextSteps(who: Someone, stands: Standing?, busy: Boolean, steps: Steps) {
    val across = Modifier.fillMaxWidth()
    when (stands) {
        is Standing.AsksYou -> Beside(across, equal = true) {
            PillButton("Accept request", steps.accept, across, enabled = !busy)
            PillButton("Decline", steps.end, across, PillKind.Secondary, enabled = !busy)
        }
        // One that's still on its way can't be taken back yet.
        is Standing.Asked -> PillButton("Cancel request", steps.end, across, PillKind.Secondary, enabled = !busy && stands.id != null)
        Standing.None -> if (who.takesRequests) PillButton("Add friend", steps.add, across, enabled = !busy)
        is Standing.Friend -> Column(verticalArrangement = Arrangement.spacedBy(10.dp)) {
            val message = @Composable { PillButton("Message", steps.message, across, PillKind.Secondary, icon = { ButtonIcon(R.drawable.comment, PillKind.Secondary) }) }
            if (who.seesShelf) message()
            Beside(across, equal = true) {
                if (!who.seesShelf) message()
                PillButton("Duel", steps.duel, across.semantics { contentDescription = "Challenge to a duel" }, PillKind.Secondary, icon = { ButtonIcon(R.drawable.sports_score, PillKind.Secondary) })
                if (who.seesShelf) PillButton("Reading match", steps.match, across, PillKind.Secondary, icon = { ButtonIcon(R.drawable.star_half, PillKind.Secondary) })
            }
        }
        Standing.Blocked, Standing.Unknown, null -> {}
    }
}
