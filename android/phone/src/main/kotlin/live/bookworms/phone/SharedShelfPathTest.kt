package live.bookworms.phone

import androidx.test.ext.junit.runners.AndroidJUnit4
import androidx.test.uiautomator.By
import androidx.test.uiautomator.Direction
import org.json.JSONArray
import org.json.JSONObject
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Test
import org.junit.runner.RunWith

/**
 * One reader numbers a shelf, says why a book is on it and shares it. A friend finds it in Activity, cheers and
 * answers it, suggests a book and saves a copy, and the book goes on the shelf. What its owner keeps to themselves
 * is on nobody else's page, only its owner changes it, and a stranger is told nothing of it.
 */
@RunWith(AndroidJUnit4::class)
class SharedShelfPathTest : PhoneTest() {
    private val owner = reader("gathering")
    private val friend = reader("visiting")
    private val stranger = reader("stranger")

    @Test fun aFriendFindsAShelfAndSuggestsABookForIt() {
        val shelf = shelves(owner).single().getString("id")
        assertEquals("What a friend hears of before it's shared", 0, feed(friend))

        signIn(owner)
        phone.tap("Library")
        phone.tap(By.desc("Shelf"), Direction.UP)
        phone.tap("$SHELF (3)")
        phone.tap(By.desc("Shelf"), Direction.UP)
        phone.tap("Share this shelf")
        phone.sees("Your shelf · 3 books")
        phone.tap("Number the books")
        phone.until("the books aren't numbered") { shelves(owner).single().getBoolean("numbered") }
        phone.tap(By.desc("Add a note on $BOOK"))
        phone.fill("Note on $BOOK", NOTE)
        phone.closeKeyboard()
        phone.tap("Save")
        phone.reaches(By.desc("Edit the note on $BOOK"))
        phone.tap(phone.button("Share with friends"), Direction.UP)
        phone.tap("Share")
        phone.sees("Shared with friends")
        phone.tap(By.desc("Back"), Direction.UP)
        phone.tap("Home")
        leave(pages = 0)

        // A friend hears of it, without the book that's kept private. A stranger is told nothing, and can do nothing with it.
        assertEquals("What a friend hears of", 1, feed(friend))
        assertEquals("What a friend finds on it", listOf(BOOK, SECOND), books(shelf, friend))
        assertEquals("What a stranger hears of", 0, feed(stranger))
        assertEquals("What a stranger is handed", "null", page(shelf, stranger))
        assertRefused("A stranger answered it") { asks("POST", "rest/v1/shelf_replies", JSONObject(mapOf("collection_id" to shelf, "body" to WORDS)), stranger) }
        assertRefused("A stranger cheered it") { asks("POST", "rest/v1/cheers", JSONObject(mapOf("collection_id" to shelf, "emoji" to "clap")), stranger) }
        assertRefused("A stranger suggested a book") { suggest(shelf, copy(owner, BOOK).getString("book_id"), stranger) }
        assertRefused("A stranger saved a copy") { calls("save_shelf_copy", stranger, "p_shelf" to shelf) }

        // With an answer there, the shelf says "1 reply", and "Reply" is the button that sends one.
        asks("POST", "rest/v1/shelf_replies", JSONObject(mapOf("collection_id" to shelf, "body" to FIRST)), owner)

        signIn(friend)
        phone.tap("Social")
        phone.reaches(By.text("shared a shelf"))
        phone.tap(SHELF)
        phone.reaches(By.text("You've read 1 of 2"))
        phone.tap(By.desc("Applause"))
        phone.sees(By.desc("Applause, 1"))
        phone.tap("Suggest a book")
        phone.tap(THEIRS)
        phone.fill("Why it belongs (optional)", WHY)
        phone.closeKeyboard()
        phone.tap("Send to Agatha")
        phone.reaches(By.textContains("You suggested $THEIRS"))
        phone.fill("Reply to Agatha…", WORDS)
        phone.closeKeyboard()
        phone.tap("Reply")
        phone.until("the reply didn't go out") { all("shelf_replies?select=body&author_id=eq.${friend.id}", friend).map { it.getString("body") } == listOf(WORDS) }
        phone.reaches(By.text(WORDS))
        phone.reaches(By.text(NOTE))
        assertFalse("They see a book that's kept private", phone.afresh().hasObject(By.textContains(PRIVATE)))
        phone.tap(phone.button("Save a copy"), Direction.UP)
        // It opens, and it's theirs.
        phone.sees("Your shelf · 2 books")
        phone.reaches(By.text("Saved from Agatha's shelf"))
        assertEquals("Their shelves", listOf(SHELF), shelves(friend).map { it.getString("name") })
        repeat(2) { phone.tap(By.desc("Back"), Direction.UP) }
        phone.tap("Home")
        leave(pages = 0)

        // The shelf is its owner's alone to change, and so is who decides what goes on it.
        val asked = all("shelf_suggestions?select=id&collection_id=eq.$shelf", owner).single().getString("id")
        for (by in listOf(friend, stranger)) {
            assertRefused("Somebody else put it on the shelf") { calls("decide_shelf_suggestion", by, "p_suggestion" to asked, "p_add" to true) }
            val before = page(shelf, owner)
            asks("PATCH", "rest/v1/collections?id=eq.$shelf", JSONObject(mapOf("name" to "Mine now", "numbered" to false)), by)
            asks("PATCH", "rest/v1/collection_books?collection_id=eq.$shelf", JSONObject(mapOf("note" to "Mine now")), by)
            asks("DELETE", "rest/v1/collection_books?collection_id=eq.$shelf", reader = by)
            assertEquals("Somebody else changed it", before, page(shelf, owner))
        }

        // Its link opens it, over Home.
        signIn(owner)
        phone.follow("shelves/$shelf")
        phone.sees("Your shelf · 3 books")
        phone.reaches(By.text("“$WHY”"))
        phone.tap(By.desc("Add $THEIRS to this shelf"))
        phone.reaches(By.text("Your shelf · 4 books"), Direction.UP)
        phone.reaches(By.desc("Applause, 1"))
        phone.reaches(By.text(WORDS))
        phone.reaches(By.text("Suggested by Cosmo"))
        phone.tap(By.desc("Back"), Direction.UP)
        leave(pages = 0)
        assertEquals("What's on it", listOf(BOOK, SECOND, THEIRS), books(shelf, friend))
        assertEquals("It's in its owner's library", "want_to_read", copy(owner, THEIRS).getString("status"))

        // To somebody it isn't for, the link says so and no more.
        signIn(stranger)
        phone.follow("shelves/$shelf")
        phone.sees("That shelf isn't there anymore")
        assertFalse("They see its name", phone.afresh().hasObject(By.textContains(SHELF)))
        phone.tap(By.desc("Back"), Direction.UP)
        leave(pages = 0)
    }

