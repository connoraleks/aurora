package live.bookworms.rules

import kotlinx.serialization.Serializable

/** Where a member is in the club's book. Of somebody whose reading you may not see there's none. */
@Serializable
data class ClubPlace(val userId: String, val percent: Double, val finished: Boolean = false)

/** What a club's cards and its page say (src/domain/club-cards.ts, club-hub.ts and club-invites.ts). */
object ClubWords {
    const val INVITE_GONE = "That invite isn't open any more."

    fun members(count: Int): String = Words.counted(count, "member")

    fun newComments(count: Int): String = if (count <= 0) "No new comments" else "$count new ${if (count == 1) "comment" else "comments"}"

    /** Null when the club's book isn't in your library. */
    fun yours(percent: Double?): String = when {
        percent == null -> "You haven't started"
        percent >= 100 -> "You finished"
        else -> "You ${Percent.text(percent)}"
    }

    fun average(percent: Double?, readers: Int): String? = if (percent == null || readers == 0) null else "Club average ${Percent.amount(percent)}%"

    /** The open round for its next book. */
    fun round(voting: Boolean, nominations: Int): String = when {
        voting -> "Voting is open: $nominations ${if (nominations == 1) "nomination" else "nominations"}"
        nominations == 0 -> "Taking nominations for the next book"
        else -> "Taking nominations: $nominations so far"
    }

    /** "Ana invited you · 4 members · reading Piranesi" */
    fun invitation(inviter: String?, members: Int, book: String?): String =
        listOfNotNull(inviter?.let { "$it invited you" } ?: "You're invited", "$members ${if (members == 1) "member" else "members"}", book?.let { "reading $it" }).joinToString(" · ")

    fun declined(club: String): String = "Declined. $club can invite you again in a week."

    /** "You're at 42% · Ana leads at 71%" */
    fun standing(places: List<ClubPlace>, me: String?, name: (userId: String) -> String): String {
        val leader = places.maxByOrNull { it.percent } ?: return "Nobody has logged progress yet"
        val first = Percent.whole(leader.percent)
        val theirs = if (first >= 100) "${name(leader.userId)} has finished" else "${name(leader.userId)} leads at $first%"
        val mine = Percent.whole((places.find { it.userId == me } ?: return theirs).percent)
        val yours = if (mine >= 100) "You've finished" else "You're at $mine%"
        return when {
            mine < first -> "$yours · $theirs"
            places.size > 1 && mine < 100 -> "You're in the lead at $mine%"
            else -> yours
        }
    }
}
