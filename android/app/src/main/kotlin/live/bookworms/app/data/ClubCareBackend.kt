package live.bookworms.app.data

import java.time.Instant
import live.bookworms.rules.ClubLook
import live.bookworms.rules.ClubRole
import live.bookworms.rules.InviteState
import live.bookworms.rules.Person
import live.bookworms.rules.ReportReason
import live.bookworms.rules.RoomLook

/** Somebody who could be asked into a club. */
data class InviteOption(val person: Person, val friend: Boolean, val state: InviteState)

/** Somebody who was asked into a club and hasn't answered. */
data class PendingInvite(val id: String, val person: Person)

/** A link that lets whoever has it join, as a member or as an admin. [most] is how many it's for, null for any. One made to show a vote is [forShare]. */
data class InviteLink(val id: String, val code: String, val role: ClubRole, val expiresAt: String, val most: Int?, val used: Int, val forShare: Boolean)

enum class ReportStatus(val label: String) { Open("Open"), Handled("Handled"), Dismissed("Dismissed") }

/** What was said that somebody reported, by its own [id]. [hidden] keeps it from everybody but who runs the club, and [gone] is taken back by who said it. */
data class Reported(val id: String, val author: String, val words: String, val hidden: Boolean = false, val gone: Boolean = false, /** The club's book a comment is about. */ val clubBookId: String? = null)

/** What those who run a club switch on or off in it. */
enum class ClubSwitch { Chat, /** Every member may share what it votes on. */ Sharing, Superlatives }

/** Something a member reported in a club. [what] it was is null when you may not see it, or it's gone. [reporter] is null when their account is. */
data class ClubReport(val id: String, val kind: String, /** As it's read out, also when it's one this app doesn't know. */ val reason: String, val details: String?, val status: ReportStatus, val at: String, val reporter: String?, val what: Reported? = null, /** The meeting it's about. */ val meetingId: String? = null) {
    val isComment: Boolean get() = kind == COMMENT

    companion object {
        const val COMMENT = "comment"
        const val MESSAGE = "message"
        const val MEETING = "meeting"
    }
}

/**
 * Looking after a club. The database knows who may do what, and a change you may not make fails with
 * [NOT_YOURS], as one does to what isn't there anymore.
 */
interface ClubCareBackend {
    /** Your friends, or who goes by these [words]. */
    suspend fun inviteOptions(clubId: String, words: String? = null): List<InviteOption>

    suspend fun pendingInvites(clubId: String): List<PendingInvite>

    /** The invite's id. */
    suspend fun inviteToClub(clubId: String, userId: String): String

    suspend fun cancelInvite(id: String)

    /** Those that still work, the newest first. */
    suspend fun inviteLinks(clubId: String): List<InviteLink>

    suspend fun makeInviteLink(clubId: String, role: ClubRole, until: Instant)

    suspend fun revokeInviteLink(id: String)

    suspend fun describeClub(clubId: String, name: String, description: String?)

    /** How it's dressed: its color, its emblem and its motto. Only what's different from how it [was] is changed, so what this app can't read stays, and what another admin picked meanwhile. */
    suspend fun saveClubLook(clubId: String, look: ClubLook, was: ClubLook)

    /** How its room is decorated, and only what's different too. A keepsake you haven't earned fails with [notEarned], but for what was out already. */
    suspend fun saveClubRoom(clubId: String, look: RoomLook, was: RoomLook)

    /** What's switched on in it. */
    suspend fun clubSwitches(clubId: String): Set<ClubSwitch>

    suspend fun setClubSwitch(clubId: String, which: ClubSwitch, on: Boolean)

    suspend fun setClubRole(clubId: String, userId: String, role: ClubRole)

    /** Somebody else owns it then, and you're an admin. */
    suspend fun handOverClub(clubId: String, userId: String)

    /** Takes somebody out, or yourself. */
    suspend fun takeOutOfClub(clubId: String, userId: String)

    suspend fun deleteClub(clubId: String)

    /** For the people who run Book Worms. */
    suspend fun reportClub(clubId: String, reason: ReportReason, details: String?)

    /** How many reports wait. */
    suspend fun openReports(clubId: String): Int

    /** The open ones first, and the newest of each. */
    suspend fun clubReports(clubId: String): List<ClubReport>

    suspend fun closeReport(clubId: String, id: String, status: ReportStatus)

    /** Keeps a comment from everybody but who runs the club. */
    suspend fun hideComment(id: String)

    suspend fun hideMessage(id: String)

    companion object {
        /** The database's own word for it. */
        const val NOT_YOURS = "42501"

        /** The database refuses it with the same word. */
        val BackendError.notEarned: Boolean get() = code == NOT_YOURS && "keepsake" in message.orEmpty()
    }
}
