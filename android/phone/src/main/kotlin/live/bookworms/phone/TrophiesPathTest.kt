package live.bookworms.phone

import androidx.test.ext.junit.runners.AndroidJUnit4
import androidx.test.uiautomator.By
import org.json.JSONArray
import org.json.JSONObject
import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Test
import org.junit.runner.RunWith

/** A first book finished earns a first achievement: it shows once, stands on their page, and a friend cheers it. */
@RunWith(AndroidJUnit4::class)
class TrophiesPathTest : PhoneTest() {
    private val reader = reader("earning")
    private val friend = reader("watching")
    private val stranger = reader("stranger")

    @Test fun aReaderEarnsAStampAndAFriendCheersIt() {
        // What's earned before this first question would count as from before there were achievements.
        asks("POST", "rest/v1/rpc/sync_achievements", JSONObject(), reader)
        signIn(reader)
        phone.tap("Log progress")
        phone.tap("I finished the book")
        phone.sees("Bookworm")
        phone.sees("Finish your first book")
        phone.tap("Nice")
        phone.doesNotSee(phone.button("Nice"))
        phone.until("it isn't marked as seen") { mine("seen_at=not.is.null").length() == 1 }

        phone.tap("You")
        val stamp = By.desc("Bookworm, Finish your first book")
        phone.reaches(stamp)
        phone.closeInBackground()
        phone.open()
        phone.reaches(stamp)
        phone.doesNotSee(phone.button("Nice"))
        phone.tap("Home")
        signOut()

        signIn(friend)
        phone.tap("Social")
        phone.reaches(By.text("earned Bookworm"))
        phone.tap(By.desc("Applause"))
        phone.sees(By.desc("Applause, 1"))
        phone.until("the cheer isn't theirs to see") { cheers().let { it.length() == 1 && it.getJSONObject(0).run { getString("emoji") == "clap" && getString("from_user") == friend.id } } }

        // Somebody who isn't their friend is handed nothing of it.
        assertEquals("[]", asks("POST", "rest/v1/rpc/achievement_board", JSONObject(mapOf("p_user" to reader.id)), stranger).trim())
        assertEquals("[]", asks("POST", "rest/v1/rpc/achievement_feed", JSONObject(mapOf("p_users" to JSONArray(listOf(reader.id)))), stranger).trim())
        val id = mine("select=id").getJSONObject(0).getLong("id")
        assertTrue("A stranger can cheer it", runCatching { asks("POST", "rest/v1/cheers", JSONObject(mapOf("user_achievement_id" to id, "emoji" to "fire")), stranger) }.isFailure)
    }

    /** The one they earned here, as the service has it. */
    private fun mine(which: String) = JSONArray(asks("GET", "rest/v1/user_achievements?key=eq.bookworm&user_id=eq.${reader.id}&$which", reader = reader))

    private fun cheers() = JSONArray(asks("GET", "rest/v1/cheers?select=emoji,from_user&user_achievement_id=not.is.null", reader = reader))
}
