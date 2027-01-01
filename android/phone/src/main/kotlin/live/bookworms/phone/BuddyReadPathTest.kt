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
 * Two friends read a book together: one starts it with dates and splits it into weeks, the other joins, sees
 * where both are and leaves a note. Only who hosts sets the weeks, and a stranger is handed none of it.
 */
@RunWith(AndroidJUnit4::class)
class BuddyReadPathTest : PhoneTest() {
    private val first = reader("pacing")
    private val second = reader("keeping")
    private val stranger = reader("stranger")

    @Test fun twoFriendsReadABookTogether() {
        signIn(first)
        phone.tap("Library")
        phone.tap(By.descStartsWith("$BOOK by"))
        phone.tap("Friends")
        phone.tap("Share with friends")
        phone.tap("Buddy read")
        phone.tap(By.text(SECOND).hasAncestor(By.checkable(true)))
        phone.tap(By.text("Add dates").hasAncestor(By.checkable(true)))
        phone.tap("Start the buddy read")
        phone.reaches(By.text("Invited"))
        phone.tap(phone.button("Change the schedule"), Direction.UP)
        phone.tap("Split it into weeks")
        phone.fill("What week 1 covers", WEEK)
        phone.tap("Save")
        phone.doesNotSee(By.text("Save"))
        phone.reaches(By.text(WEEK), Direction.UP)
        phone.reaches(By.text("This week"))
        phone.tap(By.desc("Back"), Direction.UP)
        phone.tap(By.desc("Back"), Direction.UP)
        phone.tap("Home")
        leave(pages = 0)

        // Before the other has joined, only who hosts it can change it, and a stranger finds nothing.
        val id = reads(second).single().getString("id")
        assertEquals("What a stranger is handed of it", emptyList<JSONObject>(), reads(stranger))
        assertEquals("A stranger opened it", "null", calls("buddy_read", stranger, "p_id" to id).trim())
        assertRefused("A stranger joined it") { calls("answer_buddy_read", stranger, "p_id" to id, "p_join" to true) }
        assertRefused("A stranger invited somebody") { calls("invite_to_buddy_read", stranger, "p_id" to id, "p_friends" to JSONArray(listOf(reader("asked").id))) }
        for (by in listOf(stranger, second)) assertRefused("Somebody else set its weeks") { setWeeks(id, by) }

        signIn(second)
        phone.tap("Social")
        phone.reaches(By.textStartsWith("$FIRST invited you"))
        phone.tap(By.desc("Join, $BOOK"))
        phone.tap(By.textStartsWith("With Ottilie"))
        phone.reaches(By.text("This week"))
        phone.reaches(By.text(WEEK), Direction.UP)
        phone.doesNotSee(By.text("Change the schedule"))
        phone.reaches(By.text(FIRST))
        phone.reaches(By.text("30%"))
        phone.tap("Leave a note")
        phone.sees("It starts where you are now (30%).")
        phone.tap(By.text(FIRST).hasAncestor(By.checkable(true)))
        phone.fill("Your note", WORDS)
        phone.tap("Leave the note")
        phone.reaches(By.text("You left a note at 30% for $FIRST"))
        home()
        assertRefused("A reader set its weeks") { setWeeks(id, second) }

        signIn(first)
        phone.tap("Social")
        phone.tap(By.textStartsWith("With Silas"))
        phone.reaches(By.text(WORDS))
        val more = By.desc("More for $SECOND")
        phone.tap(more, Direction.UP)
        phone.tap("Make co-host")
        phone.sees("Co-host")
        setWeeks(id, second)
        phone.tap(more)
        phone.tap("Remove as co-host")
        phone.doesNotSee(By.text("Co-host"))
        assertRefused("Who isn't a co-host anymore set its weeks") { setWeeks(id, second) }
        phone.tap("Leave this buddy read")
        phone.sees("Leave this buddy read?")
        phone.tap(By.clickable(true).hasDescendant(By.text("Leave")).hasAncestor(By.hasDescendant(By.text("Cancel"))))
        // It closes, and isn't on Social anymore.
        phone.reaches(By.text("League and duels"))
        phone.doesNotSee(By.textStartsWith("With Silas"))
        assertEquals("They're still in it", emptyList<JSONObject>(), reads(first))
        assertEquals("Nobody hosts it", "host", reads(second).single().getString("my_role"))
        assertTrue("The weeks went with the host", reads(second).single().getJSONArray("weeks").length() > 1)
        phone.tap("Home")
        leave(pages = 0)
    }

    /** From its page, and somebody else picks up the phone. */
    private fun home() {
        phone.tap(By.desc("Back"), Direction.UP)
        phone.tap("Home")
        leave(pages = 0)
    }

    private fun reads(seenBy: Reader) = JSONArray(calls("my_buddy_reads", seenBy)).let { found -> List(found.length(), found::getJSONObject) }

    /** The same days and weeks as it has. */
    private fun setWeeks(id: String, by: Reader) {
        val read = reads(second).single()
        val weeks = read.getJSONArray("weeks")
        repeat(weeks.length()) { weeks.getJSONObject(it).remove("idx") }
        calls("set_buddy_read_schedule", by, "p_id" to id, "p_starts_on" to read.getString("starts_on"), "p_ends_on" to read.getString("ends_on"), "p_weeks" to weeks)
    }

    private fun calls(name: String, by: Reader, vararg with: Pair<String, Any>) = asks("POST", "rest/v1/rpc/$name", JSONObject(mapOf(*with)), by)

    private companion object {
        /** As reader.mjs named them. */
        const val FIRST = "Ottilie Brandt"
        const val SECOND = "Silas Merrow"
        const val BOOK = "The Glass Orchard"
        const val WEEK = "Up to the orchard wall"
        const val WORDS = "Mind the third gate!"
    }
}
