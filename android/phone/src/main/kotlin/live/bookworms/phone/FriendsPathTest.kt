package live.bookworms.phone

import androidx.test.ext.junit.runners.AndroidJUnit4
import androidx.test.uiautomator.By
import androidx.test.uiautomator.BySelector
import androidx.test.uiautomator.Direction
import org.json.JSONArray
import org.json.JSONObject
import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Test
import org.junit.runner.RunWith

/**
 * One asks, the other accepts, sees what they read, cheers it, answers, and later blocks them, and a
 * stranger's page keeps what's theirs. A friend who reads now, and cheers you on, stands on Home. And a
 * link to somebody, or to a book, opens in the app.
 */
@RunWith(AndroidJUnit4::class)
class FriendsPathTest : PhoneTest() {
    private val asker = reader("asking")
    private val asked = reader("asked")
    private val stranger = reader("stranger")

    @Test fun twoReadersBecomeFriendsAndOneBlocksTheOther() {
        ask()
        signIn(asked)
        phone.tap("Social")
        phone.tap(By.desc("Accept $ASKER"))
        phone.until("they aren't friends") { friendships().let { it.length() == 1 && it.getJSONObject(0).getString("status") == "accepted" } }

        // What they finished is in Activity at once, with what they thought of it. The private one isn't.
        // They finished it weeks ago, and it's their review that's new.
        val finish = By.textStartsWith("reviewed $FOR_FRIENDS")
        phone.reaches(finish)
        phone.reaches(By.text(THEIR_WORDS))
        phone.doesNotSee(By.textContains(PRIVATE))
        phone.doesNotSee(By.textContains(PRIVATE_WORDS))
        val copy = copy(asker, FOR_FRIENDS).getString("id")
        phone.tap(By.desc("Applause"))
        phone.sees(By.desc("Applause, 1"))
        phone.until("the cheer isn't theirs to see") { given(copy).let { it.length() == 1 && it.getJSONObject(0).run { getString("emoji") == "clap" && getString("from_user") == asked.id } } }
        phone.tap("Reply")
        phone.reaches(By.text("Replies"))
        phone.fill("Reply to Odile…", REPLY)
        phone.closeKeyboard()
        phone.tap("Reply")
        phone.until("the reply isn't theirs to read") { replies(copy).let { it.length() == 1 && it.getJSONObject(0).getString("body") == REPLY } }
        // Taken down again, it's gone for both.
        phone.tap("Delete")
        phone.sees("Delete this reply?")
        phone.tap(confirms("Delete"))
        phone.until("the reply is still there") { replies(copy).length() == 0 }
        phone.reaches(By.text("No replies yet. Be the first."))
        phone.tap(By.desc("Back"))

        // On the book's page they stand under With your people, with what they wrote.
        val book = "books/${copy(asker, FOR_FRIENDS).getString("book_id")}"
        phone.follow(book)
        phone.reaches(By.text("With your people"))
        phone.reaches(By.text("$ASKER finished it"))
        phone.reaches(By.text(THEIR_WORDS))
        phone.tap("Social")

        // Friends stand in the row of faces, and lead to their page.
        phone.tap(face(ASKER), first = Direction.UP)
        phone.reaches(By.text(ASKER))
        phone.doesNotSee(phone.button("Add friend"))
        // It's in their colors, with what they put on it.
        phone.sees(By.descStartsWith("Status: $STATUS"))
        assertTrue("Not Rainy window's blue: #%08x".format(phone.pageColor()), isBluish(phone.pageColor()))
        phone.reaches(By.text("Odile's Top 8"))
        phone.reaches(By.descContains(ON_THEIR_PAGE))
        phone.doesNotSee(By.descContains(PRIVATE))
        // What gives the end away waits until it's asked for.
        phone.reaches(By.text(SHOW))
        phone.doesNotSee(By.textContains(SPOILER))
        phone.doesNotSee(By.descContains(SPOILER))
        phone.tap(SHOW)
        phone.sees(SPOILER)
        // Their bookcase is open to a friend, but for a private book, which would stand beside the other.
        phone.reaches(By.descContains(FOR_FRIENDS))
        phone.doesNotSee(By.descContains(PRIVATE))
        assertEquals("What the database hands a friend", setOf(FOR_FRIENDS, ON_THEIR_PAGE), titles(asker, seenBy = asked))
        phone.tap(By.desc("More"))
        phone.tap("Block")
        phone.sees("Block $ASKER?")
        phone.tap(confirms("Block"))
        phone.until("the friendship didn't end") { friendships().length() == 0 }
        // The page closes, and the row has only their other friend left.
        phone.sees(By.desc("Add a friend"))
        phone.sees(face(STRANGER))
        phone.doesNotSee(face(ASKER))
        phone.reaches(By.text("Activity"))
        phone.doesNotSee(finish)
        assertTrue("Somebody blocked can still ask", runCatching { ask() }.isFailure)
        // The book is still open on Home, and they're gone from it.
        phone.tap("Home")
        phone.reaches(By.text("None of your friends or clubs have this one yet."))
        phone.doesNotSee(By.text(THEIR_WORDS))
        phone.tap(By.desc("Back"))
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
        phone.doesNotSee(By.textContains("Top 8"))
        phone.doesNotSee(By.textContains(THEIR_REVIEW))
    }

