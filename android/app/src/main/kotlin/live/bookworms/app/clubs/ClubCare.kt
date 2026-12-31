package live.bookworms.app.clubs

import androidx.lifecycle.ViewModel
import androidx.lifecycle.viewModelScope
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.flow.update
import kotlinx.coroutines.launch
import live.bookworms.app.book.reported
import live.bookworms.app.data.BackendError
import live.bookworms.app.data.Club
import live.bookworms.app.data.ClubCareBackend
import live.bookworms.app.data.ClubMember
import live.bookworms.app.library.Notes
import live.bookworms.app.library.Old
import live.bookworms.app.library.Outcome
import live.bookworms.app.library.outlasting
import live.bookworms.app.library.unlessOffline
import live.bookworms.rules.ClubRole
import live.bookworms.rules.ReportReason
import live.bookworms.rules.Words

/**
 * Looks after a club: its name, its chat and who is in it, and gets you out of it. What it is now is
 * on its [page], which every change is on once the database said yes. After a no, or no answer at
 * all, the club is asked again first: somebody else may have changed it, or what you are in it.
 */
class ClubCare(private val backend: ClubCareBackend, private val clubs: ClubStore, val page: ClubModel, private val clubId: String, private val me: String, private val notes: Notes) : ViewModel() {
    private val switched = MutableStateFlow<Boolean?>(null)

    /** Whether it has its chat. Null until that's known, and for who doesn't run it. */
    val chat: StateFlow<Boolean?> = switched.asStateFlow()

    private val couldnt = MutableStateFlow<Old?>(null)

    /** The chat couldn't be asked about. */
    val trouble: StateFlow<Old?> = couldnt.asStateFlow()

    private val going = MutableStateFlow<Set<String>>(emptySet())

    /** Who is being changed. You are while you leave, or delete it. */
    val changing: StateFlow<Set<String>> = going.asStateFlow()

    suspend fun load() = viewModelScope.launch {
        page.load()
        if (page.page.value.club?.role?.isAdmin == true && !switching) askChat()
    }.join()

    /** False when it can't be asked. */
    private suspend fun askChat(): Boolean = try {
        val before = switches
        val on = backend.clubChat(clubId)
        // Unless you switched it since.
        if (switches == before) {
            had = on
            if (!switching) switched.value = on
        }
        couldnt.value = null
        true
    } catch (e: BackendError) {
        couldnt.value = if (e.isOffline) Old.Offline else Old.Failed
        false
    }

    // What it's called

    suspend fun describe(name: String, description: String): Outcome {
        val called = name.trim()
        val about = description.trim()
        problem(called, about)?.let { return Outcome.Failed(it) }
        return viewModelScope.outlasting(notes) {
            change(
                NOT_SAVED, "Only the owner and admins can change the club.", { it.name == called && it.description.orEmpty() == about }, { it.copy(name = called, description = about.ifEmpty { null }) },
            ) { backend.describeClub(clubId, called, about.ifEmpty { null }) }
        }
    }

    // Its chat

    /** As the club has it. */
    private var had: Boolean? = null

    /** How often you did. */
    private var switches = 0
    private var switching = false

    /** Moves the switch at once. Of quick taps the last one counts. */
    suspend fun setChat(on: Boolean): Outcome {
        switched.value = on
        switches++
        if (switching) return Outcome.Busy
        switching = true
        return viewModelScope.outlasting(notes) {
            try {
                while (switched.value != had) {
                    val to = checkNotNull(switched.value)
                    try {
                        backend.setClubChat(clubId, to)
                        had = to
                    } catch (e: BackendError) {
                        val before = switches
                        if (e.isUnsure && askChat()) {
                            // Switched again meanwhile: that's sent whatever became of this one.
                            if (switches != before) had = null
                            if (had == null || had == to) continue
                        }
                        switched.value = had
                        if (e.code == ClubCareBackend.NOT_YOURS) page.load()
                        return@outlasting Outcome.Failed((if (e.code == ClubCareBackend.NOT_YOURS) "Only the owner and admins can switch the chat on or off." else NOT_SAVED).unlessOffline(e))
                    }
                }
                Outcome.Saved
            } finally {
                switching = false
            }
        }
    }

