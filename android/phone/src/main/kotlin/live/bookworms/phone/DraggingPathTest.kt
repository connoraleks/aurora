package live.bookworms.phone

import android.graphics.Point
import androidx.test.ext.junit.runners.AndroidJUnit4
import androidx.test.uiautomator.By
import androidx.test.uiautomator.BySelector
import java.util.regex.Pattern
import org.json.JSONArray
import org.junit.Assert.assertTrue
import org.junit.Test
import org.junit.runner.RunWith

/** Books carried by a finger: into an order that stays, onto each other, and out of the stack again. */
@RunWith(AndroidJUnit4::class)
class DraggingPathTest : PhoneTest() {
    private val reader = reader("dragging")

    @Test fun aReaderMovesTheirBooks() {
        signIn(reader)
        phone.tap("Library")
        phone.sees("3 books")

        // To the front, onto the near edge of the first.
        phone.carry(book("Winter Post")) { spot("Harbor Lights", 0.1f) }
        phone.until("the order isn't kept") { titles() == listOf("Winter Post", "Harbor Lights", "Salt Road") }

        // It's still there when the app was away.
        phone.closeInBackground()
        phone.open()
        phone.sees(book("Salt Road"))
        assertTrue("it stands somewhere else", phone.sees(book("Winter Post")).visibleBounds.right <= phone.sees(book("Harbor Lights")).visibleBounds.left)

        // One onto the middle of another makes a stack.
        phone.carry(book("Salt Road")) { spot("Harbor Lights", 0.5f) }
        phone.doesNotSee(book("Salt Road"))
        phone.until("they aren't stacked") { stacked() == setOf("Harbor Lights", "Salt Road") }

        phone.tap(By.desc(Pattern.compile("Stack .*, 2 books")))
        phone.carry(book("Salt Road")) { phone.sees("Take out of the stack").visibleCenter }
        phone.sees("Taken out of the stack")
        phone.until("it isn't taken out") { "Salt Road" !in stacked() }
    }

    private fun book(title: String): BySelector = By.descStartsWith("$title by ")

    /** So far across a cover, and halfway down. */
    private fun spot(title: String, across: Float) = phone.sees(book(title)).visibleBounds.let { Point(it.left + (it.width() * across).toInt(), it.centerY()) }

    /** What the service has, in their order. */
    private fun titles() = copies("order=library_position").map { it.getJSONObject("book").getString("title") }
    private fun stacked() = copies("stack_id=not.is.null").mapTo(HashSet()) { it.getJSONObject("book").getString("title") }
    private fun copies(which: String) = JSONArray(asks("GET", "rest/v1/user_books?select=book:books(title)&user_id=eq.${reader.id}&$which", reader = reader)).let { all ->
        (0 until all.length()).map(all::getJSONObject)
    }
}
