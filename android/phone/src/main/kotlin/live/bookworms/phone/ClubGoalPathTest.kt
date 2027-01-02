package live.bookworms.phone

import androidx.test.ext.junit.runners.AndroidJUnit4
import androidx.test.uiautomator.By
import org.json.JSONArray
import org.json.JSONObject
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test
import org.junit.runner.RunWith

/**
 * What a club reads toward together. Who started it sets a goal from its page, and the book somebody else
 * finished today is in it. They come by its link, see what they added and can't change it. Who set it changes it
 * and takes it away. A stranger is handed nothing of it.
 */
@RunWith(AndroidJUnit4::class)
class ClubGoalPathTest : PhoneTest() {
    private val owner = reader("counting")
    private val member = reader("helping")
    private val stranger = reader("stranger")

    @Test fun aGoalIsSetReadTowardAndTakenAway() {
        val club = clubOfTwo(CLUB, BOOK, owner, member)
        // In December a club without one plans ahead, and nobody has read anything that year.
        val year = goal(club, owner)!!.getInt("year")
        val read = if (year == copy(member, FINISHED).getString("finished_on").take(4).toInt()) 1 else 0

        signIn(owner)
        phone.tap(By.text("Reading $BOOK"))
        phone.tap("Members")
        phone.tap(By.text("$year club goal"))
        phone.tap("Set the goal")
        phone.sees("Books finished")
        phone.fill("Books in $year", "12")
        phone.closeKeyboard()
        phone.tap("Save")
        phone.doesNotSee(By.text("Books finished"))
        phone.reaches(By.text("$read of 12 books"))
        assertEquals("books", goal(club, owner)!!.getString("kind"))
        if (read == 1) phone.reaches(By.text(MEMBER))
        phone.tap(By.desc("Back"))
        phone.reaches(By.text("$read of 12 books"))
        leave(pages = 1)

        signIn(member)
        phone.follow("clubs/$club/goal")
        phone.reaches(By.text("$read of 12 books"))
        if (read == 1) phone.reaches(By.text("1 book from you"))
        assertFalse("They can change it", phone.afresh().hasObject(By.text("Change the goal")))
        assertRefused("They changed it") { set(club, year, 1, member) }
        assertEquals("What a stranger is handed", null, goal(club, stranger))
        assertRefused("A stranger changed it") { set(club, year, 1, stranger) }
        assertEquals(12, goal(club, owner)!!.getInt("target"))
        // The link opened it over their clubs.
        phone.tap(By.desc("Back"))
        phone.tap("Home")
        leave(pages = 0)

        signIn(owner)
        phone.tap(By.text("Reading $BOOK"))
        phone.tap("Members")
        phone.tap(By.text("$year club goal"))
        phone.tap("Change the goal")
        phone.sees("Books finished")
        phone.fill("Books in $year", "6")
        phone.closeKeyboard()
        phone.tap("Save")
        phone.doesNotSee(By.text("Books finished"))
        phone.reaches(By.text("$read of 6 books"))

        phone.tap("Change the goal")
        phone.tap("Remove the goal")
        phone.sees("Remove the $year goal?")
        phone.tap(By.clickable(true).hasDescendant(By.text("Remove")).hasAncestor(By.hasDescendant(By.text("Cancel"))))
        phone.reaches(phone.button("Set the goal"))
        assertTrue("It's still there", goal(club, member)!!.isNull("target"))
        leave()
    }

    /** What the database says of it to [seenBy]. */
    private fun goal(club: String, seenBy: Reader): JSONObject? = JSONArray(asks("POST", "rest/v1/rpc/club_goal", JSONObject(mapOf("p_club" to club)), seenBy)).optJSONObject(0)

    private fun set(club: String, year: Int, books: Int, by: Reader) =
        asks("POST", "rest/v1/rpc/set_club_goal", JSONObject(mapOf("p_club" to club, "p_year" to year, "p_kind" to "books", "p_target" to books)), by)

    private companion object {
        /** As reader.mjs named them. */
        const val MEMBER = "Casper Quill"
        const val BOOK = "The Tin Observatory"
        const val FINISHED = "Forty Winters"
        const val CLUB = "High Shelf"
    }
}
