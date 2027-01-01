package live.bookworms.app.clubs

import androidx.lifecycle.ViewModel
import androidx.lifecycle.viewModelScope
import java.time.Duration
import java.time.Instant
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.SharingStarted
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.combine
import kotlinx.coroutines.flow.distinctUntilChanged
import kotlinx.coroutines.flow.map
import kotlinx.coroutines.flow.stateIn
import kotlinx.coroutines.flow.update
import kotlinx.coroutines.launch
import live.bookworms.app.book.reported
import live.bookworms.app.data.Backend
import live.bookworms.app.data.BackendError
import live.bookworms.app.data.ClubCareBackend
import live.bookworms.app.data.Meeting
import live.bookworms.app.data.MeetingPlan
import live.bookworms.app.data.MeetingsBackend
import live.bookworms.app.data.Rsvp
import live.bookworms.app.friends.FriendLists
import live.bookworms.app.friends.FriendStore
import live.bookworms.app.friends.Tapped
import live.bookworms.app.friends.Taps
import live.bookworms.app.friends.Ticks
import live.bookworms.app.library.BookActions
import live.bookworms.app.library.Notes
import live.bookworms.app.library.Old
import live.bookworms.app.library.Outcome
import live.bookworms.app.library.outlasting
import live.bookworms.app.library.unlessOffline
import live.bookworms.rules.Coming
import live.bookworms.rules.MeetingTimes
import live.bookworms.rules.Person
import live.bookworms.rules.ReportReason

/**
 * A club's meetings as they're known, with your answers as you gave them: those that are [coming] or
 * have just begun, soonest first, and those that are over ([past]), the latest first. Both are null
 * until then. [others] are those looked for one by one, null when they aren't there. [old] and
 * [pastOld] when the last try to ask failed, [missed] for one of the others.
 */
data class KnownMeetings(
    val coming: List<Meeting>? = null, val past: List<Meeting>? = null, val others: Map<String, Meeting?> = emptyMap(),
    val old: Old? = null, val pastOld: Old? = null, val missed: Map<String, Old> = emptyMap(),
) {
    fun find(id: String): Meeting? = coming?.find { it.id == id } ?: others[id] ?: past?.find { it.id == id }

    /** It was called off, or you may not see it. */
    fun isGone(id: String): Boolean = id in others && find(id) == null

    /** Why there's nothing to say about it. */
    fun troubleWith(id: String): Old? = missed[id].takeIf { find(id) == null }
}

/**
 * When a club meets, the same for every page that says so. What's coming is the [club]'s, asked and
 * kept with it. Whoever you blocked counts without a name from that moment on. Your answer shows at once and goes back when it didn't save. The members are told of a
 * meeting, so one is planned only once, also when the answer gets lost.
 */
