package live.bookworms.phone

import androidx.test.ext.junit.runners.AndroidJUnit4
import androidx.test.uiautomator.By
import org.json.JSONArray
import org.json.JSONObject
import org.junit.Test
import org.junit.runner.RunWith

/** A page of their own: a line under their name, two favorites and one panel less. It's what a friend gets to see. */
@RunWith(AndroidJUnit4::class)
class YourPagePathTest : PhoneTest() {
    private val reader = reader("dressing")
    private val friend = reader("watching")

    @Test fun aReaderCustomizesTheirPageAndAFriendSeesIt() {
        signIn(reader)
        phone.tap("You")
        phone.tap(By.desc("Customize your page"))

        phone.tap("Status line")
        phone.fill("Your status", STATUS)
        phone.closeKeyboard()
        phone.tap("Save")
        phone.until("the friend doesn't get the status") { seen().optJSONObject("status")?.getString("text") == STATUS }

        phone.tap("Top 8")
        phone.tap("Add a book")
        for (title in FAVORITES) {
            phone.tap(By.desc("Add $title"))
            phone.sees(By.desc("Added. Take $title off your favorites"))
        }
        phone.tap(By.desc("Close"))
        phone.tap("Save")
        phone.until("the friend doesn't get the favorites in their order") { titles(seen().getJSONArray("top_books")) == FAVORITES }

        phone.tap("Arrange your page")
        phone.tap(By.desc("Show Reading stats"))
        phone.tap("Save")
        phone.until("the friend still gets the panel") { seen().getJSONObject("panels").getJSONArray("hidden").toString() == """["reading"]""" }
        // One step's save leaves the others' as they were.
        phone.until("the status went with it") { seen().optJSONObject("status")?.getString("text") == STATUS }

        // And their own page has it all as soon as they're back on it.
        phone.tap(By.desc("Back"))
        phone.reaches(By.descStartsWith("Status: $STATUS"))
        for ((i, title) in FAVORITES.withIndex()) phone.reaches(By.desc("Number ${i + 1}: $title"))
    }

    /** Their page as the service hands it to their friend. */
    private fun seen() = JSONObject(asks("POST", "rest/v1/rpc/profile_space", JSONObject(mapOf("p_user" to reader.id)), friend))

    private fun titles(books: JSONArray) = List(books.length()) { books.getJSONObject(it).getString("title") }

    private companion object {
        const val STATUS = "Up late with a lighthouse"
        val FAVORITES = listOf("Winter Post", "Harbor Lights")
    }
}
