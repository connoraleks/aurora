package live.bookworms.app.clubs

import androidx.lifecycle.ViewModel
import androidx.lifecycle.viewModelScope
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.flow.update
import kotlinx.coroutines.launch
import live.bookworms.app.book.reported
import live.bookworms.app.data.Club
import live.bookworms.app.data.ClubCareBackend
import live.bookworms.app.data.ClubMember
import live.bookworms.app.data.ClubSwitch
import live.bookworms.app.library.Notes
import live.bookworms.app.library.Old
import live.bookworms.app.library.Outcome
import live.bookworms.app.library.outlasting
import live.bookworms.rules.ClubRole
import live.bookworms.rules.ReportReason
import live.bookworms.rules.Words

/**
 * Looks after a club: its name, what's switched on in it and who is in it, and gets you out of it. What it is now is
 * on its [page], which every change is on once the database said yes. After a no, or no answer at
 * all, the club is asked again first: somebody else may have changed it, or what you are in it.
 */
class ClubCare(private val backend: ClubCareBackend, private val clubs: ClubStore, val page: ClubModel, private val clubId: String, private val me: String, val notes: Notes) : ViewModel() {
    private val switches = ClubSwitches(backend, clubId)

    /** What's switched on in it. One isn't in it until that's known, and none for who doesn't run it. */
    val switched: StateFlow<Map<ClubSwitch, Boolean>> = switches.on

    /** The switches couldn't be asked about. */
    val trouble: StateFlow<Old?> = switches.trouble

    private val going = MutableStateFlow<Set<String>>(emptySet())

    /** Who is being changed. You are while you leave, or delete it. */
    val changing: StateFlow<Set<String>> = going.asStateFlow()

    suspend fun load() = viewModelScope.launch {
        page.load()
        if (page.page.value.club?.role?.isAdmin == true) switches.ask()
    }.join()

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

    // What's switched on

    suspend fun switch(which: ClubSwitch, on: Boolean): Outcome = viewModelScope.outlasting(notes) { switches.set(which, on) { page.load() } }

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

    private suspend fun change(failed: String, refused: String, done: (Club) -> Boolean, becomes: (Club) -> Club, save: suspend () -> Unit): Outcome = page.saved(clubs, failed, { refused }, done, becomes, save)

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
