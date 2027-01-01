package live.bookworms.phone

import androidx.test.ext.junit.runners.AndroidJUnit4
import androidx.test.uiautomator.By
import org.json.JSONObject
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test
import org.junit.runner.RunWith

/**
 * A club's library. One looks up a free book and adds it. Another sees who did, starts it there and can't take
 * it off, and the first sees them in it. Once they take it off, whoever started it still has it. A stranger is
 * handed nothing of it and can't add to it.
 */
@RunWith(AndroidJUnit4::class)
class ClubLibraryPathTest : PhoneTest() {
    private val adder = reader("adding")
    private val opener = reader("opening")
    private val stranger = reader("stranger")

    @Test fun aFreeBookIsAddedStartedAndTakenOff() {
        val club = clubOfTwo(CLUB, BOOK, adder, opener)

        signIn(adder)
        toTheLibrary("Free books")
        phone.tap("Add a free book")
        // The website looks it up, here in its made-up catalog (e2e/outside-world.mjs).
        phone.fill("Search for a free book", "time machine")
        phone.closeKeyboard()
        phone.tap(By.desc("Add $FOUND"))
        phone.reaches(By.text("In the library"))
        phone.until("it isn't in the library") { library(club, opener) == listOf(FOUND) }
        phone.tap(By.desc("Close"))
        phone.reaches(By.desc("$FOUND, H. G. Wells, Read or listen"))
        leave()

        signIn(opener)
        toTheLibrary("1 free book")
        phone.tap(By.descStartsWith("$FOUND, "))
        phone.reaches(By.text("LibriVox · read by volunteers"))
        phone.tap("Start reading")
        phone.reaches(phone.button("Log progress"))
        assertEquals("reading", copy(opener, FOUND).getString("status"))
        phone.reaches(By.textStartsWith("$ADDER added it "))
        assertFalse("They can take off somebody else's", phone.afresh().hasObject(By.desc(REMOVE)))
        asks("DELETE", "rest/v1/club_library_books?club_id=eq.$club", reader = opener)
        assertEquals("What's left once they tried", listOf(FOUND), library(club, opener))
        assertEquals("What a stranger is handed", emptyList<String>(), library(club, stranger))
        val book = copy(opener, FOUND).getString("book_id")
        assertRefused("A stranger added to it") { asks("POST", "rest/v1/club_library_books", JSONObject(mapOf("club_id" to club, "book_id" to book, "added_by" to stranger.id)), stranger) }
        phone.tap(By.desc("Close"))
        leave()

        signIn(adder)
        toTheLibrary("1 free book")
        phone.tap(By.desc("$FOUND, H. G. Wells, 1 reading it"))
        phone.reaches(By.text(OPENER))
        phone.tap(By.desc(REMOVE))
        phone.sees("Take $FOUND out of the club library?")
        phone.tap(By.clickable(true).hasDescendant(By.text("Remove")).hasAncestor(By.hasDescendant(By.text("Cancel"))))
        // The sheet goes with the book.
        phone.reaches(By.text("Nothing here yet"))
        assertEquals(emptyList<String>(), library(club, opener))
        assertEquals("Theirs is theirs", "reading", copy(opener, FOUND).getString("status"))
        leave()
    }

    /** From Home to the club's library, which the way there [says] is so far. The app has a tab of that name too. */
    private fun toTheLibrary(says: String) {
        phone.tap(By.text("Reading $BOOK"))
        phone.tap(By.text(says))
        phone.sees("The club never sees which books you have.")
    }

    private fun library(club: String, seenBy: Reader) = all("club_library_books?select=book:books(title)&club_id=eq.$club", seenBy).map { it.getJSONObject("book").getString("title") }

    private fun assertRefused(what: String, ask: () -> Unit) = assertTrue(what, runCatching(ask).exceptionOrNull()?.message.orEmpty().contains(Regex(": 40[0-9] ")))

    private companion object {
        /** As reader.mjs named them. */
        const val ADDER = "Philippa Crane"
        const val OPENER = "Jasper Nunn"
        const val BOOK = "The Glasshouse Tide"
        const val CLUB = "Open Stacks"
        const val FOUND = "The Time Machine"
        const val REMOVE = "Remove $FOUND from the club library"
    }
}
