package live.bookworms.phone

import androidx.test.ext.junit.runners.AndroidJUnit4
import androidx.test.uiautomator.By
import androidx.test.uiautomator.Direction
import org.json.JSONArray
import org.json.JSONObject
import org.junit.Assert.assertEquals
import org.junit.Test
import org.junit.runner.RunWith

/**
 * One asks their club something and brings what they want to read. Another in it votes, votes for something else
 * instead, and brings a list too: the book on both stands on top, and one they want from the first one's list
 * goes up to it. The first sees the vote and closes the poll. A stranger is handed none of it.
 */
@RunWith(AndroidJUnit4::class)
class DecidingPathTest : PhoneTest() {
    private val asker = reader("deciding")
    private val voter = reader("voting")
    private val stranger = reader("stranger")

    @Test fun aPollIsAnsweredAndTwoListsMeet() {
        val club = clubOfTwo(CLUB, BOOK, asker, voter)

        signIn(asker)
        phone.tap(By.text("Reading $BOOK"))
        phone.reaches(By.text("None open"))
        phone.tap("Polls")
        phone.sees("No polls yet")
        phone.tap("Start a poll")
        for ((name, words) in listOf("Question" to QUESTION, "Option 1" to ONE, "Option 2" to OTHER)) {
            phone.fill(name, words)
            phone.closeKeyboard()
        }
        phone.tap("Create")
        phone.doesNotSee(By.text("Create"))
        phone.reaches(By.text(QUESTION))
        phone.reaches(By.text("0 people voted"))
        phone.tap(By.desc("Back"))
        phone.reaches(By.text("1 open"))
        bring("Bring yours")
        phone.reaches(By.textContains("Once two or more of you bring a list"))
        assertEquals("What a stranger is handed", listOf("[]", "[]", "[]"), listOf("polls?club_id=eq.$club", "poll_options?select=label,poll:polls!inner(club_id)&poll.club_id=eq.$club", "club_wishlists?club_id=eq.$club").map { asks("GET", "rest/v1/$it", reader = stranger).trim() })
        leave()

        signIn(voter)
        phone.tap(By.text("Reading $BOOK"))
        phone.reaches(By.text("1 open"))
        phone.tap("Polls")
        phone.tap(ONE)
        phone.until("the vote isn't there") { votes(club, asker) == listOf(voter.id to ONE) }
        phone.tap(OTHER)
        phone.until("the vote didn't move") { votes(club, asker) == listOf(voter.id to OTHER) }
        phone.reaches(By.text("1 person voted"))
        phone.tap(By.desc("Back"))
        bring("1 list")
        phone.reaches(By.text(SHARED), Direction.UP)
        assertEquals(listOf(SHARED), wanted(club, asker))
        // What only the first one wants, until now.
        phone.reaches(By.text("$ASKER wants to read"))
        phone.tap(By.desc("Want to read $THEIRS"))
        phone.until("it isn't wanted by both") { wanted(club, asker).toSet() == setOf(SHARED, THEIRS) }
        phone.reaches(By.text("2 books"), Direction.UP)
        assertEquals("What a stranger is handed", emptyList<String>(), wanted(club, stranger))
        leave()

        signIn(asker)
        phone.tap(By.text("Reading $BOOK"))
        phone.tap("Shelf")
        phone.reaches(By.text("2 in common"))
        phone.tap("Reading")
        phone.tap("Polls")
        phone.reaches(By.text("1 person voted"))
        phone.tap(By.desc("Poll options"))
        phone.tap("Close poll")
        phone.reaches(By.text("Pick one · Closed"))
        phone.until("it's still open") { all("polls?select=closed_at&club_id=eq.$club", voter).none { it.isNull("closed_at") } }
        phone.tap(By.desc("Back"))
        phone.reaches(phone.button("Polls"))
        phone.doesNotSee(By.text("1 open"))
    }

    /** What they want to read, from the club's page, where the way there [says] where it stands. */
    private fun bring(says: String) {
        phone.tap("Shelf")
        phone.reaches(By.text(says))
        phone.tap("Wishlists")
        phone.tap("Bring my wishlist")
        phone.tap("Want to read (2)")
        phone.reaches(By.textStartsWith("You're bringing Want to read."))
    }

    private fun votes(club: String, seenBy: Reader) =
        all("poll_votes?select=user_id,option:poll_options!inner(label,poll:polls!inner(club_id))&option.poll.club_id=eq.$club", seenBy).map { it.getString("user_id") to it.getJSONObject("option").getString("label") }

    /** The books more than one of them wants. */
    private fun wanted(club: String, seenBy: Reader) =
        JSONArray(asks("POST", "rest/v1/rpc/club_wishlist_overlap", JSONObject(mapOf("p_club" to club)), seenBy)).let { found -> List(found.length()) { found.getJSONObject(it).getString("title") } }

    private companion object {
        /** As reader.mjs named them, by their first name as a club does. */
        const val ASKER = "Cordelia"
        const val BOOK = "The Paper Lighthouse"
        const val SHARED = "Winter Almanac"
        const val THEIRS = "The Ninth Ferry"
        const val CLUB = "Candle Hours"
        const val QUESTION = "When should we meet in February?"
        const val ONE = "Saturday afternoons"
        const val OTHER = "Sunday evenings"
    }
}