    // Who is in it

    suspend fun setRole(member: ClubMember, role: ClubRole): Outcome = one(member.userId) {
        change("Couldn't change that. Try again.", "Only the owner makes admins.", { it.roleOf(member) == role }, { it.with(member, role) }) { backend.setClubRole(clubId, member.userId, role) }
    }

    /** It's theirs then, and you stay as an admin. */
    suspend fun handOver(member: ClubMember): Outcome = one(member.userId) {
        change(
            "Couldn't hand over the club. Try again.", "Only the owner can hand over the club.", { it.roleOf(member) == ClubRole.Owner },
            { club -> club.copy(role = ClubRole.Admin, members = club.members.map { if (it.userId == me) it.copy(role = ClubRole.Admin) else it }).with(member, ClubRole.Owner) },
        ) { backend.handOverClub(clubId, member.userId) }
    }

    suspend fun takeOut(member: ClubMember): Outcome = one(member.userId) {
        change(
            "Couldn't remove them. Try again.", "You can't remove them.", { it.roleOf(member) == null }, { club -> club.copy(members = club.members.filter { it.userId != member.userId }) },
        ) { backend.takeOutOfClub(clubId, member.userId) }
    }

    private fun Club.roleOf(member: ClubMember) = members.find { it.userId == member.userId }?.role
    private fun Club.with(member: ClubMember, role: ClubRole) = copy(members = members.map { if (it.userId == member.userId) it.copy(role = role) else it })

    private suspend fun one(id: String, work: suspend () -> Outcome): Outcome {
        if (id in going.value) return Outcome.Busy
        going.update { it + id }
        return viewModelScope.outlasting(notes) {
            try {
                work()
            } finally {
                going.update { it - id }
            }
        }
    }

    /** [done] is whether the club is that way already. [becomes] is what it is once it's saved, whether or not it can be asked. */
    private suspend fun change(failed: String, refused: String, done: (Club) -> Boolean, becomes: (Club) -> Club, save: suspend () -> Unit): Outcome {
        try {
            save()
            page.changed(becomes)
        } catch (e: BackendError) {
            page.load()
            val now = page.page.value
            // You aren't in it anymore, which is said already.
            if (now.gone) return Outcome.Busy
            if (now.old != null || now.club?.let(done) != true) return Outcome.Failed((if (e.code == ClubCareBackend.NOT_YOURS) refused else failed).unlessOffline(e))
        }
        clubs.load(force = true)
        return Outcome.Saved
    }

    // Out of it

    suspend fun leave(): Outcome = out(clubs::leave)

    /** For everyone. */
    suspend fun delete(): Outcome = out(clubs::delete)

    private suspend fun out(way: suspend (Club) -> Outcome): Outcome {
        val club = page.page.value.club ?: return Outcome.Busy
        return one(me) { way(club).also { if (it is Outcome.Failed) page.load() } }
    }

    /** To the people who run Book Worms. */
    suspend fun report(reason: ReportReason, details: String): Outcome = reported { backend.reportClub(clubId, reason, details) }

    companion object {
        private const val NOT_SAVED = "Couldn't save. Try again."

        /** As long as the database keeps them. */
        const val LONGEST_NAME = 80
        const val LONGEST_ABOUT = 1_000

        /** What keeps a club from being called this, or null. Both without spaces around them. */
        private fun problem(name: String, about: String): String? = when {
            name.isEmpty() -> "Give your club a name."
            name.length > LONGEST_NAME -> tooLong(name)
            about.length > LONGEST_ABOUT -> "That's ${Words.counted(about.length, "character")}. The description can have ${Words.formatCount(LONGEST_ABOUT)}."
            else -> null
        }

        fun tooLong(name: String) = "That's ${Words.counted(name.length, "character")}. A club's name can have $LONGEST_NAME."
    }
}
