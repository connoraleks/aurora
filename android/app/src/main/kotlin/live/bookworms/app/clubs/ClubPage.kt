package live.bookworms.app.clubs

import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.runtime.Composable
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Modifier
import androidx.compose.ui.unit.dp
import androidx.lifecycle.Lifecycle
import androidx.lifecycle.compose.LocalLifecycleOwner
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import androidx.lifecycle.repeatOnLifecycle
import java.time.Instant
import java.time.ZoneId
import kotlinx.coroutines.launch
import live.bookworms.app.R
import live.bookworms.app.data.Club
import live.bookworms.app.data.GlowBook
import live.bookworms.app.data.Meeting
import live.bookworms.app.data.ShelfRow
import live.bookworms.app.design.EmptyNote
import live.bookworms.app.design.GlassPanel
import live.bookworms.app.design.GlowArt
import live.bookworms.app.design.OpenRow
import live.bookworms.app.design.PageDress
import live.bookworms.app.design.Problem
import live.bookworms.app.design.RoundButton
import live.bookworms.app.design.SmallPill
import live.bookworms.app.design.Theme
import live.bookworms.app.design.TitledCard
import live.bookworms.app.design.Waiting
import live.bookworms.app.design.dressOf
import live.bookworms.app.design.rememberGlow
import live.bookworms.app.design.rememberSaving
import live.bookworms.app.friends.NumberCell
import live.bookworms.app.friends.NumberCells
import live.bookworms.app.library.LocalTheirs
import live.bookworms.app.library.Old
import live.bookworms.app.library.OutOfDate
import live.bookworms.app.library.Outcome
import live.bookworms.app.library.ShelfModel
import live.bookworms.app.library.Theirs
import live.bookworms.app.library.WhenSlow
import live.bookworms.app.search.yours
import live.bookworms.app.shell.InSight
import live.bookworms.app.shell.SubPage
import live.bookworms.rules.ClubBooks
import live.bookworms.rules.ClubPlace
import live.bookworms.rules.ClubRoom
import live.bookworms.rules.ClubTab
import live.bookworms.rules.ClubTabs
import live.bookworms.rules.ClubWords
import live.bookworms.rules.Coming
import live.bookworms.rules.MeetingTimes

/** What a page about a club has to go by. [mine] is your copy of the book it's on, and [places] is where everyone is in that, you as your library says it. */
internal class AtClub(val known: KnownClub, val books: List<ShelfRow>?, val mine: ShelfRow?, val places: List<ClubPlace>?, /** The color of the book, for a club without one. */ val light: GlowArt?)

/** A [page] in a club's own color. */
@Composable
internal fun InItsColor(club: Club?, page: @Composable () -> Unit) = PageDress(club?.look?.theme?.let { dressOf(Theme.look, it) }, null, page)

/** One without a color has the light of the book it reads. */
@Composable
internal fun clubLight(club: Club?): GlowArt? = club?.takeIf { it.look.theme == null }?.current?.book?.let { one -> one.coverUrl?.let { rememberGlow(remember(one) { listOf(GlowBook(one.id, one.title, it)) }) } }

/** A page about a club: [asked][ask] for whenever it's come back to, in the club's own color, and with your own copies' menus on its books. */
@Composable
internal fun InTheClub(model: ClubModel, shelf: ShelfModel, me: String, ask: suspend () -> Unit = model::load, page: @Composable (AtClub) -> Unit) {
    val known by model.page.collectAsStateWithLifecycle()
    val books by shelf.books.collectAsStateWithLifecycle()
    val life = LocalLifecycleOwner.current
    LaunchedEffect(model, shelf, life) {
        life.repeatOnLifecycle(Lifecycle.State.RESUMED) {
            launch { shelf.load() }
            ask()
        }
    }
    val book = known.club?.current?.book
    val mine = remember(books, book) { books?.find { it.bookId == book?.id } }
    val places = remember(known.places, books, mine) { if (books == null) known.places else known.places?.withYours(me, mine) }
    val light = clubLight(known.club)
    InItsColor(known.club) { WithYourCopies(books) { page(AtClub(known, books, mine, places, light)) } }
}

/** What holding a book on this [page] does is what it does to your own copy of it. */
@Composable
internal fun WithYourCopies(books: List<ShelfRow>?, page: @Composable () -> Unit) {
    val own = remember(books) { Theirs { id -> books?.find { it.bookId == id } } }
    CompositionLocalProvider(LocalTheirs provides own, content = page)
}

/**
 * A club's page (ClubView on the iPhone): its name under the books it read, and three tabs that stay
 * in sight. Reading has its book, everyone's place in that and what waits for you, Shelf what it read
 * together, and Members them and what they earned. All of it is in the club's own color, or without
 * one lit by the book. Your own place is your library's to say.
 */
