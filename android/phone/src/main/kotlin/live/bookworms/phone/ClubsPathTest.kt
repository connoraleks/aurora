package live.bookworms.phone

import androidx.test.ext.junit.runners.AndroidJUnit4
import androidx.test.uiautomator.By
import androidx.test.uiautomator.BySelector
import androidx.test.uiautomator.Direction
import java.util.regex.Pattern
import org.json.JSONArray
import org.json.JSONObject
import org.junit.Assert.assertEquals
import org.junit.Test
import org.junit.runner.RunWith

/**
 * One starts a club, asks somebody into it by name and makes a link, chooses its book with a day to finish it
 * by, and puts one up next. Another opens that link, joins, and sees where they both are in the book. It's on Home, also after a restart. As an admin they can invite people
 * too, they leave, and once they're back and taken out of it, it's gone from everywhere. Its owner starts
 * the next book and deletes it. A stranger is handed nothing of it.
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
        phone.tap("Members")
        phone.reaches(By.text(STARTER))
        val club = members(starter).getJSONObject(0).getString("club_id")
        assertEquals("The starter alone, as its owner", listOf("owner"), members(starter).let { all -> List(all.length()) { all.getJSONObject(it).getString("role") } })

        // Somebody is asked by name, and a link is for everybody else.
        phone.tap("Invite")
        phone.fill("Search by name or @username", "Perpetua")
        phone.tap(By.desc("Invite $ASKED"))
        phone.reaches(By.desc("Cancel $ASKED"))
        phone.closeKeyboard()
        phone.tap("Create invite link")
        phone.reaches(By.descStartsWith("Copy link"))
        assertEquals("Who was asked", listOf(stranger.id), all("club_member_invites?select=invitee_id&status=eq.pending&club_id=eq.$club", starter).map { it.getString("invitee_id") })
        val link = all("club_invites?select=code,role&club_id=eq.$club", starter).single()
        assertEquals("A link lets members in", "member", link.getString("role"))
        val code = link.getString("code")
        phone.tap(By.desc("Close"))

        // Its first book is one of their own.
        phone.tap(phone.button("Reading"), Direction.UP)
        phone.tap("Choose a book")
        phone.sees("In your library")
        phone.tap(BOOK)
        phone.keyboardGoes()
        phone.sees("Choose for the club")
        // The phone's own Back leads to what was found, and not out of the sheet.
        phone.back(to = "In your library")
        phone.tap(BOOK)
        phone.close("Choose for the club")
        phone.until("the club isn't reading it") { books(club).map { it.getString("status") } == listOf("current") }
        phone.tap(By.desc("Set a date to finish $BOOK by"))
        phone.close("Save")
        phone.until("there's no day to finish it by") { !books(club).single().isNull("finish_by") }
        // The next one is in nobody's library yet, and comes from the website's catalog (e2e/outside-world.mjs).
        phone.tap("Books")
        phone.tap("Add a book")
        phone.fill("Search for the club's book", "salt road")
        phone.tap(NEXT)
        phone.close("Choose for the club")
        phone.until("it isn't up next") { books(club).map { it.getString("status") }.sorted() == listOf("current", "upcoming") }
        phone.reaches(By.desc("Options for $NEXT"))
        phone.tap(By.desc("Back"))
        phone.reaches(UP_NEXT)

        phone.tap(By.desc("Back"))
        phone.reaches(By.text(CLUB))
        signOut()

        // The invite waits until somebody is signed in.
        phone.follow("join/$code")
        signIn(joiner)
        phone.sees("You're invited to join")
        phone.sees(CLUB)
        phone.tap("Join club")
        phone.until("they aren't in it") { members(starter).length() == 2 }
        phone.reaches(By.text(BOOK))
        phone.reaches(By.text(Pattern.compile("by \\w+ \\d+ · \\d+ days left")))
        phone.reaches(By.text("You're in the lead at 60%"))
        phone.reaches(UP_NEXT)
        phone.tap(phone.button("Members"), Direction.UP)
        phone.reaches(By.text(STARTER))
        phone.reaches(By.text("At 30%"))
        phone.tap("2 members")
        phone.sees("People")
        phone.reaches(By.text(STARTER))
        phone.reaches(By.text(JOINER))
        phone.reaches(By.text("Leaderboard"))
        phone.tap(By.desc("Back"))

        assertEquals("What a stranger is handed", listOf("[]", "[]", "[]"), listOf("clubs?id", "club_memberships?club_id", "club_books?club_id").map { asks("GET", "rest/v1/$it=eq.$club", reader = stranger).trim() })

        phone.tap("Home")
        phone.reaches(By.desc(Pattern.compile("You 60%, $STARTER 30%\\. Your club finishes by \\w+ \\d+")))
        phone.reaches(By.text("Reading $BOOK"))
        phone.reaches(By.text("You 60%"))
        phone.closeInBackground()
        phone.open()
        phone.tap(By.text("Reading $BOOK"))
        phone.reaches(By.text("You're in the lead at 60%"))

        // An admin can ask people in. Leaving is their own to do.
        asks("POST", "rest/v1/rpc/set_club_member_role", JSONObject(mapOf("p_club" to club, "p_user" to joiner.id, "p_role" to "admin")), starter)
        phone.closeInBackground()
        phone.open()
        // The club's page is still open.
        phone.tap("Members")
        phone.reaches(phone.button("Invite"))
        phone.tap(By.desc("Club settings"))
        phone.tap("Leave $CLUB…")
        phone.tap("Leave the club")
        phone.until("they're still in it") { members(starter).length() == 1 }
        phone.reaches(By.text("Arrange Home"))
        phone.doesNotSee(By.text(CLUB))

        // Back with the same link, and taken out of it while its page is open: that isn't there anymore, and neither is what the phone kept.
        asks("POST", "rest/v1/rpc/redeem_club_invite", JSONObject(mapOf("p_code" to code)), joiner)
        phone.closeInBackground()
        phone.open()
        phone.tap(By.text("Reading $BOOK"))
        phone.reaches(By.text("You're in the lead at 60%"))
        asks("DELETE", "rest/v1/club_memberships?club_id=eq.$club&user_id=eq.${joiner.id}", reader = starter)
        phone.closeInBackground()
        phone.open()
        phone.reaches(By.text("Arrange Home"))
        phone.doesNotSee(By.text(CLUB))
        // Clubs is still open there, from when they joined.
        phone.tap("Social")
        phone.sees("You're not in any clubs yet")
        phone.doesNotSee(By.text(CLUB))
        signOut()

        // The next book ends the first. Then the owner ends the club, for everyone.
        signIn(starter)
        phone.tap(By.text("Reading $BOOK"))
        phone.tap(UP_NEXT)
        phone.tap(By.desc("Options for $NEXT"))
        phone.tap("Start reading it now")
        phone.tap("Start $NEXT")
        phone.until("the next one didn't start") { books(club).associate { it.getJSONObject("book").getString("title") to it.getString("status") } == mapOf(BOOK to "finished", NEXT to "current") }
        phone.reaches(By.text("Share how we rated $BOOK"))
        phone.tap(By.desc("Back"))
        phone.tap(By.desc("Club settings"))
        phone.tap("Delete $CLUB…")
        phone.fill("Type the club's name to confirm", CLUB)
        phone.closeKeyboard()
        phone.tap("Delete the club")
        phone.until("the club is still there") { all("clubs?select=id&id=eq.$club", starter).isEmpty() }
        phone.reaches(By.text("Arrange Home"))
        phone.doesNotSee(By.text(CLUB))
    }

    private fun books(club: String) = all("club_books?select=status,finish_by,book:books(title)&club_id=eq.$club", starter)

    /** Of the only club of [seenBy]. */
    private fun members(seenBy: Reader) = JSONArray(asks("GET", "rest/v1/club_memberships?select=club_id,role", reader = seenBy))

    private companion object {
        /** As reader.mjs named them. */
        const val STARTER = "Gwendolyn Ferris"
        const val JOINER = "Joss Whitlock"
        const val ASKED = "Perpetua Lind"
        const val BOOK = "The Tidal Clock"
        const val NEXT = "The Salt Road"
        const val CLUB = "Slack Water"

        /** The way to its books on the club's page. */
        val UP_NEXT: BySelector = By.clickable(true).hasDescendant(By.text("Up next")).hasDescendant(By.text(NEXT))
    }
}
