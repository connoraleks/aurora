package live.bookworms.phone

import androidx.test.ext.junit.runners.AndroidJUnit4
import androidx.test.uiautomator.By
import androidx.test.uiautomator.BySelector
import org.json.JSONArray
import org.junit.Assert.assertEquals
import org.junit.Test
import org.junit.runner.RunWith

/** A shelf of their own: made for two books at once, filled, named anew and taken down, while its books stay. */
@RunWith(AndroidJUnit4::class)
class OwnShelvesPathTest : PhoneTest() {
    private val reader = reader("arranging")

    @Test fun aReaderMakesAShelfOfTheirOwn() {
        signIn(reader)
        phone.tap("Library")
        phone.sees("3 books")

        // For two books at once.
        phone.tap(By.desc("Filter and view"))
        phone.tap("Select books")
        phone.sees("None selected")
        for (title in listOf("Salt Road", "Winter Post")) phone.tap(book(title))
        phone.sees("2 selected")
        phone.tap("Add to shelf…")
        phone.tap("New shelf…")
        phone.fill("Name", "Rainy days")
        phone.closeKeyboard()
        phone.tap("Save")
        phone.sees("Added 2 books to Rainy days")
        assertEquals(mapOf("Rainy days" to 2), shelves())

        // It opens under its name, with those two alone.
        phone.tap(By.desc("Shelf"))
        phone.tap("Rainy days (2)")
        phone.sees(book("Salt Road"))
        phone.doesNotSee(book("Harbor Lights"))

        // One more of theirs.
        phone.tap(By.desc("Add books"))
        phone.sees("Add to Rainy days")
        phone.fill("Search for books to add to Rainy days", "harbor")
        phone.closeKeyboard()
        phone.tap(By.desc("Add Harbor Lights"))
        phone.sees(By.desc("Added. Take Harbor Lights off this shelf"))
        phone.until("it isn't on the shelf") { shelves() == mapOf("Rainy days" to 3) }
        phone.tap(By.desc("Close"))
        phone.sees(book("Harbor Lights"))

        phone.tap(By.desc("Shelf"))
        phone.tap("Rename this shelf")
        phone.fill("Name", "Stormy days")
        phone.closeKeyboard()
        phone.tap("Save")
        phone.sees("Stormy days")
        phone.until("the new name isn't kept") { shelves() == mapOf("Stormy days" to 3) }

        // The shelf goes, and its books stay.
        phone.tap(By.desc("Shelf"))
        phone.tap("Delete this shelf")
        phone.tap("Delete shelf")
        phone.sees("All books")
        phone.until("the shelf is still there") { shelves().isEmpty() }
        phone.sees("3 books")
        phone.sees(book("Harbor Lights"))
    }

    private fun book(title: String): BySelector = By.descStartsWith("$title by ")

    /** What the service has: each shelf's name, and how many books stand on it. */
    private fun shelves(): Map<String, Int> =
        JSONArray(asks("GET", "rest/v1/collections?select=name,collection_books(count)&user_id=eq.${reader.id}", reader = reader)).let { all ->
            (0 until all.length()).map(all::getJSONObject).associate { it.getString("name") to it.getJSONArray("collection_books").getJSONObject(0).getInt("count") }
        }
}
