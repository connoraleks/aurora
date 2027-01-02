package live.bookworms.rules

import java.time.Instant
import java.time.ZoneId
import kotlinx.serialization.SerialName
import kotlinx.serialization.Serializable
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.JsonElement
import kotlinx.serialization.json.JsonNull
import kotlinx.serialization.json.JsonObject
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

/** What's new for you reads and leads as the website's does. */
class NotificationsTest {
    @Serializable
    private data class News(val kind: String, @SerialName("club_id") val clubId: String?, @SerialName("subject_id") val subjectId: String?, val data: JsonObject, val timeZone: String, val filterProfanity: Boolean)

    @Serializable
    private data class Words(val title: String, val body: String?, val href: String)

    private fun news(kind: String = "reply", data: String = "{}", id: String = "n", read: String? = null, updated: String = "2026-12-31T11:55:00+00:00", club: String? = null, subject: String? = null) =
        Notification(id, kind, club, subject, Json.parseToJsonElement(data) as JsonObject, updated, updated, read)

    /** Where a line may break within a time is each one's own. */
    @Test fun `what each says and where it leads`() = replay<News, Words>("notification-words") { one ->
        news(one.kind, "${one.data}", club = one.clubId, subject = one.subjectId).text(ZoneId.of(one.timeZone), one.filterProfanity).let { Words(it.title, it.body?.replace('\u00A0', ' '), it.href) }
    }

    @Test fun `each way the website has is a place here, but its own list, messages and what's gone`() {
        val ways = cases("notification-words").filter { (asked, _) -> (asked as JsonObject).getValue("club_id") != JsonNull }.map { (_, says) -> (says as JsonObject).getValue("href").text!! }.toSet()
        assertEquals(setOf("/notifications", "/home", "/goals", "/messages/$SUBJECT"), ways.filter { AppPlace.of(it) == null }.toSet())
    }

    @Test fun `where it leads`() {
        fun at(path: String, place: AppPlace?) = assertEquals(path, place, AppPlace.of(path))
        at("/books/$CLUB#friends", AppPlace.Linked(WebLink.Book(CLUB)))
        at("/people/ana_reads", AppPlace.Linked(WebLink.Person("ana_reads")))
        at("/people/ana_reads#guestbook", AppPlace.Guestbook("ana_reads"))
        at("/friends", AppPlace.Friends)
        at("/friends#activity", AppPlace.Cheers)
        at("/friends/league", AppPlace.League)
        at("/friends/lending", AppPlace.Borrowing)
        at("/shelf?shelf=lending", AppPlace.Lending)
        at("/buddy-reads/$CLUB", AppPlace.BuddyRead(CLUB))
        at("/reviews/$CLUB", AppPlace.Review(CLUB))
        at("/shelves/$CLUB#replies", AppPlace.Linked(WebLink.Shelf(CLUB, true)))
        at("/shelves/$CLUB#suggestions", AppPlace.Linked(WebLink.Shelf(CLUB, false)))
        at("/clubs", AppPlace.Clubs)
        at("/clubs/$CLUB", AppPlace.Club(CLUB))
        at("/clubs/$CLUB/books/$SUBJECT#comment-1", AppPlace.Discussion(CLUB, SUBJECT))
        at("/clubs/$CLUB/meetings", AppPlace.Meetings(CLUB))
        at("/clubs/$CLUB/meetings/$SUBJECT", AppPlace.Meeting(CLUB, SUBJECT))
        at("/clubs/$CLUB/vote", AppPlace.Vote(CLUB))
        at("/clubs/$CLUB/polls", AppPlace.Polls(CLUB))
        at("/clubs/$CLUB/library?book=$SUBJECT", AppPlace.Library(CLUB))
        at("/clubs/$CLUB/goal?year=2026", AppPlace.Linked(WebLink.ClubGoal(CLUB, 2026)))
        at("/clubs/$CLUB/goal?year=1", AppPlace.Linked(WebLink.ClubGoal(CLUB, null)))
        at("/goal", AppPlace.Linked(WebLink.Goals))
        at("/reports", AppPlace.Reports)
        at("/reports#feedback", AppPlace.Reports)
        for (odd in listOf("", "/", "books/$CLUB", "//evil.example/books/$CLUB", "@evil.example/reports", "https://evil.example/reports", "/books/1", "/books", "/people/ANA", "/people/../reports", "/people/a", "/shelf", "/shelf?shelf=mine", "/reviews/x", "/buddy-reads", "/clubs/x", "/clubs/$CLUB/settings", "/clubs/$CLUB/books/x", "/clubs/$CLUB/meetings/x", "/clubs/$CLUB/vote/x", "/friends/x", "/reports/x", "/join/ABCDEFGHJK", "/audible", "/a b", "/notifications")) at(odd, null)
    }

