package live.bookworms.phone

import androidx.test.ext.junit.runners.AndroidJUnit4
import androidx.test.uiautomator.By
import androidx.test.uiautomator.Direction
import org.json.JSONArray
import org.json.JSONObject
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test
import org.junit.runner.RunWith

/** Somebody new makes the app theirs as it opens the first time, then shows their library card and lets anyone open their page. */
@RunWith(AndroidJUnit4::class)
class MakeItYoursPathTest : PhoneTest() {
    private val reader = reader("making")

    @Test fun aNewReaderMakesItTheirsAndOpensTheirPageToAnyone() {
        signIn(reader)
        // By itself, and it says why.
        phone.sees(By.textStartsWith("A few quick ways to make Book Worms yours."))
        phone.tap("Horror")
        phone.until("the genre isn't saved") { JSONArray(mine("profiles", "favorite_genres", "id")).getJSONObject(0).getJSONArray("favorite_genres").toString() == """["Horror"]""" }
        next(2)
        phone.tap("Find a book")
        phone.tap(By.desc("Add $BOOK"))
        phone.tap(By.desc("Close"))
        phone.sees(By.desc("Remove $BOOK"))
        next(3)
        phone.tap("Paper")
        next(4)
        next(5)
        phone.tap("Walnut")
        next(6)
        phone.tap("Finish")
        phone.doesNotSee(By.text("Step 6 of 6"))
        // It saved all of it before it closed.
        val row = JSONArray(mine("user_settings", "theme,bookcase_shelf")).getJSONObject(0)
        assertTrue("$row", row.getString("theme") == "paper" && row.getString("bookcase_shelf") == "walnut")
        assertFalse("it wasn't told as seen", JSONArray(mine("signup_answers", "make_it_yours_seen_at")).getJSONObject(0).isNull("make_it_yours_seen_at"))

        phone.closeInBackground()
        phone.open()
        phone.tap("You")
        phone.sees(By.desc("Customize your page"))
        phone.reaches(By.desc("Number 1: $BOOK"))
        phone.doesNotSee(By.text("Step 1 of 6"))

        phone.tap(phone.button("Library card"), Direction.UP)
        phone.sees("Show my name")
        phone.tap("Back")
        assertTrue("Anyone can open it before it's switched on", page() == null)
        phone.tap(By.text("Let anyone open my page").hasAncestor(By.checkable(true)))
        phone.until("nobody without an account gets the page") { page()?.getJSONArray("top_books")?.getJSONObject(0)?.getString("title") == BOOK }
        phone.tap(By.text("Let anyone open my page").hasAncestor(By.checkable(true)))
        phone.until("anyone can still open it") { page() == null }
    }

    private fun next(step: Int) {
        phone.tap("Next")
        phone.sees("Step $step of 6")
    }

    private fun mine(table: String, columns: String, key: String = "user_id") = asks("GET", "rest/v1/$table?select=$columns&$key=eq.${reader.id}", reader = reader)

    /** Their page as somebody without an account gets it. */
    private fun page(): JSONObject? = asksAsAnyone("POST", "rest/v1/rpc/public_page", JSONObject(mapOf("p_username" to reader.email.substringBefore('@')))).trim().takeIf { it != "null" }?.let(::JSONObject)

    private companion object {
        const val BOOK = "Harbor Lights"
    }
}
