package live.bookworms.app.clubs

import androidx.lifecycle.ViewModel
import androidx.lifecycle.viewModelScope
import java.time.ZoneId
import kotlinx.coroutines.async
import kotlinx.coroutines.coroutineScope
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.launch
import kotlinx.coroutines.sync.Mutex
import kotlinx.coroutines.sync.withLock
import kotlinx.serialization.Serializable
import live.bookworms.app.data.Backend
import live.bookworms.app.data.BackendError
import live.bookworms.app.data.Club
import live.bookworms.app.data.SavedCopies
import live.bookworms.app.data.ShelfRow
import live.bookworms.app.library.Old
import live.bookworms.rules.ClubPlace
import live.bookworms.rules.ClubRoom
import live.bookworms.rules.Race

/**
 * A club's page as it's known: [club] is null until then. [gone]: it was deleted, or you aren't in
 * it. The [places] are where everybody is in its book who lets you know, and [room] is what the
 * club has read. They're null while nobody could be asked. [reports] is how many wait, as far as
 * that's known, and none for who doesn't run it.
 */
data class KnownClub(val club: Club? = null, val places: List<ClubPlace>? = null, val room: ClubRoom? = null, val gone: Boolean = false, val old: Old? = null, val reports: Int = 0)

/** Who read how much this week, most first. Null until it has been asked once. [old] when the last try failed. */
data class Board(val weeks: List<Race.Week>? = null, val old: Old? = null)

/** What's kept on the phone of it, all in one place so that all of it goes at once. */
@Serializable
internal data class ClubCopy(val club: Club, val places: List<ClubPlace>? = null, val room: ClubRoom? = null)

/** A club's page. It opens with what this phone last saw of it. */
class ClubModel(
    private val backend: Backend, private val store: ClubStore, private val copies: SavedCopies, private val userId: String, private val clubId: String, private val zone: () -> ZoneId = ZoneId::systemDefault,
) : ViewModel() {
    private val now = MutableStateFlow(KnownClub())
    val page: StateFlow<KnownClub> = now.asStateFlow()

    private val weeks = MutableStateFlow(Board())
    val board: StateFlow<Board> = weeks.asStateFlow()

    private val copy = ClubStore.pageOf(clubId)

    /** One question at a time, so what you may see is never what you could see before. */
    private val turn = Mutex()

    /** Each time the page comes up. */
    suspend fun load() = viewModelScope.launch {
        turn.withLock {
            if (now.value == KnownClub()) copies.read(userId, copy, ClubCopy.serializer())?.let { now.value = KnownClub(it.club, it.places, it.room) }
            ask()
        }
        // Your clubs close what's open of one you aren't in anymore, and say so.
        if (now.value.gone) store.load(force = true)
    }.join()

    /** Who read most this week, for the page that shows it. A week is never kept: it's another one soon. */
    suspend fun loadBoard() = viewModelScope.launch {
        weeks.value = try {
            Board(Race.ranked(backend.clubWeeks(clubId, zone())))
        } catch (e: BackendError) {
            weeks.value.copy(old = e.old)
        }
    }.join()

    /** Once more, because somebody asked. */
    fun again() {
        viewModelScope.launch { load() }
    }

    /** You changed it, and the database said yes. It's so also when the club can't be asked now. */
    suspend fun changed(change: (Club) -> Club) = viewModelScope.launch {
        turn.withLock {
            now.value.club?.let { stands(now.value.of(change(it))) }
            ask()
        }
    }.join()

    private suspend fun ask() {
        val club = try {
            backend.club(clubId)
        } catch (e: BackendError) {
            now.value = now.value.copy(old = e.old)
            return
        }
        if (club == null) {
            now.value = KnownClub(gone = true)
            copies.remove(userId, copy)
            return
        }
        val was = now.value.of(club)
        // Who left goes before anything else is asked. The first time all of it comes at once, so nothing on the page moves.
        if (now.value.club != null) stands(was)
        coroutineScope {
            var failed: BackendError? = null
            suspend fun <T> tried(before: T, ask: suspend () -> T): T = try {
                ask()
            } catch (e: BackendError) {
                failed = e
                before
            }
            val room = async { tried(was.room) { backend.clubRoom(clubId, zone()) } }
            val reports = async { if (club.role.isAdmin) waiting(was.reports) else 0 }
            val places = tried(was.places) { club.current?.let { backend.clubPlaces(it.book.id, club.members.map { member -> member.userId }) }.orEmpty() }
            val fresh = KnownClub(club, places, room.await(), reports = reports.await())
            stands(fresh.copy(old = failed?.old))
        }
    }

    /** How many reports wait. The page isn't out of date for not knowing. */
    private suspend fun waiting(before: Int): Int = try {
        backend.openReports(clubId)
    } catch (_: BackendError) {
        before
    }

    /** What of it still holds for the [club] as it is now. */
    private fun KnownClub.of(club: Club): KnownClub {
        val here = club.members.mapTo(HashSet()) { it.userId }
        val same = this.club?.current?.book?.id == club.current?.book?.id
        return KnownClub(club, places?.filter { it.userId in here }.takeIf { same }, room?.let { room -> room.copy(members = room.members.filterKeys(here::contains)) }, reports = if (club.role.isAdmin) reports else 0)
    }

    private suspend fun stands(known: KnownClub) {
        now.value = known
        copies.write(userId, copy, ClubCopy.serializer(), ClubCopy(known.club ?: return, known.places, known.room))
    }

    private val BackendError.old get() = if (isOffline) Old.Offline else Old.Failed
}

/** The same with your own place as your library has it ([row] is your copy), which knows it first. */
internal fun List<ClubPlace>.withYours(me: String, row: ShelfRow?): List<ClubPlace> {
    val yours = when {
        row == null || row.status == "want_to_read" && row.percent <= 0 -> null
        row.status == "finished" -> ClubPlace(me, 100.0, finished = true)
        else -> ClubPlace(me, row.percent)
    }
    return filter { it.userId != me } + listOfNotNull(yours)
}