@Composable
fun ClubPage(model: ClubModel, reads: ClubReads, meetings: MeetingsModel, shelf: ShelfModel, me: String, doors: ClubDoors, now: () -> Instant = Instant::now, back: () -> Unit) {
    val starting = rememberSaving("start the club's book")
    val zone = ZoneId.systemDefault()
    val today = now().atZone(zone).toLocalDate().toString()
    /** The book whose day to finish by is being picked. */
    var dating by rememberSaveable { mutableStateOf<String?>(null) }
    val own = bookMoves(doors, starting)
    /** What won its vote is being started. */
    val next = rememberSaving("start the vote's winner")
    val coming = meetings.page.collectAsStateWithLifecycle().value.coming
    var tab by rememberSaveable { mutableStateOf(ClubTab.Reading) }
    val scroll = rememberScrollState()
    val tabs = remember { InSight() }
    InTheClub(model, shelf, me) { at ->
        val known = at.known
        val club = known.club
        SubPage(back, width = 720.dp, scroll = scroll, glow = at.light, end = club?.let { { RoundButton(R.drawable.gear, "Club settings", { doors.settings(it.id) }) } }, again = {
            shelf.load(force = true)
            model.load()
        }) {
            when {
                club != null -> {
                    known.old?.let { OutOfDate(it, what = "club", whose = "this") }
                    ClubTop(club, known.room, tab, known.waits(club), tabs) {
                        tabs.back(scroll)
                        tab = it
                    }
                    when (tab) {
                        ClubTab.Reading -> {
                            ClubBookCard(club, at.places, me, at.mine, at.books != null, known.fresh[club.current?.id] ?: 0, today, own, doors, {
                                known.pick?.let { pick -> club.upNext.find { it.book.id == pick.bookId }?.let { book -> WaitingWinner(club, book, pick, today, next.busy, doors) { day -> next.run { reads.start(book, club.current?.id, day) } } } }
                            }) { dating = it.id }
                            coming?.firstOrNull()?.let { first -> NextMeetingCard(first, me, { meetings.answer(first.id, it) }) { doors.meeting(club.id, first.id) } }
                            ClubTiles(tiles(club, known, coming, zone, doors))
                            if (known.reports > 0) GlassPanel(Modifier.fillMaxWidth(), padding = 12.dp) { OpenRow("Reports", listOf(ClubWords.reports(known.reports)), { doors.reports(club.id) }, Modifier.padding(horizontal = 6.dp)) }
                        }
                        ClubTab.Shelf -> {
                            known.room?.let { RoomNumbers(it, club, today, zone) }
                            ClubRoomCard(club, doors)
                            known.room?.let { SharedBooksCard(club, it, me, doors) }
                        }
                        ClubTab.Members -> {
                            MembersCard(club, at.places, known.room, known.titles, doors)
                            TrophiesCard(club, known.quests, known.goal, doors)
                        }
                    }
                }
                else -> NoClub(known, model::again)
            }
        }
        // Only for who runs the club, and for the book it still reads.
        club?.current?.takeIf { it.id == dating && club.role.isAdmin }?.let { ClubFinishDaySheet(it, reads, today) { dating = null } }
    }
    for (saving in listOf(starting, next)) (saving.answer as? Outcome.Failed)?.let { Problem(it.words) { saving.told() } }
}

/** The ways into it. What nobody could say yet isn't there, and the page opens all the same. */
private fun tiles(club: Club, known: KnownClub, coming: List<Meeting>?, zone: ZoneId, doors: ClubDoors) = listOf(
    ClubTile("Books", R.drawable.book, ClubBooks.status(club.upNext.firstOrNull()?.book?.title, club.finished.size), fresh = club.finished.sumOf { known.fresh[it.id] ?: 0 }) { doors.books(club.id) },
    known.numbers.vote.let { vote -> ClubTile("Vote", R.drawable.vote, vote?.let { ClubWords.vote(it.open) }, yours = vote?.open?.yours == true) { doors.vote(club.id) } },
    ClubTile("Library", R.drawable.shelves, known.numbers.free?.let(ClubWords::library)) { doors.library(club.id) },
    ClubTile("Meetings", R.drawable.calendar, coming?.let { all -> all.firstOrNull()?.let { MeetingTimes.short(it.at, zone.id) } ?: "None yet" }) { doors.meetings(club.id) },
    ClubTile("Wishlists", R.drawable.heart, known.numbers.inCommon?.let { shared -> known.numbers.lists?.let { ClubWords.wishlists(shared, it) } }) { doors.wishlists(club.id) },
    ClubTile("Polls", R.drawable.chart, known.numbers.openPolls?.let(ClubWords::polls)) { doors.polls(club.id) },
)

/** Why a club's page has no club on it. */
@Composable
internal fun NoClub(known: KnownClub, again: () -> Unit) = when {
    known.gone -> EmptyNote("Club not found", "You may have left this club.")
    known.old != null -> EmptyNote(if (known.old == Old.Offline) "You're not connected. Connect to see this club." else "Couldn't load this club.") { SmallPill("Try again", again) }
    else -> WhenSlow { Waiting("Loading the club") }
}

/** What waits for you on Reading, as far as that's known. */
private fun KnownClub.waits(club: Club) = ClubTabs.readingWaits(numbers.vote?.open?.yours == true, (listOfNotNull(club.current) + club.finished).sumOf { fresh[it.id] ?: 0 }, reports)

@Composable
private fun NextMeetingCard(meeting: Meeting, me: String, answer: (Coming?) -> Unit, open: () -> Unit) = TitledCard("Next meeting") {
    Column(verticalArrangement = Arrangement.spacedBy(2.dp)) {
        MeetingRow(meeting, open = open)
        ComingPills(meeting, me, answer)
    }
}

/** What it has read together, in big numbers. */
@Composable
private fun RoomNumbers(room: ClubRoom, club: Club, today: String, zone: ZoneId) = GlassPanel(Modifier.fillMaxWidth(), padding = 18.dp) {
    NumberCells(Modifier.fillMaxWidth()) { for (stat in room.stats(club.finished.size, today, zone)) NumberCell(stat.value, stat.label) }
}
