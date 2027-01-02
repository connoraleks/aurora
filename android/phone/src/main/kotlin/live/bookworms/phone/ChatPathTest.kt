package live.bookworms.phone

import androidx.test.ext.junit.runners.AndroidJUnit4
import androidx.test.uiautomator.By
import androidx.test.uiautomator.BySelector
import androidx.test.uiautomator.Direction
import java.util.UUID
import org.json.JSONObject
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Test
import org.junit.runner.RunWith

/**
 * One writes to a friend, and what the friend answers shows up by itself. What's about a part of a book they haven't
 * come to yet waits, and neither the app nor the database hands them a word of it until they've read that far. A
 * stranger isn't let in, and who isn't a friend anymore can't be written to.
 */
@RunWith(AndroidJUnit4::class)
class ChatPathTest : PhoneTest() {
    private val writer = reader("writing")
    private val friend = reader("answering")
    private val stranger = reader("stranger")

    @Test fun whatAFriendAnswersShowsByItselfAndWaitsWhereItsAboutMore() {
        signIn(writer)
        phone.tap("Social")
        phone.tap("Messages")
        phone.sees("No messages yet")
        phone.tap("New message")
        phone.tap(By.text(FRIEND))
        write(HELLO)
        phone.sees(HELLO)
        phone.until("it wasn't sent") { said(writer).map { it.getString("body") } == listOf(HELLO) }

        // The first can also come from the chat asking again by itself, every half minute. All three only come this fast when it's told.
        send(FIRST, by = friend)
        phone.sees(By.text(FIRST), within = 60_000)
        for (words in listOf(SECOND, THIRD)) {
            send(words, by = friend)
            phone.sees(By.text(words), within = 12_000)
        }

        phone.tap(By.desc("Say which book this is about"))
        phone.sees("Which book is this about?")
        phone.tap(By.text(BOOK))
        phone.sees("Covered for anyone who hasn't reached 30%")
        write(QUESTION)
        phone.until("what it's about wasn't sent with it") { said(friend).first().let { it.getString("body") == QUESTION && it.getDouble("percent") == 30.0 } }

        send(WAITS, by = friend, about = copy(friend, BOOK).getString("book_id"))
        phone.sees("About $BOOK. Opens when you reach 60%.")
        phone.doesNotSee(By.textContains(WAITS))
        said(writer).first().let {
            assertEquals("How the database hands it to who isn't there yet", "covered", it.getString("state"))
            assertFalse("The database handed them its words", "$it".contains(WAITS))
        }
        asks("POST", "rest/v1/progress_events", JSONObject(mapOf("user_book_id" to copy(writer, BOOK).getString("id"), "format" to "physical", "percent" to 70)), writer)
        again()
        phone.sees(WAITS)

        phone.tap(By.text(THIRD), Direction.UP)
        phone.tap("Reply")
        phone.sees("Replying to $FRIEND")
        write(ANSWER)
        phone.doesNotSee(By.text("Replying to $FRIEND"))
        phone.until("it didn't say what it answers") { said(writer).first().let { it.optString("body") == ANSWER && it.getJSONObject("reply").getString("body") == THIRD } }
        // It's still about the book, and who wrote it is further than who it's for.
        assertEquals("How the database hands it to who isn't there yet", "covered", said(friend).first().getString("state"))

        assertRefused("A stranger opened a conversation") { asks("POST", "rest/v1/rpc/open_conversation", JSONObject(mapOf("p_friend" to writer.id)), stranger) }
        assertRefused("A stranger read what they wrote") { said(stranger) }
        assertRefused("A stranger wrote to them") { send("Hello there", by = stranger) }

        asks("DELETE", "rest/v1/friendships?requester_id=eq.${writer.id}&addressee_id=eq.${friend.id}", reader = friend)
        assertRefused("They wrote to who isn't a friend anymore") { send("Are you there?", by = writer) }
        again()
        phone.sees("You and $FRIEND aren't friends on Book Worms, so you can't message each other.")
        phone.sees(ANSWER)
        phone.doesNotSee(box)
        phone.tap(By.desc("Back"))
        phone.tap("Home")
        leave(pages = 0)
    }

    private val box: BySelector = By.clazz("android.widget.EditText")

    private fun write(words: String) {
        phone.fill("Message $FRIEND", words)
        phone.tap(By.desc("Send"))
    }

    /** Out of the chat and back into it. */
    private fun again() {
        phone.tap(By.desc("Back"))
        phone.sees("New message")
        phone.tap(By.text(FRIEND))
    }

    private val chat by lazy { asks("POST", "rest/v1/rpc/open_conversation", JSONObject(mapOf("p_friend" to friend.id)), writer).trim().trim('"') }

    private fun send(words: String, by: Reader, about: String? = null) {
        asks("POST", "rest/v1/rpc/send_message", JSONObject(mapOf("p_conversation" to chat, "p_body" to words, "p_client_id" to UUID.randomUUID().toString(), "p_book" to about)), by)
    }

    /** What the database hands [to] of the chat, the newest first. */
    private fun said(to: Reader) = JSONObject(asks("POST", "rest/v1/rpc/chat_messages", JSONObject(mapOf("p_conversation" to chat)), to)).getJSONArray("messages").let { all -> List(all.length(), all::getJSONObject) }

    private companion object {
        /** As reader.mjs named them. */
        const val FRIEND = "Sabine Holloway"
        const val BOOK = "The Night Signal"
        const val HELLO = "Are you reading tonight?"
        const val FIRST = "I am, with the window open."
        const val SECOND = "It rains here."
        const val THIRD = "Did you get to the pier yet?"
        const val QUESTION = "Who keeps the lamp?"
        const val WAITS = "Nobody ever did."
        const val ANSWER = "I'm there now."
    }
}
