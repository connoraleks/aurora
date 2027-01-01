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
 * One reader lends a friend a paper book: it goes on the shelf friends see, the friend asks for it with a word,
 * gets it, and gives it back. Only whose book it is says who gets it, and a stranger is told nothing of it.
 */
@RunWith(AndroidJUnit4::class)
class LendingPathTest : PhoneTest() {
    private val owner = reader("lending")
    private val friend = reader("borrowing")
    private val stranger = reader("stranger")

    @Test fun aFriendBorrowsABookAndGivesItBack() {
        signIn(owner)
        phone.tap("Library")
        phone.tap(cover("$BOOK by"))
        // How it's lent is known now, so the menu puts it on the shelf with one tap.
        phone.reaches(By.text("Off"))
        phone.tap(By.desc("Back"), Direction.UP)
        phone.hold(cover("$BOOK by"))
        phone.tap("Lend this copy")
        phone.sees("Friends can now borrow your paper copy")
        phone.hold(cover("$BOOK by"))
        phone.tap("Lend this copy")
        phone.fill("Note for whoever has it", NOTE)
        phone.closeKeyboard()
        phone.tap("Save note")
        phone.doesNotSee(By.text("Save note"))
        phone.tap(By.desc("Cancel"), Direction.UP)
        phone.tap("Home")
        leave(pages = 0)

        // Only friends find it, and only its owner lends it.
        val copy = copy(owner, BOOK).getString("id")
        assertEquals("What its friend may borrow", listOf(copy), rows("friends_lending", friend).map { it.getString("user_book_id") })
        assertEquals("What a stranger may borrow", emptyList<JSONObject>(), rows("friends_lending", stranger))
        assertRefused("A stranger asked for it") { calls("ask_to_borrow", stranger, "p_user_book" to copy) }
        for (by in listOf(stranger, friend)) assertRefused("Somebody else put it on the shelf") {
            calls("set_lending", by, "p_user_book" to copy, "p_on" to true, "p_remind_days" to 28, "p_note" to NOTE)
        }

        signIn(friend)
        phone.tap("Social")
        phone.reaches(By.text("1 you can borrow now"))
        phone.tap("Friends' lending shelf")
        phone.tap(cover("$BOOK, Euphemia's copy"))
        phone.fill("Add a message", WORDS)
        phone.closeKeyboard()
        phone.tap("Ask to borrow")
        phone.reaches(By.text("Take back your request"))
        home()
        val loan = rows("my_borrowing", friend).single().getString("id")
        for (by in listOf(stranger, friend)) assertRefused("Somebody else lent it") { calls("answer_loan_request", by, "p_loan" to loan, "p_lend" to true) }
        assertEquals("What a stranger reads of it", emptyList<JSONObject>(), all("book_loans?select=*", stranger))

        signIn(owner)
        phone.tap("Social")
        phone.reaches(By.text("Lucian would like to borrow it"))
        phone.reaches(By.text("“$WORDS”"))
        phone.tap(By.desc("Lend it: $BOOK"))
        phone.doesNotSee(By.text("“$WORDS”"))
        phone.tap("Library")
        phone.tap(By.desc("Shelf"), Direction.UP)
        phone.tap("Lending (1)")
        phone.reaches(By.text("With friends"))
        phone.reaches(cover("$BOOK by $AUTHOR, Back "))
        phone.tap("Home")
        leave(pages = 0)
        assertRefused("A stranger gave it back") { calls("return_loan", stranger, "p_loan" to loan) }
        assertEquals("It's in the friend's library", "want_to_read", copy(friend, BOOK).getString("status"))

        signIn(friend)
        phone.tap("Library")
        phone.tap(By.desc("Shelf"), Direction.UP)
        phone.tap("Borrowed (1)")
        phone.reaches(By.text("From friends"))
        phone.tap(cover("$BOOK by $AUTHOR, By "))
        phone.reaches(By.text("Borrowed from Euphemia"))
        phone.reaches(By.textContains("“$NOTE”"))
        phone.tap(By.desc("I gave it back: $BOOK"))
        phone.doesNotSee(By.text("Borrowed from Euphemia"))
        assertEquals("They have it still", emptyList<JSONObject>(), rows("my_borrowing", friend))
        val back = rows("my_lending", owner).single()
        assertTrue("It isn't home", back.isNull("loan") && back.getBoolean("on"))
        phone.tap(By.desc("Back"), Direction.UP)
        phone.tap("Home")
        leave(pages = 0)
    }

    private fun cover(says: String) = By.descStartsWith(says)

    /** From the copy's page, over the shelf it's on, and somebody else picks up the phone. */
    private fun home() {
        repeat(2) { phone.tap(By.desc("Back"), Direction.UP) }
        phone.tap("Home")
        leave(pages = 0)
    }

    private fun rows(name: String, seenBy: Reader) = JSONArray(calls(name, seenBy)).let { found -> List(found.length(), found::getJSONObject) }

    private fun calls(name: String, by: Reader, vararg with: Pair<String, Any>) = asks("POST", "rest/v1/rpc/$name", JSONObject(mapOf(*with)), by)

    private companion object {
        /** As reader.mjs named them. Its owner is Euphemia Drake, and the friend Lucian Moor. */
        const val BOOK = "The Marble Heron"
        const val AUTHOR = "Wen Aldous"
        const val NOTE = "Mind the loose map"
        const val WORDS = "Any time after the fair"
    }
}
