package live.bookworms.app.data

import io.github.jan.supabase.postgrest.from
import io.github.jan.supabase.postgrest.query.Columns
import io.github.jan.supabase.postgrest.query.Order
import io.github.jan.supabase.postgrest.query.PostgrestRequestBuilder
import java.time.Duration
import java.time.Instant
import kotlinx.serialization.SerialName
import kotlinx.serialization.Serializable
import kotlinx.serialization.json.buildJsonObject
import kotlinx.serialization.json.put
import live.bookworms.rules.Coming
import live.bookworms.rules.Person
import live.bookworms.rules.Reads
import live.bookworms.rules.ReportReason
import live.bookworms.rules.SpaceBook

/** Clubs' meetings at the database: the same questions and changes as the iPhone app's. */
internal class SupabaseMeetings(private val door: SupabaseDoor) : MeetingsBackend {
    private val client = door.client
    private val meetings get() = client.from("meetings")
    private val answers get() = client.from("meeting_rsvps")

    @Serializable
    private data class Row(
        val id: String,
        @SerialName("club_id") val clubId: String,
        @SerialName("club_book_id") val clubBookId: String? = null,
        val title: String,
        @SerialName("starts_at") val at: String,
        @SerialName("ends_at") val ends: String? = null,
        val timezone: String,
        val location: String? = null,
        @SerialName("video_url") val video: String? = null,
        val notes: String? = null,
        val rsvps: List<Said> = emptyList(),
        @SerialName("club_book") val about: About? = null,
    ) {
        fun meeting() = Meeting(
            id, clubId, title, at, ends, timezone, location, video, notes, clubBookId, about?.book?.let { SpaceBook(it.id, it.title) },
            rsvps.mapNotNull { said -> Coming.of(said.response)?.let { coming -> Rsvp(said.userId, coming, said.profile?.let { Person(said.userId, it.username, it.name, it.picture) }) } },
        )
    }

    @Serializable
    private data class Said(@SerialName("user_id") val userId: String, val response: String, val profile: Profile? = null)

    @Serializable
    private data class Profile(val username: String, @SerialName("display_name") val name: String, @SerialName("avatar_url") val picture: String? = null)

    @Serializable
    private data class About(val book: Book? = null)

    @Serializable
    private data class Book(val id: String, val title: String)

    private suspend fun asked(which: PostgrestRequestBuilder.() -> Unit): List<Meeting> = door.signedIn {
        door.readable<Row>(door.rows(meetings.select(Columns.raw(Reads.MEETING_COLUMNS), which).data)).map { it.meeting() }
    }

    private fun since() = Instant.now().minus(STILL_ON).toString()

    override suspend fun comingMeetings(clubId: String) = asked {
        filter {
            eq("club_id", clubId)
            gte("starts_at", since())
        }
        order("starts_at", Order.ASCENDING)
    }

    override suspend fun pastMeetings(clubId: String) = asked {
        filter {
            eq("club_id", clubId)
            lt("starts_at", since())
        }
        order("starts_at", Order.DESCENDING)
        limit(PAST)
    }

    override suspend fun meeting(id: String) = asked { filter { eq("id", id) } }.firstOrNull()

    @Serializable
    private data class Next(val id: String, @SerialName("club_book_id") val clubBookId: String, @SerialName("starts_at") val at: String)

    override suspend fun meetingsAbout(clubBookIds: List<String>): List<BookMeeting> = if (clubBookIds.isEmpty()) emptyList() else door.signedIn {
        val answer = meetings.select(Columns.raw(Reads.NEXT_MEETING_COLUMNS)) {
            filter {
                isIn("club_book_id", clubBookIds)
                gt("starts_at", Instant.now().toString())
            }
            order("starts_at", Order.ASCENDING)
            limit(NEXT)
        }
        door.readable<Next>(door.rows(answer.data)).map { BookMeeting(it.id, it.clubBookId, it.at) }
    }

    override suspend fun answerMeeting(id: String, coming: Coming?) = door.signedIn { me ->
        if (coming != null) answers.upsert(buildJsonObject {
            put("meeting_id", id)
            put("user_id", me)
            put("response", coming.key)
        }) { onConflict = "meeting_id,user_id" } else answers.delete {
            filter {
                eq("meeting_id", id)
                eq("user_id", me)
            }
        }
        Unit
    }

    /** All of it, also what's empty: what isn't said would stay as it was. */
    private fun said(plan: MeetingPlan, clubId: String? = null) = buildJsonObject {
        clubId?.let { put("club_id", it) }
        put("title", plan.title)
        put("starts_at", "${plan.at}")
        put("ends_at", "${plan.ends}")
        put("timezone", plan.zone)
        put("location", plan.place)
        put("video_url", plan.video)
        put("notes", plan.notes)
        put("club_book_id", plan.clubBookId)
    }

    override suspend fun scheduleMeeting(clubId: String, plan: MeetingPlan) = door.signedIn {
        meetings.insert(said(plan, clubId))
        Unit
    }

    override suspend fun changeMeeting(clubId: String, id: String, plan: MeetingPlan) = door.signedIn { door.found(meetings.update(said(plan)) { one(clubId, id) }.data) }
    override suspend fun callOffMeeting(clubId: String, id: String) = door.signedIn { door.found(meetings.delete { one(clubId, id) }.data) }

    private fun PostgrestRequestBuilder.one(clubId: String, id: String) {
        filter {
            eq("id", id)
            eq("club_id", clubId)
        }
        select(Columns.list("id"))
    }

    override suspend fun reportMeeting(id: String, reason: ReportReason, details: String?) = door.report(ClubReport.MEETING, id, reason, details)

    private companion object {
        // The iPhone app's.
        val STILL_ON: Duration = Duration.ofHours(6)
        const val PAST = 20L
        const val NEXT = 10L
    }
}
