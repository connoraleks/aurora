package live.bookworms.rules

import java.util.Locale
import kotlinx.serialization.SerialName
import kotlinx.serialization.Serializable

/** Where a member is in the club's book. Of somebody whose reading you may not see there's none. */
@Serializable
data class ClubPlace(val userId: String, val percent: Double, val finished: Boolean = false, val weekAgo: Double = percent)

/** Whether somebody can be invited to a club, and if not, why: said beside their name. */
@Serializable
enum class InviteState(val label: String?) {
    @SerialName("can_invite") CanInvite(null),
    @SerialName("member") Member("In the club"),
    @SerialName("invited") Invited("Invited"),
    @SerialName("declined") Declined("Declined recently"),
    @SerialName("unavailable") Unavailable("Not taking invites");

    companion object {
        /** One this app doesn't know yet is a reason not to. */
        fun of(key: String): InviteState = entries.find { serializer().descriptor.getElementName(it.ordinal) == key } ?: Unavailable
    }
}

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

    /** The way to it. */
    fun roundAction(voting: Boolean): String = if (voting) "Vote" else "Nominate"

    /** The tile of the vote: where the open one is. */
    fun vote(open: VoteTurn?): String = when {
        open == null -> "None open"
        open.voting -> "Voting is open"
        else -> "Nominations open"
    }

    /** "Ana invited you · 4 members · reading Piranesi" */
    fun invitation(inviter: String?, members: Int, book: String?): String =
        listOfNotNull(inviter?.let { "$it invited you" } ?: "You're invited", "$members ${if (members == 1) "member" else "members"}", book?.let { "reading $it" }).joinToString(" · ")

    fun declined(club: String): String = "Declined. $club can invite you again in a week."

    /** Why the database didn't let you invite somebody, by what it [said]. */
    fun inviteRefused(said: String?): String {
        val why = said.orEmpty().lowercase(Locale.ROOT)
        return when {
            "already in this club" in why -> "They're already in this club."
            "already invited" in why -> "They already have an invite waiting."
            "declined recently" in why -> "They declined recently. You can invite them again in a few days."
            "too many invites" in why -> "That's a lot of invites for one day. Try again tomorrow."
            "only club admins" in why -> "Only club admins can invite people."
            "can't invite" in why -> "You can't invite this person."
            else -> "Couldn't send that invite. Try again."
        }
    }

    /** For who runs it, while a report is open. */
    fun reports(open: Int): String = "$open ${if (open == 1) "report" else "reports"} to look at"

    /** What was said [last] in its chat, or a word to begin. */
    fun chat(last: String?): String = last ?: "Say hello"

    fun polls(open: Int): String = if (open > 0) "$open open" else "None open"

    /** How many free books everyone in the club can open. */
    fun library(free: Int): String = if (free > 0) Words.counted(free, "free book") else "Free books"

    /** How many books several want. With none yet, how many brought a [list][lists]. */
    fun wishlists(inCommon: Int, lists: Int): String = when {
        inCommon > 0 -> "$inCommon in common"
        lists > 0 -> Words.counted(lists, "list")
        else -> "Bring yours"
    }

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
