package live.bookworms.phone

import androidx.test.ext.junit.runners.AndroidJUnit4
import androidx.test.uiautomator.By
import androidx.test.uiautomator.Direction
import org.json.JSONObject
import org.junit.Assert.assertEquals
import org.junit.Test
import org.junit.runner.RunWith

/**
 * What a friend did while somebody was away: the bell counts it, its list leads to it, and what was looked at isn't
 * new anymore, for them alone. Which news comes by email is theirs to say, in Settings.
 */
@RunWith(AndroidJUnit4::class)
class NotificationsPathTest : PhoneTest() {
    private val hearer = reader("hearing")
    private val teller = reader("telling")

    @Test fun whatAFriendDidIsNewUntilItsLookedAt() {
        recommend(GIVEN, WHY, by = teller, to = hearer)
        recommend(READ, null, by = hearer, to = teller)
        val copy = copy(hearer, READ).getString("id")
        asks("POST", "rest/v1/progress_events", JSONObject(mapOf("user_book_id" to copy, "format" to "physical", "percent" to 60)), hearer)
        val log = all("progress_events?select=id&user_book_id=eq.$copy&order=created_at.desc&limit=1", teller).single().getLong("id")
        asks("POST", "rest/v1/cheers", JSONObject(mapOf("progress_event_id" to log, "emoji" to "fire")), teller)
        assertEquals("What's new for them", setOf("cheer", "recommendation"), fresh(hearer).toSet())
        for (other in listOf(teller, reader("stranger"))) assertEquals("What somebody else reads of it", 0, all("notifications?select=id&user_id=eq.${hearer.id}", other).size)

        signIn(hearer)
        phone.sees(By.desc("Notifications, 2 unread"))
        // The cheer has its own line there.
        phone.reaches(By.text("New for you"))
        phone.reaches(By.text("1 new"))
        phone.tap(By.desc("Notifications, 2 unread"), Direction.UP)
        phone.sees("Mark all read")
        phone.sees(By.textEndsWith(CHEER))
        phone.tap(By.text("Beatrix Lorne thinks you'd like $GIVEN"))
        phone.reaches(By.text("“$WHY”"))
        phone.until("opening it didn't mark it read") { fresh(hearer) == listOf("cheer") }

        phone.tap(By.desc("Notifications, 1 unread"), Direction.UP)
        phone.sees("Earlier")
        phone.tap(By.descEndsWith(CHEER))
        phone.doesNotSee(By.text("Mark all read"))
        phone.sees(By.textEndsWith(CHEER))
        phone.until("it wasn't marked read") { fresh(hearer).isEmpty() }
        assertEquals("What's new for their friend", listOf("recommendation"), fresh(teller))
        phone.tap(By.desc("Back"))
        phone.sees(By.desc("Notifications"))

        phone.tap(By.desc("Settings"), Direction.UP)
        phone.tap(By.desc("Meetings, Email"))
        phone.until("no emails about meetings wasn't saved") {
            all("user_settings?select=notify", hearer).singleOrNull()?.getJSONObject("notify")?.toString() == """{"meetings":{"email":false}}"""
        }
        phone.tap(By.desc("Back"), Direction.UP)
        // Home is as it was left: the list they opened first still lies over it.
        phone.tap("Home")
        phone.sees("Earlier")
        leave(pages = 1)
    }

    private fun recommend(title: String, why: String?, by: Reader, to: Reader) {
        asks("POST", "rest/v1/friend_notes", JSONObject(mapOf("recipient_id" to to.id, "book_id" to copy(by, title).getString("book_id"), "kind" to "recommend", "body" to why)), by)
    }

    /** The kinds of what's unread. */
    private fun fresh(by: Reader) = all("notifications?select=kind&read_at=is.null", by).map { it.getString("kind") }

    private companion object {
        /** As reader.mjs named them. */
        const val GIVEN = "The Salt Almanac"
        const val READ = "The Copper Tide"
        const val WHY = "For the long ferry rides."
        const val CHEER = "Beatrix Lorne cheered your reading"
    }
}
