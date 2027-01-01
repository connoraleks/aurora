package live.bookworms.phone

import androidx.test.ext.junit.runners.AndroidJUnit4
import androidx.test.uiautomator.By
import androidx.test.uiautomator.Direction
import org.json.JSONArray
import org.json.JSONObject
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Test
import org.junit.runner.RunWith

/**
 * One friend recommends a book to another and leaves them a note further on in one they both read. The
 * other takes the book, is told that a note waits but not what it says, and reads it once they're past
 * it. A stranger can't send either of them anything and is handed none of it.
 */
@RunWith(AndroidJUnit4::class)
class NotesPathTest : PhoneTest() {
    private val first = reader("sending")
    private val second = reader("receiving")
    private val stranger = reader("stranger")

    @Test fun aBookIsRecommendedAndANoteWaitsInAnother() {
        signIn(first)
        phone.tap("Library")
        phone.hold(By.descStartsWith("$GIVEN by"))
        phone.tap("Recommend to a friend")
        phone.tap(By.text(SECOND).hasAncestor(By.checkable(true)))
        phone.fill("Why they'd like it (optional)", WHY)
        // The choice above it has the same name.
        phone.tap(By.text("Recommend").hasAncestor(By.clickable(true).checkable(false)))
        phone.doesNotSee(By.text("Share with friends"))

        phone.tap(By.descStartsWith("$SHARED by"), Direction.UP)
        phone.tap("Friends")
        phone.tap("Share with friends")
        phone.tap("Note at a spot")
        phone.sees("It starts where you are now (60%).")
        phone.tap(By.text(SECOND).hasAncestor(By.checkable(true)))
        phone.fill("Your note", WORDS)
        phone.tap("Leave the note")
        phone.reaches(By.text("You left a note at 60% for $SECOND"))
        phone.reaches(By.textStartsWith("Waiting for Magnus at 60%"))
        phone.tap(By.desc("Back"), Direction.UP)
        phone.tap("Home")
        leave(pages = 0)

        // They're told of the one, and of the other only that it's there.
        assertEquals("What they may read", listOf(WHY), notes(second))
        val waiting = JSONArray(asks("POST", "rest/v1/rpc/waiting_notes", JSONObject(), second)).getJSONObject(0)
        assertFalse("They're told what it says", waiting.toString().contains(WORDS))
        assertEquals("What a stranger may read", emptyList<String>(), notes(stranger))
        for (by in listOf(stranger, first)) assertRefused("A stranger sent them something") {
            asks("POST", "rest/v1/friend_notes", JSONObject(mapOf("author_id" to by.id, "recipient_id" to second.id, "book_id" to copy(second, SHARED).getString("book_id"), "kind" to "recommend")), stranger)
        }

        signIn(second)
        phone.tap("Social")
        phone.reaches(By.text("“$WHY”"))
        phone.reaches(By.text("$FIRST left you a note in $SHARED"))
        phone.doesNotSee(By.text(WORDS))
        phone.tap(By.desc("Want to read, $GIVEN"), Direction.UP)
        phone.doesNotSee(By.text("“$WHY”"))
        assertEquals("want_to_read", copy(second, GIVEN).getString("status"))

        phone.tap("Home")
        phone.tap(phone.button("Log progress"), Direction.UP)
        phone.fill("Page you're on", "130")
        phone.tap("Save")
        phone.doesNotSee(By.text("Save"))
        phone.tap("Social")
        phone.reaches(By.text(WORDS))
        phone.reaches(By.text("$FIRST left you a note at 60% in $SHARED"))
        phone.tap("Home")
        leave(pages = 0)

        signIn(first)
        phone.tap("Library")
        phone.tap(By.descStartsWith("$GIVEN by"))
        phone.tap("Friends")
        phone.reaches(By.textStartsWith("Magnus has it in their library"))
        phone.tap(By.desc("Back"), Direction.UP)
        phone.tap(By.descStartsWith("$SHARED by"), Direction.UP)
        phone.tap("Friends")
        phone.reaches(By.textStartsWith("Magnus reached it"))
        phone.tap(By.desc("Back"), Direction.UP)
        phone.tap("Home")
        leave(pages = 0)
    }

    /** The words of every note [seenBy] is handed. */
    private fun notes(seenBy: Reader) = all("friend_notes?select=body", seenBy).map { it.getString("body") }

    private companion object {
        /** As reader.mjs named them. */
        const val FIRST = "Delphine Ashby"
        const val SECOND = "Magnus Thorne"
        const val GIVEN = "The Clockwork Pear"
        const val SHARED = "The Night Archive"
        const val WHY = "The gardener is you."
        const val WORDS = "The lamp was never lit!"
    }
}
