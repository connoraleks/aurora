package live.bookworms.phone

import androidx.test.ext.junit.runners.AndroidJUnit4
import androidx.test.uiautomator.By
import androidx.test.uiautomator.BySelector
import androidx.test.uiautomator.Direction
import java.util.regex.Pattern
import org.json.JSONArray
import org.junit.Assert.assertEquals
import org.junit.Test
import org.junit.runner.RunWith

/** Stacks: one made of three books, opened, named, a book out and back in, and taken apart. Then every series as one, and the books as spines on oak, with a keepsake among them. */
@RunWith(AndroidJUnit4::class)
class StacksPathTest : PhoneTest() {
    private val reader = reader("stacking")

    @Test fun aReaderStacksTheirBooks() {
        signIn(reader)
        // What they read before earned them their first achievement.
        phone.sees("You've earned 1 achievement")
        phone.close("Nice")
        phone.tap("Library")
        phone.sees("4 books")

        // One of three books.
        phone.tap(By.desc("Filter and view"))
        phone.tap("Select books")
        phone.sees("None selected")
        for (title in listOf("Harbor Lights", "Harbor Storm", "Winter Post")) phone.tap(book(title))
        phone.sees("3 selected")
        phone.tap(By.desc("More for these books"))
        phone.tap("Stack")
        phone.sees("Stacked 3 books")
        assertEquals(listOf(3), stacks().map { it.second })

        // It opens on those three alone.
        phone.tap(By.desc(Pattern.compile("Stack .*, 3 books")))
        phone.sees(book("Harbor Lights"))
        phone.sees(book("Winter Post"))
        phone.doesNotSee(book("Salt Road"))

        phone.tap(By.desc("Stack options"))
        phone.tap("Rename…")
        phone.fill("Name", "Rainy days")
        phone.closeKeyboard()
        phone.tap("Save")
        phone.sees("Rainy days")
        phone.until("the new name isn't kept") { stacks() == listOf("Rainy days" to 3) }

        // One out, and back in.
        phone.hold(book("Winter Post"))
        phone.tap("Take out of “Rainy days”")
        phone.sees("Taken out of the stack")
        phone.doesNotSee(book("Winter Post"))
        assertEquals(listOf("Rainy days" to 2), stacks())
        phone.tap("Undo")
        phone.sees(book("Winter Post"))
        phone.until("it isn't back in the stack") { stacks() == listOf("Rainy days" to 3) }

        // Taken apart, its books stay.
        phone.tap(By.desc("Stack options"))
        phone.tap("Unstack all")
        phone.sees("Unstack “Rainy days”?")
        phone.tap("Unstack all")
        phone.sees("Unstacked 3 books")
        phone.sees(book("Harbor Storm"))
        assertEquals(emptyList<Pair<String, Int>>(), stacks())

        // Every series as one stack, and back.
        stackSeries()
        val series = By.desc("Stack The Harbor Years, 2 books")
        phone.sees(series)
        phone.doesNotSee(book("Harbor Lights"))
        phone.tap(series)
        phone.sees(By.desc("Harbor Lights by Ida Moss, book 1"))
        phone.sees(By.desc("Harbor Storm by Ida Moss, book 2"))
        phone.tap(By.desc("Back"))
        stackSeries()
        phone.sees(book("Harbor Lights"))
        phone.doesNotSee(series)

        // Spine-out on oak, also the next time. The bookend beside them comes with a stamp the app has counted by itself.
        val cover = phone.wide(book("Harbor Lights"))
        phone.tap(By.desc("Filter and view"))
        phone.tap("Spines")
        phone.tap("Oak")
        phone.until("the shelves' style isn't kept") { settings("bookcase_shelf") == "oak" }
        phone.until("the app never had the stamps counted") { stamps().contains("bookworm") }
        phone.tap("Bookcase look")
        phone.tap(By.desc("Right bookend, Bookworm stamp"))
        phone.sees(By.desc("Right bookend, Bookworm stamp, Number 1 on the shelf"))
        phone.tap("Save")
        phone.tap(bookend)
        phone.sees("Earned by: finish your first book")
        phone.tap("Move to")
        phone.tap(By.text("Want to read").hasAncestor(By.checkable(true)))
        phone.until("where the bookend stands isn't kept") { settings("bookcase_keepsake_spots->bookends->>section") == "want_to_read" }
        assertEquals("""["bookends"]""", settings("bookcase_keepsakes"))
        val asSpine = { phone.wide(book("Harbor Lights")) < cover / 2 }
        phone.until("the books don't stand spine-out", done = asSpine)
        phone.closeInBackground()
        phone.open()
        phone.sees(By.desc("Filter and view"))
        phone.until("the books don't stand spine-out after the app was closed", done = asSpine)
        phone.reaches(bookend)
        phone.tap(By.desc("Filter and view"), Direction.UP)
        // What is picked is told to Android as checked, for all but a tab.
        phone.sees(By.checked(true).hasDescendant(By.text("Oak")))
        phone.tap(By.desc("Close"))
        phone.tap(book("Harbor Lights"))
        phone.reaches(By.desc("Status: Finished"))
    }

    private fun stackSeries() {
        phone.tap(By.desc("Filter and view"))
        phone.tap("Stack series")
        phone.tap(By.desc("Close"))
    }

    private fun book(title: String): BySelector = By.descStartsWith("$title by ")

    private val bookend = By.desc("Right bookend, a keepsake from the Bookworm stamp")

    /** What the service has of their bookcase. */
    private fun settings(what: String): String? =
        JSONArray(asks("GET", "rest/v1/user_settings?select=it:${what.replace(">", "%3E")}&user_id=eq.${reader.id}", reader = reader)).optJSONObject(0)?.optString("it")

    private fun stamps(): String = asks("GET", "rest/v1/user_achievements?select=key&user_id=eq.${reader.id}", reader = reader)

    /** What the service has: each stack's name, and how many books are in it. */
    private fun stacks(): List<Pair<String, Int>> =
        JSONArray(asks("GET", "rest/v1/book_stacks?select=name,user_books(count)&user_id=eq.${reader.id}", reader = reader)).let { all ->
            (0 until all.length()).map(all::getJSONObject).map { it.getString("name") to it.getJSONArray("user_books").getJSONObject(0).getInt("count") }
        }
}
