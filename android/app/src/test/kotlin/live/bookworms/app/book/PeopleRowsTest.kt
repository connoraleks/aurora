package live.bookworms.app.book

import live.bookworms.app.data.BookMeeting
import live.bookworms.app.data.Cheered
import live.bookworms.app.data.ClubCard
import live.bookworms.app.data.ClubRead
import live.bookworms.app.data.LastReply
import live.bookworms.app.data.ME
import live.bookworms.app.data.ReviewCard
import live.bookworms.app.data.ShelfRow
import live.bookworms.app.friends.CheerSpot
import live.bookworms.app.friends.Cheering
import live.bookworms.app.friends.Tapped
import live.bookworms.app.library.row
import live.bookworms.rules.BookPerson
import live.bookworms.rules.Cheer
import live.bookworms.rules.ClubPlace
import live.bookworms.rules.FinishEstimate
import live.bookworms.rules.FinishTime
import live.bookworms.rules.FriendBook
import live.bookworms.rules.GivenCheer
import live.bookworms.rules.Person
import live.bookworms.rules.Race
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

/** Which of your people a book's page shows, and what of them. */
class PeopleRowsTest {
    private fun person(id: String, status: String = "reading", percent: Double = 40.0, rating: Int? = null, format: String? = null) = BookPerson(id, "${id}_reads", id.replaceFirstChar(Char::uppercase), null, status, percent, format, rating)
    private fun card(id: String, words: String? = null, rating: Int? = null, status: String = "finished", change: (ReviewCard) -> ReviewCard = { it }) =
        change(ReviewCard("r-$id", Person(id, "${id}_reads", id.replaceFirstChar(Char::uppercase)), FriendBook("b", "Emma", null), status, "2026-12-30T10:00:00+00:00", rating, words))

    private fun rows(people: List<BookPerson> = emptyList(), cards: List<ReviewCard> = emptyList(), times: List<FinishTime> = emptyList(), blocked: Set<String> = emptySet(), cheering: Cheering = Cheering(ME), clubs: List<ClubOnBook> = emptyList(), mine: ShelfRow? = null, news: Map<String, ClubCard> = emptyMap(), yours: Set<String>? = null) =
        PeopleRows.of(BookReaders(people, cards, times, clubs, at = 5), ME, blocked, cheering, mine, news, yours)

    private fun List<PeopleRows.Row>.ids() = map { it.person.id }

    private fun on(status: String, vararg places: ClubPlace, id: String = "tide") = ClubOnBook(ClubRead("cb-$id", "Tidewater", status, id), places.toList())

    @Test fun `a club says what it has to do with the book`() {
        val clubs = rows(clubs = listOf(on("current"), on("upcoming", id = "b"), on("finished", id = "c"))).clubs
        assertEquals(listOf("is reading this", "has this lined up", "read this"), clubs.map { it.line })
        assertEquals(listOf("tide" to "cb-tide", "b" to "cb-b", "c" to "cb-c"), clubs.map { it.id to it.clubBookId })
    }

    @Test fun `a club you aren't in anymore is off at once`() {
        val both = listOf(on("current"), on("current", id = "b"))
        assertEquals(listOf("b"), rows(clubs = both, yours = setOf("b", "c")).clubs.map { it.id })
        assertEquals("until your clubs are known all stay", 2, rows(clubs = both).clubs.size)
    }

    private fun meets(vararg clubs: ClubOnBook, mine: ShelfRow? = row("Emma", "reading", 41.0), pace: Double? = 2.0) =
        PeopleRows.of(BookReaders(emptyList(), emptyList(), emptyList(), clubs.toList(), at = 5), ME, emptySet(), Cheering(ME), mine, emptyMap(), null, FinishEstimate("", pace), "2026-12-31", "UTC").clubs.map { it.meets?.line }

    private fun ClubOnBook.at(moment: String) = copy(meeting = BookMeeting("m-${read.clubId}", read.clubBookId, moment))

