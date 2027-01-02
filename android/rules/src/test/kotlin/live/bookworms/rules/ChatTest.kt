package live.bookworms.rules

import java.time.Instant
import java.time.ZoneId
import kotlinx.serialization.Serializable
import kotlinx.serialization.json.Json
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

/** A chat reads and stacks up as on the website; what only the apps say is here. */
class ChatTest {
    private val utc = ZoneId.of("UTC")
    private val ana = Person("ana", "ana_reads", "Ana Reyes")
    private val friends = Conversation("c1", ChatKind.Friends, "2026-12-31T18:05:00+00:00", friend = ana)
    private val club = Conversation("c2", ChatKind.Club, "2026-12-31T18:05:00+00:00", club = ChatClub("tide", "Tidewater", ClubRole.Member, 4))
    private fun said(id: String = "1") = ChatMessage(id, "2026-12-31T18:05:00+00:00", author = ana, body = "words")

    @Serializable private data class About(val title: String, val percent: Double)
    @Serializable private data class Covers(val line: String, val hint: String)
    @Test fun `a covered message says when it opens, and the writer for whom it's covered`() = replay<About, Covers>("chat-cover") { Covers(Chat.coverLine(it.title, it.percent), Chat.coverHint(it.percent)) }

    @Test fun `whom it's with`() = replay<Conversation, String>("chat-names") { it.name }

    @Serializable private data class Preview(val conversation: Conversation, val me: String, val filterProfanity: Boolean, val timeZone: String)
    @Test fun `the last line of each`() = replay<Preview, String>("chat-previews") { Chat.preview(it.conversation, it.me, it.filterProfanity, ZoneId.of(it.timeZone)).replace('\u00A0', ' ') }

    @Serializable private data class News(val event: ChatEvent, val author: Person?, val club: String, val timeZone: String)
    @Serializable private data class Told(val line: String, val href: String?)
    @Test fun `the club's news in it`() = replay<News, Told>("chat-events") { Told(Chat.eventLine(it.event, "Ana Reyes", ZoneId.of(it.timeZone)).replace('\u00A0', ' '), Chat.eventHref(it.event, it.club, it.author)) }

    @Test fun `why you can't write`() = replay<String, String?>("chat-writing") { Chat.writingNote(ChatWriting.of(it), "Ana Reyes") }

    /** The website only knows that it didn't work; the phone knows when it isn't connected. */
    @Test fun `why it wasn't sent`() {
        cases("chat-problems").filter { (code, _) -> code.text != null }.forEach { (code, says) -> assertEquals(says.text, Chat.sendProblem(code.text, offline = false)) }
        assertEquals("Not sent. Try again.", Chat.sendProblem(null, offline = false))
        assertEquals("Not sent. You're not connected.", Chat.sendProblem(null, offline = true))
    }

    @Serializable private data class Part(val text: String, val link: Boolean, val book: String?)
    @Serializable private data class Shared(val id: String, val words: String)
    @Serializable private data class Links(val parts: List<Part>, val shared: Shared?)
    @Test fun `links, and the book one shares`() = replay<String, Links>("chat-links") { text ->
        Links(ChatLinks.parts(text).map { part -> Part(part.text, part.isLink, if (part.isLink) ChatLinks.book(part.text) else null) }, ChatLinks.shared(text)?.let { Shared(it.id, it.words) })
    }

    @Serializable private data class Day(val at: String, val now: String, val timeZone: String)
    @Serializable private data class DayWords(val day: String, val time: String, val stretch: String, val later: String)
    @Test fun `days and times`() = replay<Day, DayWords>("chat-days") {
        val (zone, now) = ZoneId.of(it.timeZone) to Instant.parse(it.now.replace("+00:00", "Z"))
        DayWords(ChatRows.day(it.at, zone, now), ChatRows.time(it.at, zone), ChatRows.stretch(it.at, false, zone, now), ChatRows.stretch(it.at, true, zone, now))
    }

    @Serializable private data class Talk(val messages: List<ChatMessage>, val timeZone: String, val now: String)
    @Serializable private data class Row(val key: String, val label: String?, val first: Boolean?)
    @Test fun `the rows`() = replay<Talk, List<Row>>("chat-rows") { talk ->
        ChatRows.of(talk.messages, ZoneId.of(talk.timeZone), Instant.parse(talk.now.replace("+00:00", "Z"))).map { row ->
            when (row) {
                is ChatRow.Time -> Row(row.key, row.label, null)
                is ChatRow.Said -> Row(row.key, null, row.first)
            }
        }
    }