    @Test fun aFriendReadsNowAndCheersYouOn() {
        val copy = copy(asked, THEIR_OWN).getString("id")
        asks("POST", "rest/v1/progress_events", JSONObject(mapOf("user_book_id" to copy, "format" to "physical", "percent" to 25)), asked)
        val log = JSONArray(asks("GET", "rest/v1/progress_events?select=id&user_book_id=eq.$copy&order=created_at.desc&limit=1", reader = stranger)).getJSONObject(0).getLong("id")
        asks("POST", "rest/v1/cheers", JSONObject(mapOf("progress_event_id" to log, "emoji" to "fire")), stranger)
        asks("POST", "rest/v1/rpc/set_reading_now", JSONObject(mapOf("p_book" to copy(stranger, THEIR_BOOK).getString("book_id"))), stranger)

        signIn(asked)
        phone.reaches(By.text(THEIR_BOOK))
        phone.reaches(By.text("Perpetua"))
        // A cheer leads to Activity, and stays on Home until it's put away.
        val cheer = By.text("Perpetua cheered your progress in $THEIR_OWN")
        phone.tap(cheer)
        phone.reaches(By.text("Activity"))
        phone.sees(cheer)
        phone.tap("Home")
        phone.tap(By.desc("Clear cheers"))
        phone.doesNotSee(cheer)
        phone.until("the cheers weren't put away") { JSONArray(asks("GET", "rest/v1/user_settings?select=cheers_cleared_at&cheers_cleared_at=not.is.null", reader = asked)).length() == 1 }
    }

    @Test fun aLinkOpensInTheApp() {
        // It waits until somebody is signed in.
        phone.follow("people/${JSONArray(asks("GET", "rest/v1/profiles?select=username&id=eq.${stranger.id}", reader = stranger)).getJSONObject(0).getString("username")}")
        signIn(asked)
        phone.reaches(By.text(STRANGER))
        phone.reaches(By.descContains(THEIR_BOOK))

        phone.follow("books/${copy(stranger, THEIR_BOOK).getString("book_id")}")
        phone.reaches(By.text("With your people"))
        phone.reaches(By.text("$STRANGER is 30% through"))
        phone.tap("Finish times")
        phone.reaches(By.textStartsWith("Perpetua is on day"))
    }

    /** From outside, with their own sign-in. */
    private fun ask() = asks("POST", "rest/v1/friendships", JSONObject(mapOf("addressee_id" to asked.id)), asker)

    /** Between the two, as the asked one sees it. */
    private fun friendships() = JSONArray(asks("GET", "rest/v1/friendships?select=status&requester_id=eq.${asker.id}", reader = asked))

    /** The review of [copy] with what's under it, as who wrote it sees it. */
    private fun thread(copy: String) = JSONObject(asks("POST", "rest/v1/rpc/review_thread", JSONObject(mapOf("p_user_book" to copy)), asker))
    private fun given(copy: String) = thread(copy).getJSONObject("review").getJSONArray("cheers")
    private fun replies(copy: String) = thread(copy).getJSONArray("replies")

    /** The books of [of] that the service hands [seenBy]. */
    private fun titles(of: Reader, seenBy: Reader): Set<String> =
        JSONArray(asks("GET", "rest/v1/user_books?select=book:books(title)&user_id=eq.${of.id}", reader = seenBy))
            .let { rows -> List(rows.length()) { rows.getJSONObject(it).getJSONObject("book").getString("title") }.toSet() }

    /** In the row of faces, whatever it says of them after their name. The words are a part of their own in what's pressed. */
    private fun face(name: String): BySelector = By.clickable(true).hasDescendant(By.descStartsWith(name), 1)

    /** The answer to a question, not the button that asked it. */
    private fun confirms(words: String): BySelector = By.clickable(true).hasDescendant(By.text(words)).hasAncestor(By.hasDescendant(By.text("Cancel")))

    private companion object {
        /** As reader.mjs named them. */
        const val ASKER = "Odile Harrow"
        const val ASKED = "Bram Castellan"
        const val STRANGER = "Perpetua Lind"
        const val FOR_FRIENDS = "The Copper Orchard"
        const val PRIVATE = "Letters to Nobody"
        const val ON_THEIR_PAGE = "The Drowned Choir"
        const val STATUS = "Counting the bells"
        const val SHOW = "Contains spoilers. Show review"
        const val SPOILER = "The bell ringer did it."
        const val THEIR_WORDS = "Slow to start, then I couldn't stop."
        const val PRIVATE_WORDS = "The last letter"
        const val THEIR_BOOK = "The Quiet Ferry"
        const val THEIR_REVIEW = "walk it again"
        const val THEIR_OWN = "The Salt Almanac"
        const val REPLY = "The orchard at night stayed with me."
        const val FIND = "Search friends or find people"
    }
}