    @Test fun `when a club meets about it, and how far you'll be by then`() {
        assertEquals(listOf("Meets Thu, Jan 7 · you'll be about 55% in"), meets(on("current").at("2027-01-07T19:00:00+00:00")))
        assertEquals(listOf("Meets Mon, Feb 1 · you'll have finished by then"), meets(on("current").at("2027-02-01T19:00:00+00:00")))
        assertEquals("it has no meeting", listOf(null), meets(on("current")))
        val both = arrayOf(on("current").at("2027-01-21T19:00:00+00:00"), on("upcoming", id = "b").at("2027-01-07T19:00:00+00:00"))
        assertEquals("the pace goes with the first of them", listOf("Meets Thu, Jan 21", "Meets Thu, Jan 7 · you'll be about 55% in"), meets(*both))
    }

    @Test fun `how far you'll be is for who reads it, and has a pace`() {
        val one = on("current").at("2027-01-07T19:00:00+00:00")
        for (mine in listOf(null, row("Emma", "finished", 100.0), row("Emma", "want_to_read", 0.0), row("Emma", "paused", 30.0))) assertEquals(listOf("Meets Thu, Jan 7"), meets(one, mine = mine))
        assertEquals(listOf("Meets Thu, Jan 7"), meets(one, pace = null))
    }

    @Test fun `a meeting is on your own day`() {
        val club = on("current").at("2027-01-08T01:30:00+00:00")
        assertEquals("Meets Thu, Jan 7", PeopleRows.of(BookReaders(emptyList(), emptyList(), emptyList(), listOf(club), at = 5), ME, emptySet(), Cheering(ME), null, emptyMap(), null, null, "2026-12-31", "America/New_York").clubs.single().meets?.line)
    }

    @Test fun `a club alone isn't nobody`() {
        assertTrue(rows().isEmpty)
        assertFalse(rows(clubs = listOf(on("upcoming"))).isEmpty)
    }

    @Test fun `on its line you are where your library says, and nobody you blocked is`() {
        val tide = on("current", ClubPlace(ME, 20.0), ClubPlace("ana", 71.4, weekAgo = 10.0), ClubPlace("leo", 12.0), ClubPlace("tom", 50.0))
        fun at(mine: ShelfRow?) = rows(clubs = listOf(tide), mine = mine, blocked = setOf("tom")).clubs.single().race.map { it.userId to it.percent }
        assertEquals(listOf("ana" to 71.4, ME to 41.0, "leo" to 12.0), at(row("Emma", "reading", 41.0)))
        assertEquals("who finished is at the end of it", listOf(ME to 100.0, "ana" to 71.4, "leo" to 12.0), at(row("Emma", "finished", 90.0)))
        assertEquals("without a copy you have no place", listOf("ana" to 71.4, "leo" to 12.0), at(null))
        assertEquals("where they were a week ago tells who passed you", 10.0, rows(clubs = listOf(tide), mine = row("Emma", "reading", 41.0)).clubs.single().race.first { it.userId == "ana" }.weekAgo, 0.0)
    }

    @Test fun `alone on it there's no line, and none for a club that doesn't read it now`() {
        assertEquals(emptyList<Race.Row>(), rows(clubs = listOf(on("current", ClubPlace(ME, 20.0))), mine = row("Emma", "reading", 41.0)).clubs.single().race)
        assertEquals(emptyList<Race.Row>(), rows(clubs = listOf(on("finished")), mine = row("Emma", "reading", 41.0)).clubs.single().race)
    }

    @Test fun `what's new is its card's to say, when that's about this read`() {
        fun fresh(card: ClubCard) = rows(clubs = listOf(on("current")), news = mapOf("tide" to card)).clubs.single().fresh
        assertEquals(3, fresh(ClubCard("tide", clubBookId = "cb-tide", newComments = 3)))
        assertEquals(0, fresh(ClubCard("tide", clubBookId = "cb-other", newComments = 3)))
        assertEquals(0, fresh(ClubCard("quiet")))
    }

    @Test fun `one written review is in view, and everybody else is a line`() {
        val rows = rows(listOf(person("leo"), person("ana", "finished"), person("priya", "want_to_read")), listOf(card("ana", "The picnic!"), card("leo", rating = 7)))
        assertEquals(listOf("ana"), rows.shown.ids())
        assertEquals("in the order they stand", listOf("leo", "priya"), rows.folded.ids())
    }

    @Test fun `somebody alone needs no fold`() {
        assertEquals(listOf("leo") to emptyList<String>(), rows(listOf(person("leo"))).run { shown.ids() to folded.ids() })
        assertEquals(emptyList<String>() to listOf("leo", "ana"), rows(listOf(person("leo"), person("ana"))).run { shown.ids() to folded.ids() })
    }