class MeetingsModel(
    private val backend: Backend, private val club: ClubModel, private val clubs: ClubStore, private val friends: FriendStore, private val clubId: String, private val me: String, val notes: Notes, val now: () -> Instant = Instant::now,
) : ViewModel() {
    /** Something the database said, asked for [at] that time (Ticks). */
    private data class Said<T>(val what: T, val at: Long)

    private data class Apart(val past: Said<List<Meeting>>? = null, val pastOld: Old? = null, val others: Map<String, Said<Meeting?>> = emptyMap(), val missed: Map<String, Old> = emptyMap())

    private val apart = MutableStateFlow(Apart())
    private val laid = MutableStateFlow(emptyMap<String, Tapped<Coming?>>())

    val page: StateFlow<KnownMeetings> = combine(club.page, apart, laid, friends.lists, ::together).stateIn(viewModelScope, SharingStarted.Eagerly, KnownMeetings())

    /** What's known right now. The [page] hears of it a moment later. */
    private val known get() = together(club.page.value, apart.value, laid.value, friends.lists.value)

    private fun together(known: KnownClub, apart: Apart, laid: Map<String, Tapped<Coming?>>, lists: FriendLists?): KnownMeetings {
        val you = known.club?.members?.find { it.userId == me }?.person
        val blocked = lists?.blocked.orEmpty().mapTo(HashSet()) { it.id }
        fun Meeting.as_(at: Long) = (laid[id]?.takeIf { it.isNewerThan(at) }?.let { with(it.to, you) } ?: this).without(blocked)
        val since = now().minus(STILL_ON)
        return KnownMeetings(
            known.meetings?.filter { meeting -> MeetingTimes.moment(meeting.at)?.let { it >= since } != false }?.map { it.as_(known.meetingsAt) },
            apart.past?.let { past -> past.what.map { it.as_(past.at) } }, apart.others.mapValues { (_, one) -> one.what?.as_(one.at) }, known.old, apart.pastOld, apart.missed,
        )
    }

    /** How often you were put out of the club. What was asked before that isn't yours to see. */
    private var outs = 0

    init {
        viewModelScope.launch {
            club.page.map { it.gone }.distinctUntilChanged().collect { if (it) {
                outs++
                apart.value = Apart()
            } }
        }
    }

    /** Each time a page with all of them comes up. */
    suspend fun load() = viewModelScope.launch {
        launch { club.load() }
        askPast()
    }.join()

    /** Each time a page about one comes up. */
    suspend fun open(id: String) = viewModelScope.launch { look(id) }.join()

    /** Once more, because somebody asked. */
    fun again() {
        viewModelScope.launch { load() }
    }

    private suspend fun askPast() {
        val before = outs
        val at = Ticks.next()
        try {
            val past = backend.pastMeetings(clubId)
            if (outs == before) apart.update { it.copy(past = Said(past, at), pastOld = null) }
        } catch (e: BackendError) {
            if (outs == before) apart.update { it.copy(pastOld = e.old) }
        }
    }

    /** What's coming is known with the club. Any other is asked for by itself, and so is one the club still has that began long ago. */
    private suspend fun look(id: String) {
        club.load()
        if (known.coming?.any { it.id == id } == true) return apart.update { it.copy(missed = it.missed - id) }
        val before = outs
        val at = Ticks.next()
        try {
            val one = backend.meeting(id)
            if (outs == before) apart.update { it.copy(others = it.others + (id to Said(one, at)), missed = it.missed - id, past = it.past?.edited(id) { one }) }
        } catch (e: BackendError) {
            if (outs == before) apart.update { it.copy(missed = it.missed + (id to e.old)) }
        }
    }

    private val BackendError.old get() = if (isOffline) Old.Offline else Old.Failed

    private fun Said<List<Meeting>>.edited(id: String, change: (Meeting) -> Meeting?) = copy(what = what.mapNotNull { if (it.id == id) change(it) else it })

    // Whether you come

    private val taps = Taps<String, Coming?>(viewModelScope, notes, "Couldn't save your answer. Try again.", { id, what -> laid.update { if (what == null) it - id else it + (id to what) } }) { id, coming ->
        try {
            backend.answerMeeting(id, coming)
        } catch (e: BackendError) {
            if (e.code != ClubCareBackend.NOT_YOURS) throw e
            look(id)
            throw if (known.isGone(id)) BackendError(e.status, e.code, "It's gone", forReader = CALLED_OFF) else e
        }
    }

    /** Null takes it back. */
    fun answer(id: String, coming: Coming?) = taps.tap(id, coming)

    /** You say [coming] now, where you stood. */
    private fun Meeting.with(coming: Coming?, you: Person?): Meeting {
        val mine = coming?.let { Rsvp(me, it, you) }
        return copy(rsvps = if (mine != null && rsvps.any { it.userId == me }) rsvps.map { if (it.userId == me) mine else it } else rsvps.filter { it.userId != me } + listOfNotNull(mine))
    }

    private fun Meeting.without(blocked: Set<String>) = if (rsvps.none { it.userId in blocked }) this else copy(rsvps = rsvps.map { if (it.userId in blocked) it.copy(person = null) else it })

    // Planning

    /** A new one that's perhaps there: nobody could say. [known] were before it. */
    private data class Unsure(val form: String, val plan: MeetingPlan, val known: Set<String>)

    private var unsure: Unsure? = null
    private var busy = false

    /** Plans one, or changes the one with this [id]. Trying again from the same [form] never makes a second one, whatever was changed in between. */
    suspend fun save(id: String?, plan: MeetingPlan, form: String = ""): Outcome = one { if (id == null) schedule(plan, form) else change(id, plan) }

    private suspend fun schedule(plan: MeetingPlan, form: String): Outcome {
        unsure?.takeIf { it.form == form || it.plan == plan }?.let { first ->
            val made = when (val all = planned(first.plan)) {
                null -> return Outcome.Failed(BookActions.OFFLINE)
                else -> all.find { it.id !in first.known }
            }
            unsure = null
            if (made != null) return if (made.isSaved(plan)) Outcome.Saved.also { refresh() } else change(made.id, plan)
        }
        val before = known.run { coming.orEmpty() + past.orEmpty() }.mapTo(HashSet()) { it.id }
        try {
            zoned(plan) { backend.scheduleMeeting(clubId, it) }
        } catch (e: BackendError) {
            val all = if (e.isUnsure) planned(plan) else emptyList()
            if (all == null) unsure = Unsure(form, plan, before)
            if (all.orEmpty().none { it.id !in before }) {
                club.load()
                return Outcome.Failed((if (e.code == ClubCareBackend.NOT_YOURS) "Only club admins can schedule meetings." else NOT_SAVED).unlessOffline(e))
            }
        }
        refresh()
        return Outcome.Saved
    }

    /** The meetings that are just as in the [plan]. Null when they can't be asked. */
    private suspend fun planned(plan: MeetingPlan): List<Meeting>? = try {
        val over = if (plan.at < now()) backend.pastMeetings(clubId) else emptyList()
        (backend.comingMeetings(clubId) + over).filter { it.isSaved(plan) }
    } catch (_: BackendError) {
        null
    }

    private suspend fun change(id: String, plan: MeetingPlan): Outcome = settle(id, NOT_SAVED, "Only club admins can change meetings.", { it?.isSaved(plan) == true }, { it.by(plan) }) {
        zoned(plan) { backend.changeMeeting(clubId, id, it) }
    }

    /** Everybody's answers go with it. */
    suspend fun callOff(id: String): Outcome = one { settle(id, "Couldn't delete the meeting. Try again.", "Only club admins can delete meetings.", { it == null }, { null }) { backend.callOffMeeting(clubId, id) } }

    /** Changes one that's there. It [becomes] that also when nothing can be asked after it. [done]: whether it's so, whatever was answered. */
    private suspend fun settle(id: String, failed: String, refused: String, done: (Meeting?) -> Boolean, becomes: (Meeting) -> Meeting?, save: suspend () -> Unit): Outcome {
        try {
            save()
        } catch (e: BackendError) {
            look(id)
            val after = known
            val sure = club.page.value.old == null && id !in after.missed
            val there = after.find(id)
            if (!sure || !done(there)) return Outcome.Failed(when {
                sure && there == null -> CALLED_OFF
                sure && e.code == ClubCareBackend.NOT_YOURS -> refused
                else -> failed.unlessOffline(e)
            })
        }
        val at = Ticks.next()
        apart.update { now ->
            val one = now.others[id]
            val left = known.find(id)?.let(becomes)
            now.copy(past = now.past?.edited(id, becomes), others = if (one == null && left != null) now.others else now.others + (id to Said(left, at)))
        }
        club.meets { all -> all.mapNotNull { if (it.id == id) becomes(it) else it } }
        refresh()
        return Outcome.Saved
    }

    /** What changed shows wherever it's said. */
    private suspend fun refresh() {
        club.load()
        if (apart.value.past != null) askPast()
        clubs.load(force = true)
    }

    private suspend fun one(work: suspend () -> Outcome): Outcome {
        if (busy) return Outcome.Busy
        busy = true
        return viewModelScope.outlasting(notes) {
            try {
                work()
            } finally {
                busy = false
            }
        }
    }

    /** The phone may know a time zone that the database doesn't. The moment is the same in any. */
    private suspend fun zoned(plan: MeetingPlan, save: suspend (MeetingPlan) -> Unit) = try {
        save(plan)
    } catch (e: BackendError) {
        if (e.code != MeetingsBackend.NO_SUCH_ZONE || plan.zone == UTC) throw e
        save(plan.copy(zone = UTC))
    }

    private fun Meeting.isSaved(plan: MeetingPlan) = isAs(plan) || isAs(plan.copy(zone = UTC))

    private fun Meeting.by(plan: MeetingPlan) = copy(
        title = plan.title, at = "${plan.at}", ends = "${plan.ends}", zone = plan.zone, place = plan.place, video = plan.video, notes = plan.notes, clubBookId = plan.clubBookId,
        book = if (plan.clubBookId == clubBookId) book else club.page.value.club?.run { books + finished }?.find { it.id == plan.clubBookId }?.book,
    )

    suspend fun report(id: String, reason: ReportReason, details: String): Outcome = reported { backend.reportMeeting(id, reason, details.trim().ifEmpty { null }) }

    private companion object {
        /** As the database is asked. */
        val STILL_ON: Duration = Duration.ofHours(6)
        const val UTC = "UTC"
        const val NOT_SAVED = "Couldn't save the meeting. Try again."
        const val CALLED_OFF = "That meeting was called off."
    }
}
