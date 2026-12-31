package live.bookworms.phone

import androidx.test.ext.junit.runners.AndroidJUnit4
import androidx.test.uiautomator.By
import androidx.test.uiautomator.BySelector
import androidx.test.uiautomator.Direction
import java.util.regex.Pattern
import org.json.JSONArray
import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Test
import org.junit.runner.RunWith

/** Keeping a library in order: finding a book in it, a series together, several at once, tags, and all of it as a file. */
@RunWith(AndroidJUnit4::class)
class LibraryPathTest : PhoneTest() {
    private val reader = reader("shelving")

    @Test fun aReaderKeepsTheirLibraryInOrder() {
        signIn(reader)
        phone.tap("Library")
        phone.sees("4 books")

        // By a writer's name.
        phone.tap(By.desc("Search your library"))
        phone.fill("Search your books by title, author or series", "duarte")
        phone.sees("“duarte”: 1 of 4 books")
        phone.sees(book("Salt Road"))
        phone.doesNotSee(book("Harbor Lights"))
        // The keyboard goes with the box. However long that takes, Back would leave the Library.
        phone.tap(By.desc("Close search"))
        phone.sees(book("Harbor Lights"))

        // Their series together, in its order, though it was added the other way around.
        phone.tap(By.desc("Filter and view"))
        phone.tap("Series")
        phone.tap(By.desc("Close"))
        phone.sees("The Harbor Years")
        phone.sees(By.desc("Harbor Lights by Ida Moss, book 1"))
        phone.sees(By.desc("Harbor Storm by Ida Moss, book 2"))

        // Two at once, and back.
        phone.tap(By.desc("Filter and view"))
        phone.tap("Select books")
        phone.sees("None selected")
        for (title in SERIES) phone.tap(book(title))
        phone.sees("2 selected")
        phone.tap("Move to…")
        phone.tap("Reading now")
        phone.sees("Moved 2 books to Reading now")
        assertEquals(listOf("reading", "reading"), SERIES.map(::status))
        phone.tap("Undo")
        phone.until("they weren't moved back") { SERIES.map(::status) == listOf("finished", "finished") }

        // A tag of their own, and from the book to all that have it.
        phone.tap(book("Salt Road"))
        phone.tap("Tags")
        phone.fill("New tag", "beach read")
        phone.tap("Add tag")
        phone.closeKeyboard()
        phone.until("the tag isn't kept") {
            JSONArray(asks("GET", "rest/v1/book_tags?select=tag&user_id=eq.${reader.id}", reader = reader)).let { it.length() == 1 && it.getJSONObject(0).getString("tag") == "beach read" }
        }
        // It stands at the top of the page.
        phone.tap(By.desc("Your tag beach read"), Direction.UP)
        phone.sees("beach read: 1 of 4 books")
        phone.tap("Clear")
        phone.sees(book("Harbor Lights"))

        // All of it as a file, where the phone keeps files.
        phone.shell("find $DOWNLOADS -name $FILES -delete")
        phone.tap("You")
        phone.tap(By.desc("Settings"))
        phone.tap("Library for Goodreads (CSV)")
        phone.tap(SAVE)
        phone.sees("Saved. Goodreads, StoryGraph and Hardcover can import it.")
        val file = phone.shell("find $DOWNLOADS -name $FILES")
        assertTrue("No file: $file", file.endsWith(".csv"))
        val lines = phone.shell("cat $file")
        for (title in SERIES + "Salt Road" + "Winter Post") assertTrue("$title isn't in it: $lines", title in lines)
        phone.shell("rm $file")
    }

    private fun book(title: String): BySelector = By.descStartsWith("$title by ")
    private fun status(title: String) = copy(reader, title).getString("status")

    private companion object {
        /** reader.mjs makes these. */
        val SERIES = listOf("Harbor Lights", "Harbor Storm")

        const val DOWNLOADS = "/sdcard/Download/"
        const val FILES = "book-worms-library-*.csv"

        /** On Android's own page. */
        val SAVE: BySelector = By.text(Pattern.compile("(?i)save")).clickable(true).enabled(true)
    }
}
