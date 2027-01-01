package live.bookworms.app.clubs

import android.os.SystemClock
import androidx.lifecycle.ViewModel
import androidx.lifecycle.viewModelScope
import kotlinx.coroutines.coroutineScope
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.SharingStarted
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.combine
import kotlinx.coroutines.flow.distinctUntilChanged
import kotlinx.coroutines.flow.map
import kotlinx.coroutines.flow.stateIn
import kotlinx.coroutines.flow.update
import kotlinx.coroutines.launch
import live.bookworms.app.data.Backend
import live.bookworms.app.data.BackendError
import live.bookworms.app.data.BroughtList
import live.bookworms.app.data.ClubCareBackend
import live.bookworms.app.data.OpenRound
import live.bookworms.app.data.Wish
import live.bookworms.app.discover.SuggestionParts
import live.bookworms.app.discover.Suggestions
import live.bookworms.app.discover.found
import live.bookworms.app.friends.FriendLists
import live.bookworms.app.friends.FriendStore
import live.bookworms.app.friends.Ticks
import live.bookworms.app.library.MyShelves
import live.bookworms.app.library.Old
import live.bookworms.app.library.Outcome
import live.bookworms.app.library.outlasting
import live.bookworms.app.library.unlessOffline
import live.bookworms.rules.Suggestion

/** The lists a club's members brought, [yours] among them, and the books on more than one. Each is null until it's known. [old] when the last try to ask failed. */
data class KnownWishlists(val lists: List<BroughtList>? = null, val wishes: List<Wish>? = null, val yours: BroughtList? = null, val old: Old? = null)

/**
 * What a club wants to read. Only the lists of who's in it count, without those you blocked. Yours is
 * brought once the database has it. A book you want from [others]' lists counts among the wishes too.
 */
