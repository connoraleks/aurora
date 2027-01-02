package live.bookworms.rules

import java.security.MessageDigest
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Test

private const val ANA = "11111111-1111-4111-8111-111111111111"
private const val BEN = "22222222-2222-4222-8222-222222222222"
private const val PHONE = "dQw4w9WgXcQ_Az-09"
private const val CHAT = "33333333-3333-4333-8333-333333333333"

class AlertTest {
    /** As the website makes it (readerMark in src/lib/notify/fcm.ts). */
    private fun mark(user: String, phone: String) = MessageDigest.getInstance("SHA-256").digest("$user:$phone".toByteArray()).joinToString("") { "%02x".format(it) }.take(16)

    private fun sent(vararg more: Pair<String, String?>) = (mapOf("title" to "Ada", "body" to "hi", "href" to "/messages/$CHAT", "id" to "n1", "kind" to "message", "group" to "chat:$CHAT", "reader" to mark(ANA, PHONE)) + more)
        .mapNotNull { (key, value) -> value?.let { key to it } }.toMap()
    private fun of(data: Map<String, String>, user: String = ANA, phone: String = PHONE) = Alert.of(data, user, phone)

    @Test fun `what it says, and what it's about`() {
        assertEquals(Alert("n1", "Ada", "hi", "message", "chat:$CHAT", "/messages/$CHAT"), of(sent()))
        assertEquals(CHAT, of(sent())?.conversation)
        assertEquals(NotifyCategory.Messages, of(sent())?.category)
        val vote = of(sent("kind" to "round_voting", "href" to "/clubs/$CHAT/vote", "group" to "n1", "body" to null))
        assertEquals(Alert("n1", "Ada", null, "round_voting", "n1", "/clubs/$CHAT/vote"), vote)
        assertEquals(NotifyCategory.Clubs, vote?.category)
        assertNull(vote?.conversation)
        assertEquals(NotifyCategory.Clubs, of(sent("kind" to "something new"))?.category)
    }

    @Test fun `it's only for whoever it was sent to, on this phone`() {
        assertNull(of(sent(), user = BEN))
        assertNull(of(sent(), phone = "another_phone_of_ana"))
        assertNull(of(sent("reader" to null)))
        assertNull(of(sent("reader" to "")))
    }

    @Test fun `without an id or a title there is none`() {
        assertNull(of(sent("id" to null)))
        assertNull(of(sent("id" to "")))
        assertNull(of(sent("title" to null)))
        assertNull(of(sent("title" to " ")))
        assertNull(of(emptyMap()))
    }

    @Test fun `what's left out doesn't keep it away`() {
        assertEquals(Alert("n1", "Ada", "hi", "", "n1", null), of(sent("kind" to null, "group" to null, "href" to null)))
    }

    @Test fun `where it leads`() {
        assertEquals(AppPlace.Chat(CHAT), AppPlace.ofAlert("message", "/messages/$CHAT"))
        assertEquals(AppPlace.Messages, AppPlace.ofAlert("message", "/messages"))
        assertEquals(AppPlace.Friends, AppPlace.ofAlert("recommendation", "/books/$CHAT#friends"))
        assertEquals(AppPlace.Vote(CHAT), AppPlace.ofAlert("round_voting", "/clubs/$CHAT/vote"))
        for (odd in listOf(null, "", "/notifications", "/messages/", "/messages/x", "/messages/../reports", "/messages/$CHAT/more", "//evil.example/messages", "https://evil.example/messages/$CHAT")) assertNull(odd, AppPlace.ofAlert("message", odd))
        assertNull(of(sent("href" to "/messages/x"))?.conversation)
    }
}
