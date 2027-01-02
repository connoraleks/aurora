package live.bookworms.phone

import androidx.test.ext.junit.runners.AndroidJUnit4
import androidx.test.uiautomator.By
import androidx.test.uiautomator.BySelector
import androidx.test.uiautomator.Direction
import org.junit.Assert.assertEquals
import org.junit.Test
import org.junit.runner.RunWith

/**
 * A book on a friend's want-to-read list leads to its printed edition, to give them and to have one's own, and comes
 * into the library from the same menu. The store itself isn't opened. A stranger isn't told what they want.
 */
@RunWith(AndroidJUnit4::class)
class GiveBookPathTest : PhoneTest() {
    private val giver = reader("giving")
    private val friend = reader("wishing")

    @Test fun aBookAFriendWantsCanBeGivenAndAdded() {
        assertEquals("What a friend hears they want", 1, all(wants(), giver).size)
        assertEquals("What a stranger hears they want", 0, all(wants(), reader("stranger")).size)

        signIn(giver)
        phone.tap("Social")
        phone.tap(By.clickable(true).hasDescendant(By.descStartsWith("Hollis Crewe"), 1), Direction.UP)
        phone.reaches(By.text("Hollis Crewe"))
        phone.reaches(THEIRS)
        phone.hold(THEIRS)
        phone.sees(EDITION)
        phone.sees("Give to Hollis")
        phone.tap("Want to read")
        phone.until("it didn't come into the library") { all("user_books?select=status&user_id=eq.${giver.id}", giver).map { it.getString("status") } == listOf("want_to_read") }
        phone.doesNotSee(By.textContains("Added to"))

        // It's in their own library as well now, so holding it has the whole menu.
        phone.hold(THEIRS)
        phone.sees("Remove from library")
        phone.sees(EDITION)
        phone.tap("Give to Hollis")
        phone.sees("Pick how to give it")
        phone.sees(By.desc("Print book, Bookshop.org. Your message is printed on the packing slip."))
        phone.sees("Hollis isn't told you looked. You buy from the store.")
        phone.tap(By.desc("Close"))
        phone.doesNotSee(By.text("Pick how to give it"))

        // And on the book's page is where to get one.
        phone.tap(THEIRS)
        phone.reaches(By.text("Get a copy"))
        phone.reaches(By.descStartsWith("Bookshop.org. "))
        phone.tap(By.desc("Back"), Direction.UP)
        phone.tap(By.desc("Back"), Direction.UP)
        phone.tap("Home")
        leave(pages = 0)
    }

    private fun wants() = "user_books?select=id&status=eq.want_to_read&user_id=eq.${friend.id}"

    private companion object {
        val THEIRS: BySelector = By.descStartsWith("The Kite Maker by")
        const val EDITION = "Print book · Bookshop.org"
    }
}