    @Serializable private data class Pages(val have: ChatPage, val page: ChatPage)
    @Serializable private data class Ids(val ids: List<String>, val next: ChatFrom?)
    @Serializable private data class Joined(val loaded: Ids, val latest: Ids, val older: Ids)
    @Test fun `how pages join`() = replay<Pages, Joined>("chat-pages") {
        fun LoadedChat.ids() = Ids(messages.map(ChatMessage::id), next)
        val have = LoadedChat.of(it.have)
        Joined(have.ids(), have.latest(it.page).ids(), have.older(it.page).ids())
    }

    @Test fun `your own message keeps the id it was sent under`() {
        val rows = ChatRows.of(listOf(said().copy(clientId = "sent")), utc, Instant.parse("2026-12-31T18:06:00Z"))
        assertEquals(listOf("time-sent", "sent"), rows.map(ChatRow::key))
    }

    @Test fun `a broken message is left out, and what this version doesn't know gives nothing away`() {
        val page = ChatPage.of(
            Json.parseToJsonElement(
                """{"messages":[
                {"id":"1","kind":"text","state":"foggy","created_at":"2026-12-31T18:05:00+00:00","body":"secret","author":{"id":"ana","username":"ana_reads","display_name":"Ana Reyes"}},
                {"id":"2","kind":"text","state":"open"}, 7,
                {"id":"3","kind":"text","state":"open","created_at":"2026-12-31T18:00:00+00:00","body":"hello","client_id":"s","edited_at":"2026-12-31T18:01:00+00:00","hidden":true,"percent":12.5,"covered_by_other":true,"can_reveal":true,
                 "book":{"id":"b","title":"The Salt Road","authors":["Ines Duarte"],"cover_url":"https://c.example/1.jpg"},
                 "reply":{"id":"0","state":"covered","author_name":null,"body":"secret"},"reactions":[{"kind":"love","count":2,"mine":true},{"kind":"love"}]}
                ],"next":{"before":"2026-12-31T18:00:00+00:00","before_id":"3"}}""",
            ),
        )!!
        assertEquals(listOf("1", "3"), page.messages.map(ChatMessage::id))
        assertEquals(ChatState.Hidden, page.messages[0].state)
        assertNull("only an open one has words", page.messages[0].body)
        val whole = page.messages[1]
        assertEquals(ChatBook("b", "The Salt Road", listOf("Ines Duarte"), "https://c.example/1.jpg"), whole.book)
        assertEquals(ChatReply("0", ChatState.Covered, null, null), whole.reply)
        assertEquals(listOf(ChatReaction("love", 2, true)), whole.reactions)
        assertEquals("s", whole.clientId)
        assertTrue(whole.hidden && whole.coveredByOther && whole.canReveal)
        assertEquals(12.5, whole.percent!!, 0.0)
        assertEquals(ChatFrom("2026-12-31T18:00:00+00:00", "3"), page.next)
        assertNull("no page at all", ChatPage.of(Json.parseToJsonElement("[]")))
    }

    @Test fun `a conversation as the database writes it`() {
        val one = Conversation.of(
            Json.parseToJsonElement(
                """{"id":"c2","kind":"club","at":"2026-12-31T18:05:00+00:00","muted":true,"unread":3,"writing":"later","last":{"id":"x"},
                "club":{"id":"tide","name":"Tidewater","role":"admin","members":4,"book":{"id":"b","title":"The Salt Road","authors":[],"cover_url":null,"club_book_id":"cb"}},
                "friend":null,"books":[{"id":"b","title":"The Salt Road","authors":[],"cover_url":null,"percent":41.5},{"id":"no title"}]}""",
            ),
        )!!
        assertEquals(ChatWriting.No, one.writing)
        assertEquals(ChatClub("tide", "Tidewater", ClubRole.Admin, 4, ChatBook("b", "The Salt Road", emptyList())), one.club)
        assertEquals(listOf(ChatPlace("b", "The Salt Road", emptyList(), percent = 41.5)), one.books)
        assertEquals(3 to true, one.unread to one.muted)
        assertNull("its last one can't be read", one.last)
        assertNull("nobody is in it", Conversation.of(Json.parseToJsonElement("""{"kind":"club"}""")))
    }

    @Test fun `what stands in place of words`() {
        assertEquals(listOf("", "About a part you haven't reached", "Message deleted", "Hidden by a club admin"), ChatState.entries.map(Chat::gone))
        assertEquals(listOf("Not started", "You're at 41%", "You've finished it"), listOf(0.0, 41.9, 100.0).map(Chat::placeLine))
    }

