package live.bookworms.app.data

import java.time.Instant
import kotlinx.serialization.Serializable
import live.bookworms.rules.Coming
import live.bookworms.rules.MeetingTimes
import live.bookworms.rules.Person
import live.bookworms.rules.ReportReason
import live.bookworms.rules.SpaceBook

/** Somebody's answer to a meeting. [person] is null when the database doesn't say who they are. */
@Serializable
data class Rsvp(val userId: String, val coming: Coming, val person: Person? = null)

/** A club's meeting. [at] and [ends] as the database writes them, [zone] is the one it was planned in. */
@Serializable
data class Meeting(
    val id: String,
    val clubId: String,
    val title: String,
    val at: String,
    val ends: String? = null,
    val zone: String,
    val place: String? = null,
    val video: String? = null,
    val notes: String? = null,
    val clubBookId: String? = null,
    val book: SpaceBook? = null,
    val rsvps: List<Rsvp> = emptyList(),
) {
    /** Whether everything about it is as [plan] has it. */
    fun isAs(plan: MeetingPlan): Boolean =
        plan == MeetingPlan(title, MeetingTimes.moment(at) ?: Instant.MIN, ends?.let(MeetingTimes::moment) ?: Instant.MIN, zone, place, video, notes, clubBookId)
}

/** All that an admin says about a meeting. */
data class MeetingPlan(
    val title: String,
    val at: Instant,
    val ends: Instant,
    val zone: String,
    val place: String? = null,
    val video: String? = null,
    val notes: String? = null,
    val clubBookId: String? = null,
)

/** That one of your clubs meets about a book. */
data class BookMeeting(val id: String, val clubBookId: String, val at: String)

/** When a club meets. Who may see and change what, the database decides: a change that isn't yours to make is [ClubCareBackend.NOT_YOURS], as one is to a meeting that's gone. */
interface MeetingsBackend {
    /** The soonest first. One that has just begun is among them. */
    suspend fun comingMeetings(clubId: String): List<Meeting>

    /** The last twenty, the latest first. */
    suspend fun pastMeetings(clubId: String): List<Meeting>

    /** Null when it isn't there, or you aren't in the club. */
    suspend fun meeting(id: String): Meeting?

    /** What's still to come about any of these, the soonest first. */
    suspend fun meetingsAbout(clubBookIds: List<String>): List<BookMeeting>

    /** Null takes your answer back. */
    suspend fun answerMeeting(id: String, coming: Coming?)

    suspend fun scheduleMeeting(clubId: String, plan: MeetingPlan)

    suspend fun changeMeeting(clubId: String, id: String, plan: MeetingPlan)

    suspend fun callOffMeeting(clubId: String, id: String)

    suspend fun reportMeeting(id: String, reason: ReportReason, details: String?)

    companion object {
        /** What the database calls a time zone it doesn't know. */
        const val NO_SUCH_ZONE = "22023"
    }
}
