package live.bookworms.phone

import androidx.test.ext.junit.runners.AndroidJUnit4
import androidx.test.uiautomator.By
import androidx.test.uiautomator.BySelector
import org.json.JSONArray
import org.json.JSONObject
import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Test
import org.junit.runner.RunWith

/** One asks, the other accepts, sees what they read and later blocks them, and a stranger's page keeps what's theirs. */
@RunWith(AndroidJUnit4::class)
class FriendsPathTest : PhoneTest() {
    private val asker = reader("asking")
    private val asked = reader("asked")

    @Test fun twoReadersBecomeFriendsAndOneBlocksTheOther() {
        ask()
        signIn(asked)
        phone.tap("Social")
        phone.tap(By.desc("Accept $ASKER"))
        phone.until("they aren't friends") { friendships().let { it.length() == 1 && it.getJSONObject(0).getString("status") == "accepted" } }

        // Friends stand in the row of faces, and lead to their page.
        phone.tap(face(ASKER))
        phone.reaches(By.text(ASKER))
        phone.doesNotSee(phone.button("Add friend"))
        // Their bookcase is open to a friend, but for a private book, which would stand beside the other.
        phone.reaches(By.descContains(FOR_FRIENDS))
        phone.doesNotSee(By.descContains(PRIVATE))
        assertEquals("What the database hands a friend", listOf(FOR_FRIENDS), titles(asker, seenBy = asked))
        phone.tap(By.desc("More"))
        phone.tap("Block")
        phone.sees("Block $ASKER?")
        phone.tap(By.clickable(true).hasDescendant(By.text("Block")).hasAncestor(By.hasDescendant(By.text("Cancel"))))
        phone.until("the friendship didn't end") { friendships().length() == 0 }
        // The page closes, and the row has only their other friend left.
        phone.sees(By.desc("Add a friend"))
        phone.sees(face(STRANGER))
        phone.doesNotSee(face(ASKER))
        assertTrue("Somebody blocked can still ask", runCatching { ask() }.isFailure)
        signOut()

        // Who was blocked isn't told, and can't find them.
        signIn(asker)
        phone.tap("Social")
        phone.sees(By.desc("Add a friend"))
        // Nobody of the account that was here before.
        phone.doesNotSee(face(STRANGER))
        phone.tap(By.desc("Add a friend"))
        phone.fill(FIND, ASKED)
        phone.sees("Nobody by that name yet")
        phone.tap(By.desc("Clear the search"))

        // A stranger's page has their name, and nothing they read.
        phone.fill(FIND, "Perpetua")
        phone.closeKeyboard()
        phone.tap(STRANGER)
        phone.reaches(phone.button("Add friend"))
        phone.reaches(By.text("$STRANGER's library isn't shared with you."))
        phone.doesNotSee(By.textContains(THEIR_BOOK))
        phone.doesNotSee(By.descContains(THEIR_BOOK))
    }

    /** From outside, with their own sign-in. */
    private fun ask() = asks("POST", "rest/v1/friendships", JSONObject(mapOf("addressee_id" to asked.id)), asker)

    /** Between the two, as the asked one sees it. */
    private fun friendships() = JSONArray(asks("GET", "rest/v1/friendships?select=status&requester_id=eq.${asker.id}", reader = asked))

    /** The books of [of] that the service hands [seenBy]. */
    private fun titles(of: Reader, seenBy: Reader): List<String> =
        JSONArray(asks("GET", "rest/v1/user_books?select=book:books(title)&user_id=eq.${of.id}", reader = seenBy))
            .let { rows -> List(rows.length()) { rows.getJSONObject(it).getJSONObject("book").getString("title") } }

    /** In the row of faces, whatever it says of them after their name. The words are a part of their own in what's pressed. */
    private fun face(name: String): BySelector = By.clickable(true).hasDescendant(By.descStartsWith(name), 1)

    private companion object {
        /** As reader.mjs named them. */
        const val ASKER = "Odile Harrow"
        const val ASKED = "Bram Castellan"
        const val STRANGER = "Perpetua Lind"
        const val FOR_FRIENDS = "The Copper Orchard"
        const val PRIVATE = "Letters to Nobody"
        const val THEIR_BOOK = "The Quiet Ferry"
        const val FIND = "Search friends or find people"
    }
}
