package live.bookworms.app.clubs

import androidx.lifecycle.ViewModel
import androidx.lifecycle.viewModelScope
import java.time.ZoneId
import kotlinx.coroutines.async
import kotlinx.coroutines.coroutineScope
import kotlinx.coroutines.flow.Flow
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.flow.emptyFlow
import kotlinx.coroutines.flow.filterNotNull
import kotlinx.coroutines.launch
import kotlinx.coroutines.sync.Mutex
import kotlinx.coroutines.sync.withLock
import kotlinx.serialization.Serializable
import live.bookworms.app.data.Backend
import live.bookworms.app.data.BackendError
import live.bookworms.app.data.Club
import live.bookworms.app.data.ClubCareBackend
import live.bookworms.app.data.LastPick
import live.bookworms.app.data.Meeting
import live.bookworms.app.data.SavedCopies
import live.bookworms.app.data.ShelfRow
import live.bookworms.app.friends.Ticks
import live.bookworms.app.library.Old
import live.bookworms.app.library.Outcome
import live.bookworms.app.library.unlessOffline
import live.bookworms.rules.ClubGoal
import live.bookworms.rules.ClubPlace
import live.bookworms.rules.ClubRoom
import live.bookworms.rules.Conversation
import live.bookworms.rules.Quest
import live.bookworms.rules.Race
import live.bookworms.rules.Superlatives
import live.bookworms.rules.VoteTurn

/**
 * A club's page as it's known: [club] is null until then. [gone]: it was deleted, or you aren't in
 * it. The [places] are where everybody is in its book who lets you know, and [room] is what the
 * club has read. They're null while nobody could be asked. [reports] is how many wait, as far as
 * that's known, and none for who doesn't run it. [fresh] is how many comments are new to you, by the club's books.
 * The [meetings] still to come are as they were asked for at [meetingsAt] (Ticks), and null while they couldn't be.
 * The [numbers] are of what it decides and has together, [pick] is what won its last vote, [quests] what it does and did together, and [goal] how far it is with what it wants to read, as far as that's known. The [titles] its members hold are never kept on the phone.
 */
data class KnownClub(val club: Club? = null, val places: List<ClubPlace>? = null, val room: ClubRoom? = null, val gone: Boolean = false, val old: Old? = null, val reports: Int = 0, val fresh: Map<String, Int> = emptyMap(), val meetings: List<Meeting>? = null, val meetingsAt: Long = 0, val numbers: ClubNumbers = ClubNumbers(), val pick: LastPick? = null, val quests: List<Quest>? = null, val goal: GoalLine? = null, val titles: Superlatives? = null)

/** A club's goal for a [year], and how far all of it is. Without one there's none set. Who added what isn't in it. */
@Serializable
data class GoalLine(val year: Int, val goal: ClubGoal.Goal? = null)

/** How many polls are open, how many books several of its members want, how many brought a list, what its [vote] asks of you, how many [free] books its library has, and how its [chat] stands. Each is null until somebody could say. */
@Serializable
data class ClubNumbers(val openPolls: Int? = null, val inCommon: Int? = null, val lists: Int? = null, val vote: ClubTurn? = null, val free: Int? = null, val chat: ClubChat? = null)

/** Its [chat] as you have it. Null when the club has switched it off. */
@Serializable
data class ClubChat(val chat: Conversation?)

/** Its [open] vote. Null when none is. */
@Serializable
data class ClubTurn(val open: VoteTurn?)

/** Who read how much this week, most first. Null until it has been asked once. [old] when the last try failed. */
data class Board(val weeks: List<Race.Week>? = null, val old: Old? = null)

/** What's kept on the phone of it, all in one place so that all of it goes at once. */
@Serializable
internal data class ClubCopy(val club: Club, val places: List<ClubPlace>? = null, val room: ClubRoom? = null, val meetings: List<Meeting>? = null, val numbers: ClubNumbers = ClubNumbers(), val pick: LastPick? = null, val quests: List<Quest>? = null, val goal: GoalLine? = null)

