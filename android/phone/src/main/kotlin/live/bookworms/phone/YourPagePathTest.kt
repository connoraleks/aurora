package live.bookworms.phone

import androidx.test.ext.junit.runners.AndroidJUnit4
import androidx.test.uiautomator.By
import org.json.JSONArray
import org.json.JSONObject
import org.junit.Assert.assertTrue
import org.junit.Test
import org.junit.runner.RunWith

/** A page of their own: a line under their name, two favorites, one panel less, a bookplate and a picture, and a note in its guestbook. It's what a friend gets to see. */
@RunWith(AndroidJUnit4::class)
class YourPagePathTest : PhoneTest() {
    private val reader = reader("dressing")
    private val friend = reader("watching")

    @Test fun aReaderCustomizesTheirPageAndAFriendSeesIt() {
        signIn(reader)
        openCustomize()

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

    @Test fun aReaderMakesABookplateAndItIsTheirPicture() {
        signIn(reader)
        openCustomize()
        phone.tap("Bookplate")
        phone.tap("Make a bookplate")
        phone.tap(By.desc("Navy"))
        phone.tap(By.desc("Cat"))
        phone.tap("Save")
        phone.until("the friend doesn't get the bookplate") { shown().optJSONObject("bookplate")?.run { getString("ink") == "navy" && getString("motif") == "cat" } == true }
        phone.tap(By.desc("Back"))
        phone.sees(By.descContains("bookplate: cat"))

        phone.tap(By.desc("Settings"))
        phone.tap("Add a picture")
        phone.tap("Use my bookplate")
        phone.tap("Save")
        val plate = pictured("bookplate-")
        phone.tap("Change picture")
        phone.tap(By.desc("Fox"))
        phone.tap("Save")
        val fox = pictured("ready-fox-")
        // The one before is gone from the shelf where pictures are kept.
        phone.until("the first picture is still there") { runCatching { picture(plate) }.isFailure }
        check("PNG" in picture(fox)) { "$fox is no picture" }
    }

    @Test fun aFriendSignsTheGuestbookAndItsOwnerTidiesIt() {
        signIn(friend)
        phone.tap("Social")
        // In the row of faces, whatever it says of them after their name.
        phone.hold(By.clickable(true).hasDescendant(By.descStartsWith("Dressing Reader"), 1))
        phone.tap("Sign guestbook")
        phone.fill("Sign Dressing's guestbook", NOTE)
        phone.seesAboveKeyboard("Post note")
        phone.tap("Post note")
        phone.until("the owner doesn't get the note") { notes(reader) == listOf(NOTE) }
        phone.closeKeyboard()
        phone.reaches(By.text(NOTE))
        assertTrue("A stranger can sign", runCatching { asks("POST", "rest/v1/guestbook_entries", JSONObject(mapOf("profile_id" to reader.id, "body" to "Hello?")), reader("stranger")) }.isFailure)
        phone.tap(By.desc("Back"))
        signOut()

        signIn(reader)
        phone.tap("You")
        phone.sees(By.desc("Customize your page"))
        phone.tap(By.desc("More for Watching Reader's note"))
        phone.tap("Remove")
        phone.tap(By.clickable(true).hasDescendant(By.text("Remove")).hasAncestor(By.hasDescendant(By.text("Cancel"))))
        phone.until("the friend still has the note") { notes(friend).isEmpty() }
        phone.doesNotSee(By.text(NOTE))
    }

    /** What's in the guestbook, as the service hands it to [to]. */
    private fun notes(to: Reader) = JSONArray(asks("GET", "rest/v1/guestbook_entries?select=body&profile_id=eq.${reader.id}", reader = to)).let { rows -> List(rows.length()) { rows.getJSONObject(it).getString("body") } }

    /** The page has to be there first: a tap on what isn't there yet goes looking for it down the page. */
    private fun openCustomize() {
        phone.tap("You")
        phone.sees(By.desc("Customize your page"))
        phone.tap(By.desc("Customize your page"))
    }

    /** The address of their picture as their friend gets it, once it's this kind. There's a file at it. */
    private fun pictured(kind: String): String {
        phone.until("the friend doesn't get the $kind picture") { "/$kind" in shown().optString("avatar_url") }
        return shown().getString("avatar_url").also { check("PNG" in picture(it)) { "$it is no picture" } }
    }

    private fun picture(address: String) = asks("GET", address.substringAfter(":${Phone.SUPABASE}/"), reader = friend)

    /** Their name and picture as their friend may read them. */
    private fun shown() = JSONArray(asks("GET", "rest/v1/profiles?select=avatar_url,bookplate&id=eq.${reader.id}", reader = friend)).getJSONObject(0)

    /** Their page as the service hands it to their friend. */
    private fun seen() = JSONObject(asks("POST", "rest/v1/rpc/profile_space", JSONObject(mapOf("p_user" to reader.id)), friend))

    private fun titles(books: JSONArray) = List(books.length()) { books.getJSONObject(it).getString("title") }

    private companion object {
        const val NOTE = "You have to read Harbor Lights next."
        const val STATUS = "Up late with a lighthouse"
        val FAVORITES = listOf("Winter Post", "Harbor Lights")
    }
}
