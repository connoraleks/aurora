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
 * One says something about the page they're on, which another in the club hasn't come to yet: they're told
 * that it waits, and neither the app nor the database hands them a word of it. Once they've read that far
 * they read it, put an emoji on it and answer, with Android closing the app halfway. The first is told that there's
 * something new. A stranger is handed nothing.
 */
@RunWith(AndroidJUnit4::class)
class DiscussionPathTest : PhoneTest() {
    private val ahead = reader("leading")
    private val behind = reader("trailing")
    private val stranger = reader("stranger")

    @Test fun whatIsSaidWaitsUntilYouHaveReadThatFar() {
        val club = club()

        signIn(ahead)
        phone.tap(By.text("Reading $BOOK"))
        phone.tap("Discussion")
        phone.sees("No comments yet")
        phone.tap("What did you think?")
        phone.sees(By.textStartsWith("Page 120, where I am"))
        phone.sees("Opens for each person at 60%.")
        phone.fill("What did you think?", WORDS)
        phone.closeKeyboard()
        phone.tap("Post")
        phone.reaches(By.text("Page 120"))
        phone.reaches(By.text(WORDS))
        val said = comments(club, ahead).single()
        assertEquals("Where it's about", 60.0, said.getDouble("anchor_percent"), 0.0)
        phone.tap(By.desc("Back"))
        phone.tap(By.desc("Back"))
        phone.reaches(By.text("Arrange Home"))
        signOut()

        signIn(behind)
        phone.tap(By.text("Reading $BOOK"))
        phone.tap("Discussion")
        phone.reaches(By.text("1 comment further ahead, the next at 60%. Keep reading to unlock."))
        phone.reaches(By.text("Nothing you can see yet"))
        phone.doesNotSee(By.textContains(WORDS))
        assertEquals("What who isn't there yet is handed", emptyList<String>(), comments(club, behind).map { it.toString() })
        assertEquals("What a stranger is handed", emptyList<String>(), comments(club, stranger).map { it.toString() })

        // They read on, and log it where they are.
        phone.tap(phone.button("Log progress"), Direction.UP)
        phone.fill("Page you're on", "130")
        phone.tap("Save")
        phone.doesNotSee(By.text("Save"))
        phone.reaches(By.text(WORDS))
        phone.tap(By.desc("Add a reaction"))
        phone.tap(By.desc("Agree"))
        phone.reaches(By.descStartsWith("Agree, 1"))
        phone.tap("Reply")
        phone.sees("Replying to $AHEAD")
        phone.fill("Write a reply…", ANSWER)
        phone.closeKeyboard()
        phone.closeInBackground()
        phone.open()
        phone.sees("Replying to $AHEAD")
        phone.sees(ANSWER)
        phone.tap("Reply")
        phone.doesNotSee(By.text("Replying to $AHEAD"))
        phone.reaches(By.text(ANSWER))
        val answer = comments(club, behind).single { it.getString("author_id") == behind.id }
        assertEquals("What it answers, and where", said.getString("id") to 60.0, answer.getString("parent_id") to answer.getDouble("anchor_percent"))
        phone.tap(By.desc("Back"))
        phone.tap(By.desc("Back"))
        phone.reaches(By.text("Arrange Home"))
        signOut()

        // The answer is news to whom it was given, until they've read it.
        signIn(ahead)
        phone.tap(By.text("Reading $BOOK"))
        phone.reaches(By.text("1 new"))
        phone.tap("Discussion")
        phone.reaches(By.text(ANSWER))
        phone.reaches(By.descStartsWith("Agree, 1"))
        phone.tap(By.desc("Back"))
        phone.reaches(phone.button("Discussion"))
        phone.doesNotSee(By.text("1 new"))
    }

    /** A club of the two that reads the book both are in. */
    private fun club(): String {
        val club = asks("POST", "rest/v1/rpc/create_club", JSONObject(mapOf("p_name" to CLUB)), ahead).trim().trim('"')
        asks("POST", "rest/v1/club_invites", JSONObject(mapOf("club_id" to club)), ahead)
        val code = all("club_invites?select=code&club_id=eq.$club", ahead).single().getString("code")
        asks("POST", "rest/v1/rpc/redeem_club_invite", JSONObject(mapOf("p_code" to code)), behind)
        asks("POST", "rest/v1/club_books", JSONObject(mapOf("club_id" to club, "book_id" to copy(ahead, BOOK).getString("book_id"), "status" to "current")), ahead)
        return club
    }

    private fun comments(club: String, seenBy: Reader) = all("comments?select=id,author_id,parent_id,anchor_percent,body&club_id=eq.$club", seenBy)

    private fun all(question: String, seenBy: Reader) = JSONArray(asks("GET", "rest/v1/$question", reader = seenBy)).let { found -> List(found.length(), found::getJSONObject) }

    private companion object {
        /** As reader.mjs named them. */
        const val AHEAD = "Maren Oakes"
        const val BOOK = "The Hollow Bell"
        const val CLUB = "Third Shelf"
        const val WORDS = "The bell was never lost."
        const val ANSWER = "I had to read that page twice."
    }
}
