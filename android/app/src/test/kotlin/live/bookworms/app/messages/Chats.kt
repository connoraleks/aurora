package live.bookworms.app.messages

import live.bookworms.app.clubs.withClubs
import live.bookworms.app.data.FakeBackend
import live.bookworms.app.data.ME
import live.bookworms.app.friends.before
import live.bookworms.rules.ChatBook
import live.bookworms.rules.ChatClub
import live.bookworms.rules.ChatEvent
import live.bookworms.rules.ChatKind
import live.bookworms.rules.ChatMessage
import live.bookworms.rules.ChatPlace
import live.bookworms.rules.ChatReaction
import live.bookworms.rules.ChatReply
import live.bookworms.rules.ChatState
import live.bookworms.rules.ClubRole
import live.bookworms.rules.Conversation
import live.bookworms.rules.Person

/** A book with an id as the database gives them, so a link to it is one. */
const val SALT_ID = "5a170000-0000-4000-8000-000000000001"
const val KITE_ID = "5a170000-0000-4000-8000-000000000002"
val SALT_BOOK = ChatBook(SALT_ID, "The Salt Road", listOf("Ines Duarte"))
val KITE_BOOK = ChatBook(KITE_ID, "The Kite Maker", listOf("Tom Hale"))
private val you = Person(ME, "sam_reads", "Sam Okafor")

/**
 * On top of Tidewater and your friends: you and Ana write with each other, and she has asked something you haven't
 * read; the club's chat has its news, Ana's word on a part you haven't reached, and what Leo answered. You read The
 * Salt Road, at 41%, and haven't started The Kite Maker.
 */
fun FakeBackend.withChats() = apply {
    withClubs()
    val ana = somebody("ana")
    val leo = somebody("leo")
    val yours = listOf(ChatPlace(SALT_ID, "The Salt Road", listOf("Ines Duarte"), percent = 41.0), ChatPlace(KITE_ID, "The Kite Maker", listOf("Tom Hale"), percent = 0.0))
    chats.books = listOf(SALT_BOOK, KITE_BOOK)
    chats.all = listOf(
        Conversation("chat-ana", ChatKind.Friends, before(6), unread = 1, friend = ana, books = yours),
        Conversation("chat-tide", ChatKind.Club, before(30), unread = 2, club = ChatClub("tide", "Tidewater", ClubRole.Owner, 4, SALT_BOOK), books = yours.take(1)),
    )
    chats.said = mapOf(
        "chat-ana" to listOf(
            ChatMessage("a-1", before(26 * 60), author = ana, body = "Did you start it?"),
            ChatMessage("a-2", before(25 * 60), author = you, body = "Last night. The harbor scene!", clientId = "c-a-2", book = SALT_BOOK, percent = 12.0, reactions = listOf(ChatReaction("love", 1, mine = false))),
            ChatMessage("a-3", before(8), author = you, body = "Coffee on Thursday?", clientId = "c-a-3"),
            ChatMessage("a-4", before(6), author = ana, body = "Yes, at the usual place"),
        ),
        "chat-tide" to listOf(
            ChatMessage("t-1", before(3 * 60), kind = "event", author = leo, event = ChatEvent("meeting", "Chapters 1 to 10", "m-1", "2027-01-07T19:00:00+00:00")),
            ChatMessage("t-2", before(50), author = you, body = "Who is bringing the biscuits?", clientId = "c-t-2"),
            ChatMessage("t-3", before(40), state = ChatState.Covered, author = ana, book = SALT_BOOK, percent = 71.4),
            ChatMessage("t-4", before(30), author = leo, body = "I will, like last time", reply = ChatReply("t-2", ChatState.Open, "Sam Okafor", "Who is bringing the biscuits?")),
        ),
    )
}