    @Test fun `the start of a chat`() {
        assertEquals("This is the start of your messages with Ana Reyes. Only the two of you can read them. Pick a book with the book button to keep a message covered until the other gets there.", Chat.intro(friends))
        assertEquals("This is the start of Tidewater's chat. Members can read all of it. Pick a book with the book button to keep a message covered until the others get there.", Chat.intro(club))
    }

    @Test fun `what's under its name`() {
        val reading = club.copy(club = club.club!!.copy(book = ChatBook("b", "The Salt Road", emptyList())))
        assertNull(Chat.subtitle(friends, short = false))
        assertEquals("Muted", Chat.subtitle(friends.copy(muted = true), short = false))
        assertEquals("4 members", Chat.subtitle(club, short = true))
        assertEquals("1 member", Chat.subtitle(club.copy(club = club.club!!.copy(members = 1)), short = false))
        assertEquals("4 members · Reading The Salt Road · Muted", Chat.subtitle(reading.copy(muted = true), short = false))
        assertEquals("Reading The Salt Road", Chat.subtitle(reading, short = true))
    }

    @Test fun `your tap on a reaction`() {
        val (love, laugh) = ChatReaction("love", 2, false) to ChatReaction("laugh", 1, true)
        assertEquals(listOf(ChatReaction("love", 3, true), laugh), Chat.toggled(listOf(love, laugh), "love", true))
        assertEquals(listOf(love), Chat.toggled(listOf(love, laugh), "laugh", false))
        assertEquals(listOf(love, ChatReaction("wow", 1, true)), Chat.toggled(listOf(love), "wow", true))
        assertEquals(listOf(love), Chat.toggled(listOf(love), "love", false))
        assertEquals(listOf(laugh), Chat.toggled(listOf(laugh), "laugh", true))
        assertEquals(listOf(love), Chat.toggled(listOf(love), "wow", false))
    }

    @Test fun `under a message`() {
        assertNull(Chat.foot(said()))
        assertEquals("Edited", Chat.foot(said().copy(editedAt = "x")))
        assertEquals("Edited · Hidden from the club", Chat.foot(said().copy(editedAt = "x", hidden = true)))
        assertNull("it says so itself", Chat.foot(said().copy(hidden = true, state = ChatState.Hidden)))
    }

    @Test fun `what a report takes along`() {
        assertEquals("The club's admins will see this message. The Book Worms team will also see up to five before it.", Chat.reportNote(inClub = true))
        assertEquals("The Book Worms team will see this message and up to five before it.", Chat.reportNote(inClub = false))
    }

    @Test fun `what's kept on the phone comes back whole`() {
        val kept = LoadedChat(listOf(said().copy(state = ChatState.Covered, body = null, reactions = listOf(ChatReaction("love", 1, true)))), ChatFrom("2026-12-31T18:05:00+00:00", "1"))
        assertEquals(kept, Json.decodeFromString<LoadedChat>(Json.encodeToString(LoadedChat.serializer(), kept)))
    }

    @Test fun `news leads to a place only when its parts are what they say`() {
        val id = "b3b3b3b3-3333-4333-8333-333333333333"
        assertEquals(AppPlace.Linked(WebLink.Book(id)), Chat.eventPlace(ChatEvent("book", bookId = id), id, null))
        assertEquals(AppPlace.Vote(id), Chat.eventPlace(ChatEvent("voting"), id, null))
        assertNull(Chat.eventPlace(ChatEvent("book", bookId = "../people/x"), id, null))
        assertNull(Chat.eventPlace(ChatEvent("joined"), id, Person("x", "Not A Name", "x")))
        assertFalse(Chat.eventPlace(ChatEvent("something newer"), id, ana) != null)
    }

    @Test fun `a message far back is asked for again where it stands`() {
        val chat = LoadedChat(List(Chat.PAGE + 2) { ChatMessage("m-$it", "2026-12-31T10:${"%02d".format(it)}:00Z", body = "$it") })
        assertNull("the newest page has it", chat.around("m-2"))
        assertNull(chat.around("somewhere else"))
        assertEquals(ChatFrom("2026-12-31T10:02:00Z", "m-2"), chat.around("m-1"))
        val after = chat.again(ChatPage(listOf(ChatMessage("m-1", "2026-12-31T10:01:00Z", state = ChatState.Covered), ChatMessage("m-new", "2026-12-31T10:00:30Z"))))
        assertEquals(chat.messages.map { it.id }, after.messages.map { it.id })
        assertEquals(listOf(ChatState.Open, ChatState.Covered, ChatState.Open), after.messages.take(3).map { it.state })
    }
}