    @Test fun `where they are, how they read it and their stars`() {
        val row = rows(listOf(person("leo", format = "audiobook")), listOf(card("leo", rating = 7))).shown.single()
        assertEquals(PeopleRows.Row(Person("leo", "leo_reads", "Leo"), "reading", "is 40% through", "Reading · audiobook", rating = 7, card = card("leo", rating = 7)), row)
    }

    @Test fun `they gave up on one edition and read another`() {
        val again = rows(listOf(person("leo")), listOf(card("leo", status = "did_not_finish"))).shown.single()
        assertTrue(again.didntFinish)
        val gaveUp = rows(listOf(person("leo", "did_not_finish")), listOf(card("leo", status = "did_not_finish"))).shown.single()
        assertFalse("its line says so", gaveUp.didntFinish)
    }

    @Test fun `somebody who's no friend but whose review you may read comes after them`() {
        val rows = rows(listOf(person("ana")), listOf(card("zoe", rating = 4), card("max"), card("kim", rating = 8, status = "did_not_finish")))
        assertEquals("who only finished it says nothing", listOf("ana", "zoe", "kim"), rows.folded.ids())
        assertEquals(listOf("is 40% through", "finished it", "didn't finish it"), rows.folded.map { it.line })
    }

    @Test fun `yours is there once somebody cheered or answered it, and you aren't among your people`() {
        assertNull(rows(cards = listOf(card(ME, "Mine", 9))).mine)
        assertTrue(rows(cards = listOf(card(ME, "Mine", 9))).isEmpty)
        val cheered = rows(listOf(person(ME)), listOf(card(ME, "Mine", 9) { it.copy(cheers = listOf(GivenCheer("clap", "ana"))) }))
        assertEquals("r-$ME", cheered.mine?.id)
        assertEquals(emptyList<String>(), (cheered.shown + cheered.folded).ids())
        assertFalse(cheered.isEmpty)
        assertEquals(2, rows(cards = listOf(card(ME) { it.copy(replies = 2) })).mine?.replies)
    }

    @Test fun `nothing of whoever you blocked stays`() {
        val zed = GivenCheer("clap", "zed")
        val rows = rows(
            listOf(person("zed"), person("ana", "finished")),
            listOf(card("zed", "Hm."), card("ana", "The picnic!") { it.copy(cheers = listOf(zed, GivenCheer("fire", "leo")), replies = 1, last = LastReply("zed", "Zed", "No.", "")) }, card(ME, "Mine") { it.copy(cheers = listOf(zed)) }),
            listOf(FinishTime("zed", "zed_reads", "Zed", place = 1, days = 2), FinishTime("ana", "ana_reads", "Ana", place = 2, days = 9)),
            blocked = setOf("zed"),
        )
        assertEquals(listOf("ana"), (rows.shown + rows.folded).ids())
        assertEquals(listOf(GivenCheer("fire", "leo")) to null, rows.shown.single().card!!.run { cheers to last })
        assertNull(rows.mine)
        assertEquals(listOf("ana"), rows.times.map { it.id })
    }

    @Test fun `a cheer you gave since is on it`() {
        val spot = CheerSpot(Cheered.Review("r-ana"), Cheer.Fire)
        fun given(at: Long) = rows(listOf(person("ana")), listOf(card("ana", "The picnic!")), cheering = Cheering(ME).with(spot, Tapped(true, at))).shown.single().card!!.cheers
        assertEquals(listOf(GivenCheer("fire", ME)), given(at = 6))
        assertEquals("the answer is newer than it", emptyList<GivenCheer>(), given(at = 4))
    }

    @Test fun `finish times are for more than you`() {
        val (you, ana) = FinishTime(ME, "sam", "Sam", place = 2, days = 9) to FinishTime("ana", "ana_reads", "Ana", place = 1, days = 7)
        assertTrue(rows(times = listOf(you)).isEmpty)
        assertEquals(listOf(ana, you), rows(times = listOf(ana, you)).times)
        assertFalse(rows(times = listOf(ana, you)).isEmpty)
    }

    @Test fun `with nobody it's empty`() = assertTrue(rows().isEmpty)
}