    @Test fun `a book recommended to you waits among what's for you`() {
        fun place(kind: String, data: String) = news(kind, data).place
        assertEquals(AppPlace.Friends, place("recommendation", """{"book_id":"$CLUB"}"""))
        assertEquals(AppPlace.Linked(WebLink.Book(CLUB)), place("spot_note", """{"book_id":"$CLUB"}"""))
        assertNull(place("something later", "{}"))
    }

    @Test fun `how long ago`() = replay<Long, String>("notification-age") { ago -> news(updated = "${NOW.minusMillis(ago)}").age(NOW) }

    @Serializable
    private data class Row(val id: String, val kind: String, @SerialName("read_at") val readAt: String?)

    @Serializable
    private data class Rows(val rows: List<Row>, val skipCheers: Boolean)

    @Test fun `what Home lists`() = replay<Rows, List<String>>("notification-for-you") { asked -> Notification.forYou(asked.rows.map { news(it.kind, id = it.id, read = it.readAt) }, asked.skipCheers).map { it.id } }

    @Test fun `what each belongs to`() = replay<String, String>("notification-category") { NotifyCategory.of(it).key }

    @Serializable
    private data class Switch(val key: String, val label: String, val hint: String, val emailed: Boolean)

    @Test fun `the switches`() = replay<String?, List<Switch>>("notification-switches") { NotifyCategory.entries.map { Switch(it.key, it.label, it.hint, it.emailed) } }

    @Test fun `what's on`() = replay<JsonElement, Map<String, Map<String, Boolean>>>("notification-prefs") { stored ->
        NotifyPrefs(stored).let { prefs -> NotifyCategory.entries.associate { one -> one.key to NotifyChannel.entries.associate { it.key to prefs[one, it] } } }
    }

    @Test fun `a switch changes nothing but itself`() {
        val stored = Json.parseToJsonElement("""{"replies":{"push":false,"sms":true},"later":{"email":true},"cheers":"odd"}""")
        fun changed(from: JsonElement, category: NotifyCategory, on: Boolean) = NotifyPrefs(from).with(category, NotifyChannel.Email, on)
        assertEquals(Json.parseToJsonElement("""{"replies":{"push":false,"sms":true,"email":false},"later":{"email":true},"cheers":"odd"}"""), changed(stored, NotifyCategory.Replies, false))
        assertEquals(Json.parseToJsonElement("""{"replies":{"push":false,"sms":true},"later":{"email":true},"cheers":{"email":true}}"""), changed(stored, NotifyCategory.Cheers, true))
        assertEquals(Json.parseToJsonElement("""{"clubs":{"email":true}}"""), changed(JsonNull, NotifyCategory.Clubs, true))
    }

    @Test fun `whoever is in it`() {
        val folded = news("cheer", """{"actor_ids":["a","b","c"]}""")
        assertTrue(folded.isFrom(setOf("b")))
        assertFalse(folded.isFrom(setOf("d")))
        assertFalse(folded.isFrom(emptySet()))
        assertTrue(news("review_reply", """{"actor_ids":["a"],"reviewer_id":"r"}""").isFrom(setOf("r")))
        assertTrue(news("shelf_reply", """{"actor_ids":["a"],"owner_id":"o"}""").isFrom(setOf("o")))
        assertFalse(news("cheer", """{"actor_ids":"a"}""").isFrom(setOf("a")))
    }