/** A club, the same one for every page and sheet that's about it. It opens with what this phone last saw of it, and with nothing once you were out of it. Who you [blocked] doesn't count in its numbers. [chats] are those you read or mute on their own pages. */
class ClubModel(
    private val backend: Backend, private val store: ClubStore, private val copies: SavedCopies, private val userId: String, private val clubId: String,
    private val blocked: () -> Set<String> = { emptySet() }, chats: Flow<Conversation> = emptyFlow(), private val zone: () -> ZoneId = ZoneId::systemDefault,
) : ViewModel() {
    private val now = MutableStateFlow(KnownClub())
    val page: StateFlow<KnownClub> = now.asStateFlow()

    private val weeks = MutableStateFlow(Board())
    val board: StateFlow<Board> = weeks.asStateFlow()

    private val copy = ClubStore.pageOf(clubId)

    /** One question at a time, so what you may see is never what you could see before. */
    private val turn = Mutex()

    /** How often your clubs said you're out of it. What was asked before that isn't yours to see. */
    private var outs = 0

    init {
        viewModelScope.launch {
            var inIt = false
            store.lists.filterNotNull().collect { yours ->
                val was = inIt
                inIt = yours.clubs.any { it.id == clubId }
                if (was && !inIt) {
                    outs++
                    now.value = KnownClub(gone = true)
                    weeks.value = Board()
                }
            }
        }
        viewModelScope.launch {
            chats.collect { left ->
                // After what's being asked, which may not know of it yet.
                turn.withLock {
                    val known = now.value
                    val chat = known.numbers.chat?.chat
                    if (chat?.id == left.id) stands(known.copy(numbers = known.numbers.copy(chat = ClubChat(chat.copy(unread = left.unread, muted = left.muted)))))
                }
            }
        }
    }

    /** Whether you may see what was said last in its [chat]. What's known may be from before you blocked them. */
    internal fun shows(chat: Conversation): Boolean = chat.last?.author?.id !in blocked()

    /** Each time the page comes up. */
    suspend fun load() = viewModelScope.launch {
        turn.withLock {
            if (now.value.gone) now.value = KnownClub()
            if (now.value == KnownClub()) copies.read(userId, copy, ClubCopy.serializer())?.let { now.value = KnownClub(it.club, it.places, it.room, meetings = it.meetings, numbers = it.numbers, pick = it.pick, quests = it.quests, goal = it.goal) }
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

    /** When you were in the discussions of its books (Ticks). What was asked before that doesn't know of it. */
    private val visits = HashMap<String, Long>()

    /** You changed when it meets, and the database said yes. Who comes is still as it was asked for. */
    internal suspend fun meets(change: (List<Meeting>) -> List<Meeting>) = viewModelScope.launch {
        turn.withLock { now.value.let { known -> known.meetings?.let { stands(known.copy(meetings = change(it))) } } }
    }.join()

    /** You were in the discussion of one of its books, so nothing there is new. */
    fun seen(clubBookId: String) {
        visits[clubBookId] = Ticks.next()
        now.value = now.value.copy(fresh = now.value.fresh - clubBookId)
    }

    private suspend fun ask() {
        val before = outs
        val at = Ticks.next()
        val club = try {
            backend.club(clubId)
        } catch (e: BackendError) {
            if (outs == before) now.value = now.value.copy(old = e.old)
            return
        }
        if (outs != before) return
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
            val reports = async { if (club.role.isAdmin) beside(was.reports) { backend.openReports(clubId) } else 0 }
            val meetings = async { tried(was.meetings to was.meetingsAt) { backend.comingMeetings(clubId) to at } }
            val here = club.members.map { it.userId }.toSet() - blocked()
            val polls = async { beside(was.numbers.openPolls) { backend.openPolls(clubId) } }
            val wishes = async { beside(was.numbers.inCommon) { backend.wishesInCommon(clubId).sharedBy(here).size } }
            val lists = async { beside(was.numbers.lists) { backend.broughtLists(clubId).count { it.userId in here } } }
            val vote = async { beside(was.numbers.vote) { ClubTurn(backend.roundTurn(clubId)) } }
            val free = async { beside(was.numbers.free) { backend.libraryCount(clubId) } }
            val chat = async { beside(was.numbers.chat) { ClubChat(backend.clubChat(clubId)) } }
            val pick = async { beside(was.pick) { backend.lastPick(clubId) } }
            val quests = async { beside(was.quests) { backend.clubQuests(clubId) } }
            val goal = async { beside(was.goal) { backend.clubGoal(clubId)?.let { GoalLine(it.year, it.goal) } } }
            val titles = async { beside(was.titles) { backend.clubSuperlatives(clubId) } }
            val news = async { beside(was.fresh) { backend.newComments(clubId) } }
            val places = tried(was.places) { club.current?.let { backend.clubPlaces(it.id) }.orEmpty() }
            val (coming, askedAt) = meetings.await()
            val fresh = KnownClub(club, places, room.await(), meetings = coming, meetingsAt = askedAt, reports = reports.await(), fresh = news.await().filterKeys { (visits[it] ?: 0) < at }, numbers = ClubNumbers(polls.await(), wishes.await(), lists.await(), vote.await(), free.await(), chat.await()), pick = pick.await(), quests = quests.await(), goal = goal.await(), titles = titles.await())
            if (outs == before) stands(fresh.copy(old = failed?.old))
        }
    }

    /** How much waits or is new. The page isn't out of date for not knowing. */
    private suspend fun <T> beside(before: T, ask: suspend () -> T): T = try {
        ask()
    } catch (_: BackendError) {
        before
    }

    /** What of it still holds for the [club] as it is now. */
    private fun KnownClub.of(club: Club): KnownClub {
        val here = club.members.mapTo(HashSet()) { it.userId }
        val same = this.club?.current?.book?.id == club.current?.book?.id
        return KnownClub(club, places?.filter { it.userId in here }.takeIf { same }, room?.let { room -> room.copy(members = room.members.filterKeys(here::contains)) }, reports = if (club.role.isAdmin) reports else 0, fresh = fresh, meetings = meetings, meetingsAt = meetingsAt, numbers = numbers, pick = pick, quests = quests, goal = goal, titles = titles)
    }

    private suspend fun stands(known: KnownClub) {
        now.value = known
        copies.write(userId, copy, ClubCopy.serializer(), ClubCopy(known.club ?: return, known.places, known.room, known.meetings, known.numbers, known.pick, known.quests, known.goal))
    }

    private val BackendError.old get() = if (isOffline) Old.Offline else Old.Failed
}

/** Saves a change to it. [done] is whether the club is that way already. [becomes] is what it is once it's saved, whether or not it can be asked. [refused] is the database's no, for what the club is now. */
internal suspend fun ClubModel.saved(clubs: ClubStore, failed: String, refused: (Club) -> String, done: (Club) -> Boolean, becomes: (Club) -> Club, save: suspend () -> Unit): Outcome {
    try {
        save()
        changed(becomes)
    } catch (e: BackendError) {
        load()
        val now = page.value
        // You aren't in it anymore, which is said already.
        if (now.gone) return Outcome.Busy
        if (now.old != null || now.club?.let(done) != true) return Outcome.Failed((if (e.code == ClubCareBackend.NOT_YOURS && now.club != null) refused(now.club) else failed).unlessOffline(e))
    }
    clubs.load(force = true)
    return Outcome.Saved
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