class WishlistsModel(
    private val backend: Backend, private val club: ClubModel, private val friends: FriendStore, private val clubId: String, private val me: String,
    private val parts: SuggestionParts, val mine: MyShelves, clock: () -> Long = SystemClock::elapsedRealtime,
) : ViewModel() {
    /** What the database said, asked for [at] that time (Ticks). */
    private data class Said<T>(val it: T? = null, val at: Long = 0, val old: Old? = null)

    val shelf = parts.shelf
    private val lists = MutableStateFlow(Said<List<BroughtList>>())
    private val wishes = MutableStateFlow(Said<List<Wish>>())

    val page: StateFlow<KnownWishlists> = combine(lists, wishes, friends.lists, club.page, ::together).stateIn(viewModelScope, SharingStarted.Eagerly, KnownWishlists())

    /** What the club sees of the list you bring, and why somebody's isn't there. The website words both. */
    data class Words(val note: String? = null, val privacy: String? = null)

    private val worded = MutableStateFlow(Words())
    val words: StateFlow<Words> = worded

    /** What the others want to read, and what of it suits you. */
    val others = Suggestions(viewModelScope, parts, clock, wanted = ::wanted) {
        backend.othersWishes(clubId).also { worded.value = Words(it.note, it.privacy) }.rows
            // Two people by one name share a row.
            .groupBy { it.key }.values.map { same -> same.first().copy(items = same.flatMap { it.items }) }
    }

    private fun together(lists: Said<List<BroughtList>>, wishes: Said<List<Wish>>, people: FriendLists?, club: KnownClub): KnownWishlists {
        // What a club says to who isn't in it.
        if (club.gone) return KnownWishlists()
        val blocked = people?.blocked.orEmpty().mapTo(HashSet()) { it.id }
        val here = club.club?.members.orEmpty().map { it.userId }.filterTo(HashSet()) { it !in blocked }
        val theirs = lists.it?.filter { it.userId in here }
        return KnownWishlists(theirs, wishes.it?.sharedBy(here), theirs?.find { it.userId == me }, lists.old ?: wishes.old)
    }

    init {
        viewModelScope.launch {
            var before: Set<BroughtList>? = null
            page.map { known -> known.lists?.filterTo(HashSet()) { it.userId != me } }.distinctUntilChanged().collect { now ->
                val then = before
                before = now
                // One that isn't there anymore takes its books along at once.
                if (then != null && now != null) others.load(anew = !now.containsAll(then))
            }
        }
        viewModelScope.launch {
            club.page.map { it.gone }.distinctUntilChanged().collect { gone ->
                if (!gone) return@collect
                lists.value = Said()
                wishes.value = Said()
                worded.value = Words()
                others.forget()
            }
        }
    }

    /** Each time the page comes up. [anew] when you ask for it yourself. */
    suspend fun load(anew: Boolean = false) = viewModelScope.launch {
        launch { club.load() }
        launch { mine.load() }
        if (anew) others.load() else others.shown()
        launch { wishes.ask { backend.wishesInCommon(clubId) } }
        lists.ask { backend.broughtLists(clubId) }
    }.join()

    /** Null when it couldn't be asked. */
    private suspend fun <T> MutableStateFlow<Said<T>>.ask(question: suspend () -> T): T? {
        val at = Ticks.next()
        return try {
            question().also { answer -> update { if (at < it.at) it else Said(answer, at) } }
        } catch (e: BackendError) {
            update { it.copy(old = if (e.isOffline) Old.Offline else Old.Failed) }
            null
        }
    }

    private var busy = false

    /** A shelf of yours, or what you want to read when [shelfId] is null. */
    suspend fun bring(shelfId: String?): Outcome = settle(BroughtList(me, shelfId), "Couldn't share that list with the club. Try again.") { backend.bringList(clubId, shelfId) }

    suspend fun stop(): Outcome = settle(null, "Couldn't stop bringing your list. Try again.") { backend.stopBringing(clubId) }

    /** Yours [becomes] that. An answer that isn't a yes is looked up first. */
    private suspend fun settle(becomes: BroughtList?, failed: String, save: suspend () -> Unit): Outcome {
        if (busy) return Outcome.Busy
        busy = true
        return viewModelScope.outlasting(parts.notes) {
            try {
                try {
                    save()
                } catch (e: BackendError) {
                    val now = lists.ask { backend.broughtLists(clubId) }
                    if (now == null || now.find { it.userId == me } != becomes) return@outlasting refused(becomes, failed, e)
                }
                lists.update { said -> said.copy(it = said.it?.let { all -> all.filter { it.userId != me } + listOfNotNull(becomes) }, at = Ticks.next()) }
                coroutineScope {
                    launch { lists.ask { backend.broughtLists(clubId) } }
                    launch { wishes.ask { backend.wishesInCommon(clubId) } }
                }
                Outcome.Saved
            } finally {
                busy = false
            }
        }
    }

    private suspend fun refused(becomes: BroughtList?, failed: String, e: BackendError): Outcome {
        club.load()
        // The page says so itself.
        if (club.page.value.gone) return Outcome.Saved
        val shelfId = becomes?.collectionId
        if (e.code == ClubCareBackend.NOT_YOURS && shelfId != null && mine.refresh()?.none { it.id == shelfId } == true) return Outcome.Failed(MyShelves.GONE)
        return Outcome.Failed(failed.unlessOffline(e))
    }

    /** Into this club's vote. */
    suspend fun suggest(item: Suggestion, round: OpenRound): Outcome = parts.votes.suggest(item, round, "From our wishlists")

    /** The club hears of it: when you brought a shelf, the book goes on that too. It's on Want to read either way. */
    private fun wanted(item: Suggestion) {
        viewModelScope.launch {
            val copy = parts.adding.copy(item.found) ?: return@launch
            val shelfId = page.value.yours?.collectionId
            val there = try {
                backend.putOnClubWishlist(clubId, copy.bookId)
                mine.load()
                true
            } catch (e: BackendError) {
                e.isUnsure && mine.refresh()?.any { it.id == shelfId && copy.id in it.books } == true
            }
            if (!there && shelfId != null) parts.notes.show("It's on Want to read, but not on the shelf you brought. Pick that under “Add to shelf…”.")
            wishes.ask { backend.wishesInCommon(clubId) }
        }
    }
}

/** What at least [least] of the people who are [here] want, most of them first. */
internal fun List<Wish>.sharedBy(here: Set<String>, least: Int = 2): List<Wish> =
    map { wish -> if (wish.wantedBy.all { it in here }) wish else wish.copy(wantedBy = wish.wantedBy.filter { it in here }) }.filter { it.wantedBy.size >= least }.sortedByDescending { it.wantedBy.size }
