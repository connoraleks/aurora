package live.bookworms.phone

import androidx.test.ext.junit.runners.AndroidJUnit4
import androidx.test.uiautomator.By
import androidx.test.uiautomator.Direction
import org.json.JSONArray
import org.json.JSONObject
import org.junit.Assert.assertTrue
import org.junit.Test
import org.junit.runner.RunWith

/** Settings and a theme kept through a restart, a note to the people who make the app, and an account that goes for good. */
@RunWith(AndroidJUnit4::class)
class SettingsPathTest : PhoneTest() {
    private val reader = reader("settling")

    @Test fun aReaderSettlesInAndLeavesForGood() {
        signIn(reader)
        phone.tap(By.desc("Settings"))
        phone.fill("Name", "Rowan Vale")
        phone.closeKeyboard()
        // A name saves by itself, and a username waits.
        phone.until("the name isn't kept") { profile().getString("display_name") == "Rowan Vale" }
        val username = profile().getString("username").take(20) + "_rv"
        phone.fill("Username", username)
        phone.closeKeyboard()
        phone.tap("Save")
        phone.until("the username isn't kept") { profile().getString("username") == username }
        phone.doesNotSee(phone.button("Save"))

        pick("Celebrate with", "Nothing")
        phone.until("what plays isn't kept") { kept("finish_moment") == "none" }
        pick("Who can see my reading", "Friends only")
        phone.until("who sees it isn't kept") { kept("shelf_visibility") == "friends" }

        // A theme is worn by the whole app, here and on your page.
        // It stands further up than the last question.
        phone.tap(phone.button("Theme and colors"), Direction.UP)
        phone.tap("Paper")
        phone.tap("Old library")
        phone.tap("Save")
        phone.until("the theme isn't kept") { kept("theme") == "paper" && kept("backdrop", "profile_pages") == "library" }
        // It closes once the app has heard so too, and only then is this the page to come back to.
        phone.doesNotSee(phone.button("Save"))

        // The page is where it was, with all of it.
        phone.closeInBackground()
        phone.open()
        phone.reaches(By.text("Friends only"))
        phone.reaches(By.text("Nothing"), Direction.UP)
        phone.reaches(By.text("Paper, Old library"), Direction.UP)
        phone.reaches(By.text("Rowan Vale"), Direction.UP)

        phone.tap("Send feedback")
        phone.fill("Your feedback", "The gear was easy to find.")
        phone.closeKeyboard()
        phone.tap("Send")
        phone.sees("Thanks! We read every note.")

        // What the website says is new, which this account is too young to be told by itself.
        phone.tap("What's new")
        phone.reaches(By.text("Every series has a page"))
        phone.tap(By.desc("Back"))

        phone.tap("Delete account…")
        phone.fill("Type $username to confirm", username)
        phone.closeKeyboard()
        phone.tap("Delete my account")
        phone.sees("Welcome in")
        assertTrue("They can still sign in", runCatching { profile() }.isFailure)
    }

    private fun pick(question: String, answer: String) {
        phone.tap(question)
        phone.tap(answer)
    }

    private fun profile(): JSONObject = JSONArray(asks("GET", "rest/v1/profiles?select=display_name,username&id=eq.${reader.id}", reader = reader)).getJSONObject(0)
    private fun kept(column: String, table: String = "user_settings"): String? = JSONArray(asks("GET", "rest/v1/$table?select=$column&user_id=eq.${reader.id}", reader = reader)).optJSONObject(0)?.getString(column)
}
