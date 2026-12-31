package live.bookworms.phone

import androidx.test.ext.junit.runners.AndroidJUnit4
import androidx.test.uiautomator.By
import org.json.JSONArray
import org.json.JSONObject
import org.junit.Assert.assertEquals
import org.junit.Test
import org.junit.runner.RunWith

/**
 * One starts a club, the other opens its invite, joins, and sees where they both are in its book. It's
 * on Home, also after a restart, and gone from everywhere once they're taken out of it. A stranger is
 * handed nothing of it.
 */
@RunWith(AndroidJUnit4::class)
class ClubsPathTest : PhoneTest() {
    private val starter = reader("starting")
    private val joiner = reader("joining")
    private val stranger = reader("stranger")

    @Test fun oneStartsAClubAndTheOtherJoinsIt() {
        signIn(starter)
        phone.tap("Social")
        phone.tap("Clubs")
        phone.tap("Start a club")
        phone.fill("Club name", CLUB)
        phone.closeKeyboard()
        phone.tap("Create club")
        // It's theirs, and it opens.
        phone.sees("No book picked yet")
        phone.reaches(By.text(STARTER))
        val club = members(starter).getJSONObject(0).getString("club_id")
        assertEquals("The starter alone, as its owner", listOf("owner"), members(starter).let { all -> List(all.length()) { all.getJSONObject(it).getString("role") } })
        phone.tap(By.desc("Back"))
        phone.reaches(By.text(CLUB))
        signOut()

        // Its book and an invite come from outside: on Android that's still to come.
        asks("POST", "rest/v1/club_books", JSONObject(mapOf("club_id" to club, "book_id" to copy(starter, BOOK).getString("book_id"), "status" to "current")), starter)
        asks("POST", "rest/v1/club_invites", JSONObject(mapOf("club_id" to club)), starter)
        val code = JSONArray(asks("GET", "rest/v1/club_invites?select=code&club_id=eq.$club", reader = starter)).getJSONObject(0).getString("code")

        // The invite waits until somebody is signed in.
        phone.follow("join/$code")
        signIn(joiner)
        phone.sees("You're invited to join")
        phone.sees(CLUB)
        phone.tap("Join club")
        phone.until("they aren't in it") { members(starter).length() == 2 }
        phone.reaches(By.text(BOOK))
        phone.reaches(By.text("You're in the lead at 60%"))
        phone.reaches(By.text(STARTER))
        phone.reaches(By.text("At 30%"))
        phone.tap("Members")
        phone.sees("People")
        phone.reaches(By.text(STARTER))
        phone.reaches(By.text(JOINER))
        phone.reaches(By.text("Leaderboard"))
        phone.tap(By.desc("Back"))

        assertEquals("What a stranger is handed", listOf("[]", "[]", "[]"), listOf("clubs?id", "club_memberships?club_id", "club_books?club_id").map { asks("GET", "rest/v1/$it=eq.$club", reader = stranger).trim() })

        phone.tap("Home")
        phone.reaches(By.text("Reading $BOOK"))
        phone.reaches(By.text("You 60%"))
        phone.closeInBackground()
        phone.open()
        phone.tap(By.text("Reading $BOOK"))
        phone.reaches(By.text("You're in the lead at 60%"))

        // Taken out of it while its page is open: that isn't there anymore, and neither is what the phone kept.
        asks("DELETE", "rest/v1/club_memberships?club_id=eq.$club&user_id=eq.${joiner.id}", reader = starter)
        phone.closeInBackground()
        phone.open()
        phone.reaches(By.text("Arrange Home"))
        phone.doesNotSee(By.text(CLUB))
        // Clubs is still open there, from when they joined.
        phone.tap("Social")
        phone.sees("You're not in any clubs yet")
        phone.doesNotSee(By.text(CLUB))
    }

    /** Of the only club of [seenBy]. */
    private fun members(seenBy: Reader) = JSONArray(asks("GET", "rest/v1/club_memberships?select=club_id,role", reader = seenBy))

    private companion object {
        /** As reader.mjs named them. */
        const val STARTER = "Gwendolyn Ferris"
        const val JOINER = "Joss Whitlock"
        const val BOOK = "The Tidal Clock"
        const val CLUB = "Slack Water"
    }
}
