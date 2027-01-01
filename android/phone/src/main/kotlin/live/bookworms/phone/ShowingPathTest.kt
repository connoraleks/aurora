package live.bookworms.phone

import androidx.test.ext.junit.runners.AndroidJUnit4
import androidx.test.uiautomator.By
import androidx.test.uiautomator.Direction
import org.json.JSONArray
import org.json.JSONObject
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test
import org.junit.runner.RunWith

/**
 * A club shares what it votes on. Who runs it makes the link, and somebody it reaches sees the books and nobody's name,
 * looks at one, joins and is on the ballot. They can't share it themselves until the club lets everyone, and their
 * link is dead once it doesn't anymore.
 */
@RunWith(AndroidJUnit4::class)
class ShowingPathTest : PhoneTest() {
    private val owner = reader("sharing")
    private val invited = reader("following")
    private val stranger = reader("stranger")

    @Test fun aClubSharesItsVoteAndSomebodyJoinsForIt() {
        val club = asks("POST", "rest/v1/rpc/create_club", JSONObject(mapOf("p_name" to CLUB)), owner).trim().trim('"')
        val ids = listOf(BOOK, FIRST, SECOND).map { copy(owner, it).getString("book_id") }
        asks("POST", "rest/v1/club_books", JSONObject(mapOf("club_id" to club, "book_id" to ids[0], "status" to "current")), owner)
        asks("POST", "rest/v1/club_wishlists", JSONObject(mapOf("club_id" to club)), owner)
        asks("POST", "rest/v1/rpc/start_round", JSONObject(mapOf("p_club" to club, "p_title" to ROUND, "p_per_member" to 2, "p_books" to JSONArray(ids.drop(1)))), owner)
        val round = all("book_rounds?select=id&club_id=eq.$club", owner).single().getString("id")
        asks("POST", "rest/v1/rpc/advance_round", JSONObject(mapOf("p_round" to round, "p_from" to "nominating")), owner)

        signIn(owner)
        phone.tap(By.text("Reading $BOOK"))
        phone.tap("Vote")
        phone.tap("Share")
        phone.reaches(By.text("Or send only the link."))
        phone.reaches(phone.button("Share the link"))
        val code = codes(club).single()
        phone.tap(By.desc("Close"), Direction.UP)
        phone.doesNotSee(By.text("Or send only the link."))
        leave()

        signIn(invited)
        phone.follow("join/$code")
        phone.reaches(By.text("Vote on our next book"))
        phone.reaches(By.text("$ROUND is open now. Join to rank these."))
        phone.reaches(By.text(SECOND))
        assertFalse("It says who runs the club", phone.afresh().hasObject(By.textContains(OWNER)))
        phone.tap(phone.button(FIRST), Direction.UP)
        // Its page, which has nothing of the invite over it.
        phone.reaches(By.desc(AUTHOR))
        phone.doesNotSee(By.text("Join a club"))
        phone.tap(By.desc("Back"), Direction.UP)
        phone.tap("Join and vote")
        phone.sees("Pick the next book")
        for (title in listOf(FIRST, SECOND)) phone.reaches(By.desc("Put $title in place 1"))
        assertFalse("They can share it", phone.afresh().hasObject(By.text("Share")))
        assertRefused("They made a link") { link(club, invited) }
        assertRefused("A stranger made one") { link(club, stranger) }
        assertEquals("What a stranger is handed of it", "null", asks("POST", "rest/v1/rpc/club_showing", JSONObject(mapOf("p_club" to club)), stranger).trim())

        share(club, true)
        phone.tap(By.desc("Back"), Direction.UP)
        phone.tap("Vote")
        phone.tap("Share")
        phone.reaches(phone.button("Share the link"))
        val theirs = codes(club).single { it != code }
        phone.tap(By.desc("Close"), Direction.UP)
        phone.doesNotSee(By.text("Or send only the link."))
        assertTrue("Nobody can follow it", opens(theirs))
        share(club, false)
        assertFalse("It still works", opens(theirs))
        assertTrue("The club's own is gone too", opens(code))
        // The link opened it over their clubs.
        repeat(2) { phone.tap(By.desc("Back"), Direction.UP) }
        phone.tap("Home")
        leave(pages = 0)
    }

    private fun link(club: String, by: Reader) = asks("POST", "rest/v1/rpc/share_club_link", JSONObject(mapOf("p_club" to club)), by)

    /** Of every link there is to it, as who runs it sees them. */
    private fun codes(club: String) = all("club_invites?select=code&club_id=eq.$club", owner).map { it.getString("code") }

    private fun share(club: String, everyone: Boolean) = asks("PATCH", "rest/v1/clubs?id=eq.$club", JSONObject(mapOf("members_share" to everyone)), owner)

    private fun opens(code: String) = JSONArray(asks("POST", "rest/v1/rpc/preview_club_invite", JSONObject(mapOf("p_code" to code)), stranger)).length() > 0

    private companion object {
        /** As reader.mjs named them. */
        const val OWNER = "Thaddeus"
        const val BOOK = "The Kite Ledger"
        const val FIRST = "Copper Tidings"
        const val AUTHOR = "Ione Marsh"
        const val SECOND = "A Field of Lanterns"
        const val CLUB = "Paper Moon"
        const val ROUND = "March pick"
    }
}
