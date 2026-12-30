package live.bookworms.phone

import androidx.test.ext.junit.runners.AndroidJUnit4
import androidx.test.uiautomator.By
import androidx.test.uiautomator.Direction
import org.json.JSONArray
import org.junit.Assert.assertEquals
import org.junit.Test
import org.junit.runner.RunWith

/** A goal for the year, a day to finish a book by, and a Home without what they don't use. */
@RunWith(AndroidJUnit4::class)
class GoalsPathTest : PhoneTest() {
    private val reader = reader("aiming")

    @Test fun aReaderSetsGoalsAndArrangesHome() {
        signIn(reader)
        phone.sees("CONTINUE READING")

        // In December it's next year's, so only the number is looked at.
        phone.tap("Set a goal")
        phone.sees("Goals")
        phone.tap("Set a goal")
        phone.sees("Reading goal")
        phone.tap("Save")
        phone.doesNotSee(By.text("Reading goal"))
        phone.until("the goal isn't kept") { kept("reading_goals").run { length() == 1 && getJSONObject(0).getInt("books") == 12 } }

        phone.tap("Pick a book")
        phone.tap(By.desc("The Lantern Keeper, Mara Ellison"))
        phone.sees("Finish by a date")
        phone.tap("Save")
        phone.doesNotSee(By.text("Finish by a date"))
        phone.reaches(By.desc("Change the date for The Lantern Keeper"))
        assertEquals(1, JSONArray(asks("GET", "rest/v1/finish_goals?select=finish_by", reader = reader)).length())

        // Home knows of the goal, and has a card less.
        phone.device.pressBack()
        phone.reaches(By.text("See your goals"))
        phone.tap("Arrange Home")
        phone.tap(By.desc("Show Continue reading"))
        phone.reaches(By.text("Hidden from Home"))
        phone.tap("Save")
        phone.doesNotSee(By.text("Back to the usual Home"))
        phone.reaches(By.text("Reading"), Direction.UP)
        phone.doesNotSee(By.text("CONTINUE READING"))
        assertEquals("current", kept("user_settings").getJSONObject(0).getJSONArray("home_hidden").join(",").trim('"'))
    }

    private fun kept(table: String) = JSONArray(asks("GET", "rest/v1/$table?select=*&user_id=eq.${reader.id}", reader = reader))
}