    @Test fun `the counts`() {
        fun of(json: String) = Badges.of(Json.parseToJsonElement(json))
        val all = of("""{"unread":7,"friends":2,"clubs":{"t":3,"u":1},"messages":4}""")
        assertEquals(Badges(7, 2, mapOf("t" to 3, "u" to 1), 4), all)
        assertEquals(4, all.inClubs)
        assertEquals("messages come with their part", 6, all.social)
        for (odd in listOf("{}", "null", """{"unread":null,"friends":"2","clubs":[1],"messages":-3}""")) assertEquals(odd, Badges(), of(odd))
    }

    @Test fun `what's read isn't counted`() {
        val all = Badges(9, 2, mapOf("t" to 3, "u" to 1), 4)
        assertEquals(Badges(5, 1, mapOf("t" to 1, "u" to 1), 4), all.without(listOf(news("friend_request"), news("poll", club = "t"), news("reply", club = "t"), news("cheer"))))
        assertEquals("read before", all, all.without(listOf(news("poll", club = "t", read = "2026-12-31T10:00:00+00:00"))))
        assertEquals("more than were counted", Badges(0, 0, emptyMap(), 4), Badges(1, 0, mapOf("t" to 1), 4).without(List(3) { news("duel_result", club = "t") }))
    }

    @Test fun `how much more there is`() {
        val before = Badges(5, 2, mapOf("t" to 2), 1)
        assertEquals(Badges(2, 0, mapOf("t" to 1, "u" to 1), 0), Badges(7, 1, mapOf("t" to 3, "u" to 1), 1).over(before))
        assertNull(before.over(before))
        assertNull(Badges().over(before))
    }

    @Test fun `what a page shows of it`() {
        val talk = news("reply", """{"club_book_id":"cb"}""", club = "t")
        val posts = news("discussion", """{"club_book_id":"cb"}""", club = "t")
        val read = news("club_read", """{"club_book_id":"cb"}""", club = "t")
        val asks = news("friend_request")
        fun seen(where: Seen) = listOf(talk, posts, read, asks, news("duel_accepted"), news("cheer")).filter(where::has).map { it.kind }
        assertEquals(listOf("club_read"), seen(Seen.Club("t")))
        assertEquals(emptyList<String>(), seen(Seen.Club("u")))
        assertEquals(listOf("reply", "discussion"), seen(Seen.Discussion("cb")))
        assertEquals(listOf("friend_request", "duel_accepted"), seen(Seen.Friends))
    }

    @Test fun `words this version can't make sense of stop nothing`() {
        val odd = news("meeting_new", """{"title":3,"starts_at":"soon","meeting_id":["x"],"club_name":null}""")
        assertEquals("New meeting in your club: Meeting", odd.text(ZoneId.of("UTC"), true).title)
        assertEquals("You're a little behind in the book", news("finish_behind", """{"finish_by":"someday","per_day":"3"}""").text(ZoneId.of("UTC"), true).title)
        assertEquals("now", news(updated = "soon").age(NOW))
    }

    private companion object {
        const val CLUB = "c1c1c1c1-1111-4111-8111-111111111111"
        const val SUBJECT = "d2d2d2d2-2222-4222-8222-222222222222"
        val NOW: Instant = Instant.parse("2026-12-31T12:00:00Z")
    }

    @Test fun `how long ago in words`() {
        val at = Instant.parse("2026-12-31T12:00:00Z")
        fun ago(minutes: Long) = Notification("n", "cheer", null, null, null, "", at.minusSeconds(minutes * 60).toString(), null).ago(at)
        assertEquals(listOf("now", "1 minute ago", "59 minutes ago", "1 hour ago", "23 hours ago", "1 day ago", "6 days ago", "1 week ago", "5 weeks ago"), listOf(0L, 1, 59, 60, 23 * 60 + 59, 1440, 1440 * 6, 1440 * 7, 1440 * 41).map(::ago))
    }
}
