package live.bookworms.app.data

import java.time.ZoneId
import kotlinx.serialization.Serializable
import live.bookworms.rules.ClubLook
import live.bookworms.rules.ClubPlace
import live.bookworms.rules.ClubRole
import live.bookworms.rules.ClubRoom
import live.bookworms.rules.ClubShowing
import live.bookworms.rules.Person
import live.bookworms.rules.Race
import live.bookworms.rules.ReadWhen
import live.bookworms.rules.RoomLook
import live.bookworms.rules.SpaceBook
import live.bookworms.rules.Superlatives

/** A club you're in, and what you are to it. */
@Serializable
data class MyClub(val id: String, val name: String, val role: ClubRole, val members: Int, val description: String? = null, val look: ClubLook = ClubLook())

/** What a club is up to. Moments are as the database writes them. */
@Serializable
data class ClubCard(
    val clubId: String,
    /** What it reads now, and that book's place in the club. */
    val book: SpaceBook? = null,
    val clubBookId: String? = null,
    /** Where you are in it. Null when it isn't in your library. */
    val mine: Double? = null,
    /** Where its readers are, those you may know of. */
    val average: Double? = null,
    val readers: Int = 0,
    /** Comments you haven't seen, of those you've read far enough for. */
    val newComments: Int = 0,
    val meeting: NextMeeting? = null,
    val round: ClubRound? = null,
)

@Serializable
data class NextMeeting(val id: String, val at: String, val zone: String)

/** The open round for a club's next book. */
@Serializable
data class ClubRound(val voting: Boolean, val nominations: Int)

/** Somebody asked you into a club. [inviter] is null when their account is gone. */
@Serializable
data class ClubInvitation(val id: String, val clubId: String, val club: String, val members: Int, val description: String? = null, val book: InvitedBook? = null, val inviter: String? = null)

/** A book as it's told to somebody who isn't in the club. */
@Serializable
data class InvitedBook(val title: String, val coverUrl: String? = null)

/** What an invite's code opens, before you join. */
data class InvitePreview(val clubId: String, val name: String, val members: Int, val role: ClubRole, val look: ClubLook = ClubLook(), /** What the club votes on or has up next, for a link made to show it. */ val showing: ClubShowing? = null)

/** Somebody in a club. Without a [person] when they aren't there for you anymore. */
@Serializable
data class ClubMember(val userId: String, val role: ClubRole, val joinedAt: String, val person: Person? = null) {
    val name: String get() = person?.displayName ?: "Former member"
}

/** A book a club reads now, next, or has read, by the [id] it has there. */
@Serializable
data class ClubBook(val id: String, val book: SpaceBook, val current: Boolean, val startedAt: String? = null, val finishBy: String? = null, val favorite: Boolean = false, /** When it was finished, as far as anyone remembers. */ val read: ReadWhen = ReadWhen())

/** A club's own page. */
@Serializable
data class Club(
    val id: String,
    val name: String,
    val role: ClubRole,
    val description: String? = null,
    val look: ClubLook = ClubLook(),
    /** In the order they came. */
    val members: List<ClubMember> = emptyList(),
    /** What it reads now and next. */
    val books: List<ClubBook> = emptyList(),
    /** The one it read last first. */
    val finished: List<ClubBook> = emptyList(),
    /** How its room is decorated. */
    val room: RoomLook = RoomLook(),
) {
    val current: ClubBook? get() = books.firstOrNull { it.current }
    val upNext: List<ClubBook> get() = books.filter { !it.current }
}

/** Clubs. Only its members see one, and the database decides who that is each time. */
interface ClubsBackend {
    /** In the order you came to them. */
    suspend fun myClubs(): List<MyClub>

    /** By their clubs' ids. */
    suspend fun clubCards(): Map<String, ClubCard>

    /** Those that wait for your answer, the newest first. */
    suspend fun clubInvitations(): List<ClubInvitation>

    /** Starts one of your own. The id of it. */
    suspend fun createClub(name: String, description: String?): String

    /** Null for a code that doesn't work, or not anymore. */
    suspend fun previewInvite(code: String): InvitePreview?

    /** What it shows people who aren't in it, and whether you may share that. Null for who isn't in it. */
    suspend fun clubShowing(clubId: String): ClubShowing?

    /** The code of your link that shows it. The last one while that works for a good while yet, so asking twice is harmless. [ClubCareBackend.NOT_YOURS] when you may not. */
    suspend fun shareClubLink(clubId: String): String

    /** Joins with a code. The club's id, also when you were in it already. [NO_SUCH_INVITE] when it doesn't work. */
    suspend fun redeemInvite(code: String): String

    /** [NO_SUCH_INVITE] when it isn't open anymore, as with [undoDecline]. */
    suspend fun answerInvitation(id: String, accept: Boolean)

    /** It waits for your answer again. For ten minutes after you turned it down. */
    suspend fun undoDecline(id: String)

    /** Null when it's gone or you aren't in it. */
    suspend fun club(id: String): Club?

    /** Where those of the club are in one of its books who began it and let you know, and where they were a week ago. */
    suspend fun clubPlaces(clubBookId: String): List<ClubPlace>

    /** Null when you aren't in it. */
    suspend fun clubRoom(id: String, zone: ZoneId): ClubRoom?

    /** Its members' weeks, as far as they let you know. */
    suspend fun clubWeeks(id: String, zone: ZoneId): List<Race.Week>

    /** The titles it hands out, without one you may not see who holds. Null when you aren't in it. */
    suspend fun clubSuperlatives(id: String): Superlatives?

    companion object {
        /** The database's own word for it. */
        const val NO_SUCH_INVITE = "P0002"
    }
}