    private fun shelves(of: Reader) = all("collections?select=id,name,numbered&user_id=eq.${of.id}", of)
    private fun page(shelf: String, seenBy: Reader) = calls("shelf_page", seenBy, "p_shelf" to shelf).trim()
    private fun books(shelf: String, seenBy: Reader) = JSONObject(page(shelf, seenBy)).getJSONArray("books").let { found -> List(found.length()) { found.getJSONObject(it).getJSONObject("book").getString("title") } }
    private fun feed(seenBy: Reader) = JSONArray(calls("shelf_feed", seenBy, "p_users" to JSONArray(listOf(owner.id)), "p_days" to 30, "p_limit" to 20)).length()
    private fun suggest(shelf: String, book: String, by: Reader) = asks("POST", "rest/v1/shelf_suggestions", JSONObject(mapOf("collection_id" to shelf, "book_id" to book)), by)
    private fun calls(name: String, by: Reader, vararg with: Pair<String, Any>) = asks("POST", "rest/v1/rpc/$name", JSONObject(mapOf(*with)), by)

    private companion object {
        /** As reader.mjs named them. The shelf is Agatha Pell's, and the friend is Cosmo Fenn. */
        const val SHELF = "Lamps in the fog"
        const val BOOK = "The Lamp Tender"
        const val SECOND = "Cold Harbor Hymns"
        const val PRIVATE = "The Quiet Ledger"
        const val THEIRS = "Letters to a Ferryman"
        const val NOTE = "Start with this one"
        const val WHY = "It has the best fog"
        const val WORDS = "Reading these in order"
        const val FIRST = "The fog gets thicker"
    }
}
