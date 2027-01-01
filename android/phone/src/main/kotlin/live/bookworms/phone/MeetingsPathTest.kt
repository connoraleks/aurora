package live.bookworms.phone

import androidx.test.ext.junit.runners.AndroidJUnit4
import androidx.test.uiautomator.By
import java.time.OffsetDateTime
import java.time.ZoneId
import org.json.JSONObject
import org.junit.Assert.assertEquals
import org.junit.Test
import org.junit.runner.RunWith

/**
 * One plans when their club meets, and another in it says they're coming. The first sees that and moves it to
 * another place, where the other finds it, still coming. Once they may, that one calls it off: it's gone for
 * everybody, and one that's called off while they look at it goes from the page. A stranger is handed none of it.
 */
@RunWith(AndroidJUnit4::class)
class MeetingsPathTest : PhoneTest() {
    private val host = reader("hosting")
    private val guest = reader("coming")
    private val stranger = reader("stranger")

    @Test fun oneIsPlannedAnsweredMovedAndCalledOff() {
        val club = clubOfTwo(CLUB, BOOK, host, guest)

        signIn(host)
        phone.tap(By.text("Reading $BOOK"))
        phone.reaches(By.text("None yet"))
        phone.tap("Meetings")
        phone.sees("Nothing scheduled")
        phone.tap(By.desc("Schedule a meeting"))
        phone.fill("Title", TITLE)
        phone.closeKeyboard()
        phone.tap(By.desc("Time: 7:00 PM"))
        phone.tap(By.desc("8 o'clock"))
        phone.tap("Set")
        phone.reaches(By.desc("Time: 8:00 PM"))
        phone.fill("Where (optional)", PLACE)
        phone.closeKeyboard()
        phone.tap("Save")
        phone.doesNotSee(By.text("Save"))
        phone.reaches(By.text(TITLE))
        val planned = meetings(club, host).single()
        val starts = OffsetDateTime.parse(planned.getString("starts_at")).atZoneSameInstant(ZoneId.systemDefault())
        assertEquals("When it is on the phone's clock", 20 to 0, starts.hour to starts.minute)
        assertEquals("Where, and about what", PLACE to BOOK, planned.getString("location") to planned.getJSONObject("about").getJSONObject("book").getString("title"))
        leave()

        signIn(guest)
        phone.tap(By.text("Reading $BOOK"))
        phone.reaches(By.text("Next meeting"))
        phone.tap("Going")
        phone.until("nobody is coming") { answers(club, host) == listOf(guest.id to "going") }
        phone.reaches(By.textContains("1 going"))
        phone.tap(By.text(TITLE))
        phone.reaches(By.text(PLACE))
        phone.reaches(By.text("Discussing $BOOK"))
        phone.reaches(By.text(GUEST))
        assertEquals("What a stranger is handed", listOf("[]", "[]"), listOf("meetings?club_id=eq.$club", "meeting_rsvps?meeting_id=eq.${planned.getString("id")}").map { asks("GET", "rest/v1/$it", reader = stranger).trim() })
        phone.tap(By.desc("Back"))
        leave(pages = 1)

        // Who comes is told to who planned it, and stays as it is when it's moved.
        signIn(host)
        phone.tap(By.text("Reading $BOOK"))
        phone.reaches(By.textContains("1 going"))
        phone.tap(By.text(TITLE))
        phone.reaches(By.text(GUEST))
        phone.tap(By.desc("Meeting options"))
        phone.tap("Edit")
        phone.fill("Where (optional)", ELSEWHERE)
        phone.closeKeyboard()
        phone.tap("Save")
        phone.doesNotSee(By.text("Save"))
        phone.reaches(By.text(ELSEWHERE))
        assertEquals("Moved, at the same time", ELSEWHERE to planned.getString("starts_at"), meetings(club, host).single().let { it.getString("location") to it.getString("starts_at") })
        phone.tap(By.desc("Back"))
        leave(pages = 1)

        signIn(guest)
        phone.tap(By.text("Reading $BOOK"))
        phone.tap(By.text(TITLE))
        phone.reaches(By.text(ELSEWHERE))
        phone.reaches(By.text(GUEST))
        asks("POST", "rest/v1/rpc/set_club_member_role", JSONObject(mapOf("p_club" to club, "p_user" to guest.id, "p_role" to "admin")), host)
        phone.closeInBackground()
        phone.open()
        // It's still open.
        phone.reaches(By.text(ELSEWHERE))
        phone.until("they may not call it off") {
            phone.tap(By.desc("Meeting options"))
            phone.sees("Add to calendar")
            phone.afresh().hasObject(By.text("Delete meeting")).also { if (!it) phone.device.pressBack() }
        }
        phone.tap("Delete meeting")
        phone.close("Delete")
        phone.until("it's still on") { meetings(club, host).isEmpty() }
        phone.reaches(By.text("None yet"))
        phone.doesNotSee(By.text(TITLE))

        // The next one goes while they look at it.
        asks("POST", "rest/v1/meetings", JSONObject(mapOf("club_id" to club, "title" to TITLE, "starts_at" to planned.getString("starts_at"), "timezone" to "America/New_York", "created_by" to host.id)), host)
        phone.closeInBackground()
        phone.open()
        phone.tap(By.text(TITLE))
        phone.reaches(By.text("Are you coming?"))
        asks("DELETE", "rest/v1/meetings?club_id=eq.$club", reader = host)
        phone.closeInBackground()
        phone.open()
        phone.sees("Meeting not found")
    }

    /** From a page that many away from Home, and out. */
    private fun leave(pages: Int = 2) {
        repeat(pages) { phone.tap(By.desc("Back")) }
        phone.reaches(By.text("Arrange Home"))
        signOut()
    }

    private fun meetings(club: String, seenBy: Reader) = all("meetings?select=id,starts_at,location,about:club_books(book:books(title))&club_id=eq.$club", seenBy)
    private fun answers(club: String, seenBy: Reader) = all("meeting_rsvps?select=user_id,response,meeting:meetings!inner(club_id)&meeting.club_id=eq.$club", seenBy).map { it.getString("user_id") to it.getString("response") }

    private companion object {
        /** As reader.mjs named them. */
        const val GUEST = "Anders Toll"
        const val BOOK = "The Glass Harbor"
        const val CLUB = "Lamplighters"
        const val TITLE = "The first half"
        const val PLACE = "The Anchor, back room"
        const val ELSEWHERE = "Wilhelmina's porch"
    }
}
