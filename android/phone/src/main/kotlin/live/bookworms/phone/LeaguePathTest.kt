package live.bookworms.phone

import androidx.test.ext.junit.runners.AndroidJUnit4
import androidx.test.uiautomator.By
import androidx.test.uiautomator.Direction
import org.json.JSONArray
import org.json.JSONObject
import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Test
import org.junit.runner.RunWith

/**
 * Two friends compete. One joins the league and challenges the other to a race through a book they keep to
 * themselves, which the other accepts without being told how far they are. What the other reads moves the
 * race and the board, until the first calls it off. A stranger sees none of it and can't touch it.
 */
@RunWith(AndroidJUnit4::class)
class LeaguePathTest : PhoneTest() {
    private val first = reader("racing")
    private val second = reader("chasing")
    private val stranger = reader("stranger")

    @Test fun twoFriendsRaceAndReadForTheLeague() {
        signIn(first)
        phone.tap("Social")
        phone.tap(By.text("League and duels"))
        phone.tap("Join the league")
        phone.reaches(By.descStartsWith("1, You, 0 points"))
        phone.tap("Challenge a friend")
        phone.reaches(By.desc("Friend: $SECOND"))
        phone.tap(By.text("First to finish a book"))
        phone.reaches(By.desc("Book: $BOOK"))
        phone.tap("Send challenge")
        phone.sees("Challenge sent")
        phone.tap(By.desc("Close"), Direction.UP)
        phone.doesNotSee(By.text("Challenge sent"))
        phone.reaches(By.desc("Take back your challenge to Imogen"))
        home()

        // Who isn't a friend of theirs joins too, and is alone on their board.
        asks("POST", "rest/v1/rpc/set_league_joined", JSONObject(mapOf("p_joined" to true)), stranger)
        assertEquals("Who a stranger competes with", listOf(stranger.id), board(stranger))
        assertEquals("What a stranger is handed of it", 0, duels(stranger).size)
        val duel = duels(first).single().getString("id")
        assertRefused("A stranger challenged them") { asks("POST", "rest/v1/rpc/create_duel", JSONObject(mapOf("p_opponent" to first.id, "p_metric" to "pages", "p_length_days" to 7)), stranger) }
        assertRefused("A stranger accepted it") { asks("POST", "rest/v1/rpc/respond_duel", JSONObject(mapOf("p_duel" to duel, "p_accept" to true)), stranger) }

        signIn(second)
        phone.tap("Social")
        phone.tap(By.text("A friend challenged you to a duel"))
        phone.tap(By.desc("Accept Leopold's challenge"))
        phone.reaches(By.desc("Leopold: Private"))
        phone.reaches(By.desc("You: 30%"))
        assertTrue("They're told how far", duels(second).single().isNull("challenger_score"))
        assertRefused("A stranger called it off") { asks("POST", "rest/v1/rpc/cancel_duel", JSONObject(mapOf("p_duel" to duel)), stranger) }
        phone.tap(phone.button("Join the league"), Direction.UP)
        phone.reaches(By.descStartsWith("1, Leopold, 0 points"))
        phone.tap(By.desc("Back"), Direction.UP)
        phone.tap("Home")
        phone.tap(phone.button("Log progress"), Direction.UP)
        phone.fill("Page you're on", "100")
        phone.tap("Save")
        phone.doesNotSee(By.text("Save"))
        // Their first log of it counts from the start of the book.
        phone.tap("Social")
        phone.tap(By.text("League · 1st of 2 this week"))
        phone.reaches(By.descStartsWith("1, You, 100 points"))
        phone.reaches(By.desc("You: 50%"))
        phone.reaches(By.desc("Leopold: Private"))
        home()

        signIn(first)
        phone.tap("Social")
        phone.tap(By.text("League · 2nd of 2 this week"))
        phone.reaches(By.descStartsWith("1, Imogen, 100 points"))
        phone.reaches(By.desc("You: 30%"))
        phone.reaches(By.desc("Imogen: 50%"))
        phone.tap(By.desc("Call off the race with Imogen"))
        phone.reaches(By.text("No duels yet"))
        assertEquals("It's still on for the other", 0, duels(second).size)
        home()
    }

    /** From the league's page, and somebody else picks up the phone. */
    private fun home() {
        phone.tap(By.desc("Back"), Direction.UP)
        phone.tap("Home")
        leave(pages = 0)
    }

    private fun duels(seenBy: Reader): List<JSONObject> = called("my_duels", seenBy)

    private fun board(seenBy: Reader) = called("friend_league", seenBy).map { it.getString("user_id") }

    private fun called(name: String, by: Reader) = JSONArray(asks("POST", "rest/v1/rpc/$name", JSONObject(), by)).let { found -> List(found.length(), found::getJSONObject) }

    private companion object {
        /** As reader.mjs named them: the first is Leopold Hatch. */
        const val SECOND = "Imogen Frost"
        const val BOOK = "The Long Meadow"
    }
}
