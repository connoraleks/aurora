package live.bookworms.app.shell

import androidx.navigation3.runtime.NavKey
import live.bookworms.app.friends.NumbersReader
import live.bookworms.app.library.Layout
import live.bookworms.app.news.newsDoor
import live.bookworms.app.shell.Tab.Home
import live.bookworms.app.shell.Tab.Library
import live.bookworms.app.shell.Tab.Search
import live.bookworms.app.shell.Tab.Social
import live.bookworms.app.shell.Tab.You
import live.bookworms.app.social.SocialPart
import live.bookworms.rules.AppPlace
import live.bookworms.rules.BookKind
import live.bookworms.rules.NumbersChart
import live.bookworms.rules.Panel
import live.bookworms.rules.Person
import live.bookworms.rules.WebLink
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner

private data class Book(val title: String) : NavKey

@RunWith(RobolectricTestRunner::class)
class PlacesTest {
    private val places = Places().apply { restore("ana") }
    private fun first(tab: Tab) = listOf<NavKey>(FirstPage(tab))

    @Test fun `it opens on Home, every tab on its first page`() {
        assertEquals(Home, places.tab)
        for (tab in Tab.entries) assertEquals(first(tab), places.stack(tab).toList())
    }

    @Test fun `each tab keeps its own pages`() {
        places.select(Library)
        places.stack(Library) += Book("Piranesi")
        places.select(Social)
        assertEquals(first(Social), places.stack(Social).toList())
        places.select(Library)
        assertEquals(first(Library) + Book("Piranesi"), places.stack(Library).toList())
    }

    @Test fun `What's new leads to your friends, clubs and messages, whatever was open there`() {
        for ((to, part) in listOf("clubs" to SocialPart.Clubs, "friends" to SocialPart.Friends, "messages" to SocialPart.Messages)) {
            places.select(Social)
            places.open(ClubKey("tide"))
            places.select(Home)
            places.newsDoor(to) {}!!.invoke()
            assertEquals(to, Social to part, places.tab to places.social)
            assertEquals(first(Social), places.stack(Social).toList())
        }
        places.newsDoor("league") {}!!.invoke()
        assertEquals(LeagueKey(), places.stack(Social).last())
        assertNull(places.newsDoor("moon") {})
    }

    @Test fun `tapping the open tab goes to its first page`() {
        places.select(Library)
        places.stack(Library) += listOf(Book("Piranesi"), Book("Babel"))
        places.select(Library)
        assertEquals(first(Library), places.stack(Library).toList())
        assertEquals(Library, places.tab)
    }

    @Test fun `and from its first page to the top of it`() {
        places.select(Library)
        assertEquals(0, places.toTop)
        places.select(Library)
        assertEquals(1, places.toTop)
        places.stack(Library) += Book("Piranesi")
        places.select(Library)
        assertEquals(1, places.toTop)
    }

    @Test fun `Back closes the top page, then goes to Home, then leaves the app`() {
        places.select(Library)
        places.stack(Library) += Book("Piranesi")
        assertTrue(places.back())
        assertEquals(Library to first(Library), places.tab to places.stack(Library).toList())
        assertTrue(places.back())
        assertEquals(Home, places.tab)
        assertFalse(places.back())
    }

    @Test fun `on Home, Back closes Home's pages`() {
        places.stack(Home) += Book("Piranesi")
        assertTrue(places.back())
        assertEquals(first(Home), places.stack(Home).toList())
    }

    // A link into the app

    @Test fun `a link opens its page on Home`() {
        places.select(Search)
        places.open(BookKey("b1"))
        places.follow(WebLink.Audible)
        assertEquals(Home to first(Home) + AudibleKey, places.tab to places.stack(Home).toList())
        assertEquals(first(Search) + BookKey("b1"), places.stack(Search).toList())
        places.follow(WebLink.Person("ana_reads"))
        places.follow(WebLink.Book("b2"))
        assertEquals(first(Home) + AudibleKey + PersonKey("ana_reads") + BookKey("b2"), places.stack(Home).toList())
        places.follow(WebLink.Person("ana_reads"))
        assertEquals("the same link again brings it up", first(Home) + AudibleKey + BookKey("b2") + PersonKey("ana_reads"), places.stack(Home).toList())
        places.follow(WebLink.Shelf("s1", replies = true))
        assertEquals(ShelfKey("s1", atReplies = true), places.stack(Home).last())
    }

    @Test fun `your own page is the You tab`() {
        places.open(BookKey("b1"))
        places.follow(WebLink.Person("ana_reads"))
        places.mine("ana_reads")
        assertEquals(You to first(Home) + BookKey("b1"), places.tab to places.stack(Home).toList())
    }

    @Test fun `and shows it, not what you left open there`() {
        places.select(You)
        places.open(StatsKey)
        places.follow(WebLink.Person("ana_reads"))
        places.mine("ana_reads")
        assertEquals(first(You), places.stack(You).toList())
    }

    // After the phone closed the app

    private fun reopened() = Places.of(places.save())

    @Test fun `the tab comes back for the same account`() {
        places.select(You)
        assertEquals(You, reopened().apply { restore("ana") }.tab)
    }

    @Test fun `but not for another one`() {
        places.select(You)
        assertEquals(Home, reopened().apply { restore("ben") }.tab)
    }

    @Test fun `nor after signing out`() {
        places.select(Search)
        places.stack(Search) += Book("Piranesi")
        places.forget()
        assertEquals(Home to first(Search), places.tab to places.stack(Search).toList())
        assertEquals(Home, reopened().apply { restore("ana") }.tab)
    }

    @Test fun `signing in again while the app is open doesn't move you`() {
        places.select(Social)
        places.restore("ana")
        assertEquals(Social, places.tab)
        places.restore("ben")
        assertEquals(Home, places.tab)
    }

    @Test fun `the pages open on each tab come back too, for the same account`() {
        places.open(BookKey("b1"))
        places.select(Library)
        places.open(BookKey("b2"))
        places.open(ChaptersKey("b2"))
        val author = AuthorKey("Ursula K. Le Guin", "OL1A", years = "1929–2018")
        places.open(author)
        val back = reopened().apply { restore("ana") }
        assertEquals(Library to first(Library) + BookKey("b2") + ChaptersKey("b2") + author, back.tab to back.stack(Library).toList())
        assertEquals(first(Home) + BookKey("b1"), back.stack(Home).toList())
    }

    @Test fun `but not for another one, whose tabs all start at their first page`() {
        places.open(BookKey("b1"))
        val back = reopened().apply { restore("ben") }
        assertEquals(first(Home), back.stack(Home).toList())
        // Nor is it left lying there for the next time the app closes.
        assertEquals(first(Home), Places.of(back.save()).apply { restore("ben") }.stack(Home).toList())
    }

    @Test fun `a page this version doesn't know is left out`() {
        places.open(BookKey("b1"))
        val saved = places.save()
        val pages = saved.getStringArrayList("pages Home")!!
        pages.add(0, """{"type":"moonbase","name":"x"}""")
        pages.add("not a page")
        assertEquals(first(Home) + BookKey("b1"), Places.of(saved).apply { restore("ana") }.stack(Home).toList())
    }

    // Opening and leaving

    @Test fun `two taps on a cover open its page once`() {
        places.open(BookKey("b1"))
        places.open(BookKey("b1"))
        assertEquals(first(Home) + BookKey("b1"), places.stack(Home).toList())
        places.open(ChaptersKey("b1"))
        assertEquals(3, places.stack(Home).size)
    }

    @Test fun `a page that's open further down comes to the top, and isn't there twice`() {
        for (page in listOf(BookKey("b1"), ChaptersKey("b1"), BookKey("b2"), BookKey("b1"))) places.open(page)
        assertEquals(first(Home) + ChaptersKey("b1") + BookKey("b2") + BookKey("b1"), places.stack(Home).toList())
    }

    // Finding a book to add

    @Test fun `asked for from the Library, Search is ready, and Back leads to the Library`() {
        places.select(Search)
        places.open(BookKey("b1"))
        places.select(Library)
        places.find()
        assertEquals(Search to first(Search), places.tab to places.stack(Search).toList())
        assertEquals("", places.finding)
        places.found()
        assertNull(places.finding)
        places.find("dune")
        assertEquals("dune", places.finding)
        places.found()
        assertEquals(Search, places.tab)
        places.select(Library)
        places.find()
        places.found()
        assertEquals("What lies under Search is where you came from", Library, places.under)
        val back = reopened().apply { restore("ana") }
        assertEquals(Library, back.under)
        assertTrue(places.back())
        assertEquals(Library, places.tab)
        assertEquals(Home, places.under)
        assertTrue(places.back())
        assertEquals(Home, places.tab)
    }

    @Test fun `from Search's own tab, Back leads Home as ever`() {
        places.select(Library)
        places.find()
        places.select(Social)
        places.select(Search)
        places.back()
        assertEquals(Home, places.tab)
    }

    @Test fun `Discover is the Library's other half, and stays open`() {
        assertFalse(places.discovering)
        places.select(Library)
        places.open(BookKey("b1"))
        places.select(Home)
        places.discover()
        assertEquals(Library to first(Library), places.tab to places.stack(Library).toList())
        assertTrue(places.discovering)
        assertTrue(reopened().apply { restore("ana") }.discovering)
        assertFalse(reopened().apply { restore("ben") }.discovering)
        places.turn(discovering = false)
        assertFalse(places.discovering)
    }

    @Test fun `Social stays at the part you turned to`() {
        assertEquals(SocialPart.Friends, places.social)
        places.turn(SocialPart.Messages)
        places.select(Home)
        assertEquals(SocialPart.Messages, places.social)
        assertEquals(SocialPart.Messages, reopened().apply { restore("ana") }.social)
        assertEquals(SocialPart.Friends, reopened().apply { restore("ben") }.social)
    }

    @Test fun `a cheer leads to all of them, among your friends`() {
        places.select(Social)
        places.turn(SocialPart.Messages)
        places.open(PeopleKey())
        places.select(Home)
        places.cheers()
        assertEquals(Social to first(Social), places.tab to places.stack(Social).toList())
        assertEquals(SocialPart.Friends to true, places.social to places.cheering)
        places.cheered()
        assertFalse(places.cheering)
        places.cheers()
        places.forget()
        assertFalse(places.cheering)
        assertTrue(places.back().not())
    }

    @Test fun `the pages about people come back`() {
        places.select(Social)
        places.open(PeopleKey(find = true))
        places.open(PersonKey("ana_reads"))
        places.open(ReviewKey("r1", shown = true))
        places.open(ShelfKey("cozy", atReplies = true))
        places.open(BuddyReadKey("b-salt"))
        places.open(LendingKey)
        places.open(BorrowKey("ana-orchard"))
        assertEquals(first(Social) + PeopleKey(find = true) + PersonKey("ana_reads") + ReviewKey("r1", shown = true) + ShelfKey("cozy", atReplies = true) + BuddyReadKey("b-salt") + LendingKey + BorrowKey("ana-orchard"), reopened().apply { restore("ana") }.stack(Social).toList())
    }

    @Test fun `a removed book's pages go from every tab`() {
        places.open(BookKey("b1"))
        places.open(ChaptersKey("b1"))
        places.select(Library)
        places.open(BookKey("b2"))
        places.open(BookKey("b1"))
        places.leave("b1")
        assertEquals(first(Home), places.stack(Home).toList())
        assertEquals(first(Library) + BookKey("b2"), places.stack(Library).toList())
    }

    @Test fun `your numbers and the books behind one come back`() {
        val opened = listOf(StatsKey, HistoryKey("2026-12-24"), NumbersKey(), NumbersBooksKey("2026", NumbersChart.AUTHOR, "mara ellison"))
        opened.forEach(places::open)
        assertEquals(first(Home) + opened, Places.of(places.save()).apply { restore("ana") }.stack(Home).toList())
    }

    @Test fun `somebody's stacks and numbers come back, each on a page of its own`() {
        val ana = NumbersReader("ana", "Ana")
        val opened = listOf(
            PersonKey("ana_reads"), TheirStackKey("ana_reads", layout = Layout.List), TheirStackKey("ana_reads", stackId = "s"), TheirStackKey("ana_reads", series = "dune", kind = BookKind.Books, layout = Layout.Spines),
            NumbersKey(ana), NumbersKey(NumbersReader("leo", "Leo")), NumbersKey(), NumbersBooksKey("all", NumbersChart.ALL, reader = ana), NumbersBooksKey("all", NumbersChart.ALL),
            TrophiesKey(ana), TrophiesKey(ana, "critic"), TrophiesKey(), TrophiesKey(opensOn = "critic"),
        )
        opened.forEach(places::open)
        assertEquals(first(Home) + opened, Places.of(places.save()).apply { restore("ana") }.stack(Home).toList())
    }

    @Test fun `what's open of somebody you don't see anymore goes`() {
        val (ana, leo) = NumbersReader("ana", "Ana") to NumbersReader("leo", "Leo")
        val stay = listOf(PersonKey("leo_reads"), NumbersKey(leo), NumbersKey(), TrophiesKey(leo, "critic"), TrophiesKey())
        (stay + listOf(PersonKey("ana_reads"), TheirStackKey("ana_reads", stackId = "s"), NumbersKey(ana), NumbersBooksKey("all", NumbersChart.ALL, reader = ana), TrophiesKey(ana), TrophiesKey(ana, "critic"))).forEach(places::open)
        places.leave(Person("ana", "ana_reads", "Ana Reyes"))
        assertEquals(first(Home) + stay, places.stack(Home).toList())
    }

    @Test fun `numbers kept before anybody else had any are yours`() {
        val saved = places.save().apply { putStringArrayList("pages Home", arrayListOf("""{"type":"numbers"}""", """{"type":"numbers books","scope":"2026","chart":"ALL"}""")) }
        assertEquals(first(Home) + NumbersKey() + NumbersBooksKey("2026", NumbersChart.ALL), Places.of(saved).apply { restore("ana") }.stack(Home).toList())
    }

    @Test fun `nothing saved, or a tab that is gone, is Home`() {
        assertEquals(Home, Places.of(null).tab)
        val saved = places.save().apply { putString("tab", "Clubs") }
        assertEquals(Home, Places.of(saved).apply { restore("ana") }.tab)
    }

    @Test fun `an invite leads to your clubs, with its code until you're done with it`() {
        places.open(BookKey("b1"))
        places.select(Social)
        places.open(PeopleKey())
        places.follow(WebLink.Join("ABCDE23456"))
        assertEquals(Social to first(Social), places.tab to places.stack(Social).toList())
        assertEquals(SocialPart.Clubs to "ABCDE23456", places.social to places.joining)
        assertEquals("it's still there after the phone closed the app", "ABCDE23456", reopened().apply { restore("ana") }.joining)
        assertNull("but is nobody else's", reopened().apply { restore("ben") }.joining)
        places.joined()
        assertNull(places.joining)
        assertNull(reopened().apply { restore("ana") }.joining)
    }

    @Test fun `a book of an invite is looked at, and the invite is back after it`() {
        places.open(BookKey("b1"))
        places.follow(WebLink.Join("ABCDE23456"))
        places.peek("ABCDE23456", BookKey("b1"))
        assertEquals(first(Social) + BookKey("b1"), places.stack(Social).toList())
        assertNull("it would lie over the book", places.joining)
        places.open(AuthorKey("Ines Duarte"))
        places.back()
        assertNull(places.joining)
        val later = reopened().apply { restore("ana") }
        assertNull("also after the phone closed the app", later.joining)
        for (one in listOf(places, later)) {
            one.back()
            assertEquals("the other one further down on Home is none of it", "ABCDE23456", one.joining)
        }
        assertNull("but is nobody else's", reopened().apply { restore("ben") }.joining)
        places.peek("ABCDE23456", BookKey("b2"))
        assertNull(places.joining)
        places.back()
        places.joined()
        assertNull(places.joining)
    }

    @Test fun `another invite shows at once, whatever is open of the one before`() {
        places.follow(WebLink.Join("ABCDE23456"))
        places.peek("ABCDE23456", BookKey("b1"))
        places.follow(WebLink.Join("TTTTT22222"))
        assertEquals("TTTTT22222", places.joining)
        places.peek("TTTTT22222", BookKey("b1"))
        places.join()
        assertEquals("", places.joining)
        places.peek("TTTTT22222", BookKey("b1"))
        places.forget()
        places.open(BookKey("b1"))
        places.back()
        assertNull(places.joining)
    }

    @Test fun `an invite is back only from its book, not after you went elsewhere`() {
        val ways = mapOf<String, Places.() -> Unit>(
            "a link to a goal" to { follow(WebLink.ClubGoal("tide", 2027)) },
            "your friends" to { cheers() },
            "your clubs" to { clubs() },
            "a second tap on the tab" to { select(Social) },
            "the book gone while you were on Home" to { select(Home); leave("b1") },
        )
        for ((way, go) in ways) {
            val places = Places()
            places.follow(WebLink.Join("ABCDE23456"))
            places.peek("ABCDE23456", BookKey("b1"))
            places.go()
            assertNull(way, places.joining)
            places.select(Social)
            while (places.back()) assertNull("$way, and back", places.joining)
        }
        places.follow(WebLink.Join("ABCDE23456"))
        places.peek("ABCDE23456", BookKey("b1"))
        places.select(Home)
        places.open(BookKey("b2"))
        places.back()
        assertNull(places.joining)
        places.select(Social)
        assertNull("its book is still open", places.joining)
        places.leave("b1")
        assertEquals("the book you were on went from under you", "ABCDE23456", places.joining)
    }

    @Test fun `a club's goal opens over your clubs`() {
        places.open(BookKey("b1"))
        places.follow(WebLink.ClubGoal("tide", 2027))
        assertEquals(Social to first(Social) + ClubGoalKey("tide", 2027), places.tab to places.stack(Social).toList())
        assertEquals(SocialPart.Clubs, places.social)
        assertEquals(first(Home) + BookKey("b1"), places.stack(Home).toList())
        places.follow(WebLink.Goals)
        assertEquals(first(Social) + ClubGoalsKey, places.stack(Social).toList())
        assertNull(places.joining)
        assertEquals("they come back", first(Social) + ClubGoalsKey, reopened().apply { restore("ana") }.stack(Social).toList())
        places.open(ClubGoalKey("tide"))
        assertTrue(places.leaveClub("tide"))
        assertEquals(first(Social) + ClubGoalsKey, places.stack(Social).toList())
    }

    @Test fun `a club you aren't in anymore goes, wherever it's open`() {
        val stay = listOf(ClubKey("quiet"), ClubPeopleKey("quiet"), ClubSettingsKey("quiet"), ClubReportsKey("quiet"), ClubBooksKey("quiet"), DiscussionKey("quiet", "cb-moss"))
        (stay + ClubKey("tide") + ClubPeopleKey("tide") + ClubSettingsKey("tide") + ClubReportsKey("tide") + ClubBooksKey("tide") + DiscussionKey("tide", "cb-salt")).forEach(places::open)
        places.select(Social)
        places.open(ClubKey("tide"))
        assertTrue(places.leaveClub("tide"))
        assertEquals(first(Home) + stay, places.stack(Home).toList())
        assertEquals(first(Social), places.stack(Social).toList())
        assertFalse("nothing of it was open", places.leaveClub("tide"))
        assertEquals("they come back", first(Home) + stay, reopened().apply { restore("ana") }.stack(Home).toList())
    }

    @Test fun `what's new leads to its page, and Back to the list`() {
        val club = "c"
        val pages = mapOf<AppPlace, List<NavKey>>(
            AppPlace.Linked(WebLink.Book("b2")) to listOf(BookKey("b2")),
            AppPlace.Linked(WebLink.Person("ana_reads")) to listOf(PersonKey("ana_reads")),
            AppPlace.Linked(WebLink.Shelf("s1", replies = true)) to listOf(ShelfKey("s1", atReplies = true)),
            AppPlace.Linked(WebLink.ClubGoal(club, 2026)) to listOf(ClubGoalKey(club, 2026)),
            AppPlace.Linked(WebLink.Goals) to listOf(ClubGoalsKey),
            AppPlace.League to listOf(LeagueKey()),
            AppPlace.Borrowing to listOf(LendingKey),
            AppPlace.BuddyRead("r1") to listOf(BuddyReadKey("r1")),
            AppPlace.Review("u1") to listOf(ReviewKey("u1")),
            AppPlace.Club(club) to listOf(ClubKey(club)),
            AppPlace.Discussion(club, "cb") to listOf(DiscussionKey(club, "cb")),
            AppPlace.Meetings(club) to listOf(ClubMeetingsKey(club)),
            AppPlace.Meeting(club, "m1") to listOf(MeetingKey(club, "m1")),
            AppPlace.Vote(club) to listOf(VoteKey(club)),
            AppPlace.Polls(club) to listOf(PollsKey(club)),
            AppPlace.Library(club) to listOf(LibraryKey(club)),
            AppPlace.Guestbook("ana_reads") to listOf(PersonKey("ana_reads")),
        )
        for ((place, opened) in pages) {
            val places = Places().apply { select(Tab.Search); open(NotificationsKey) }
            places.open(place)
            assertEquals("$place", listOf(FirstPage(Tab.Search), NotificationsKey) + opened, places.stack(Tab.Search).toList())
            places.back()
            assertEquals(NotificationsKey, places.stack(places.tab).last())
        }
    }

    @Test fun `what's new among friends or clubs leads to Social, out from under the list`() {
        for ((place, part) in listOf(AppPlace.Friends to SocialPart.Friends, AppPlace.Cheers to SocialPart.Friends, AppPlace.Clubs to SocialPart.Clubs)) {
            val places = Places().apply { select(Tab.Social); open(NotificationsKey) }
            places.open(place)
            assertEquals(Tab.Social to part, places.tab to places.social)
            assertEquals(listOf<NavKey>(FirstPage(Tab.Social)), places.stack(Tab.Social).toList())
            assertEquals(place == AppPlace.Cheers, places.cheering)
        }
        // On another tab the list stays for when you come back to it.
        val places = Places().apply { open(NotificationsKey) }
        places.open(AppPlace.Friends)
        assertEquals(NotificationsKey, places.stack(Tab.Home).last())
    }

    @Test fun `your own guestbook is on your tab`() {
        val places = Places().apply { open(NotificationsKey) }
        places.open(AppPlace.Guestbook("sam"), you = "sam")
        assertEquals(Tab.You, places.tab)
        assertEquals(listOf<NavKey>(FirstPage(Tab.You)), places.stack(Tab.You).toList())
        assertEquals(Landing("sam", Panel.Guestbook), places.landing)
    }

    @Test fun `their page opens at a panel, once`() {
        places.land("ana_reads", Panel.Guestbook)
        assertEquals(PersonKey("ana_reads"), places.stack(Home).last())
        assertEquals(Landing("ana_reads", Panel.Guestbook), places.landing)
        places.landed()
        assertNull(places.landing)
        val leaves = listOf<Places.() -> Unit>({ select(Tab.Library) }, { open(BookKey("a")) }, { find() }, { cheers() }, { discover() }, { tagged() }, { back() }, { follow(WebLink.Audible) }, { forget() })
        for ((i, leave) in leaves.withIndex()) {
            places.land("ana_reads", Panel.Guestbook)
            places.leave()
            assertNull("$i: whoever goes on meanwhile isn't taken there later", places.landing)
        }
    }

    @Test fun `to your books with a tag, from wherever it's tapped`() {
        val places = Places()
        places.select(Tab.Library)
        places.turn(true)
        places.open(BookKey("a"))
        places.tagged()
        assertEquals(Tab.Library, places.tab)
        assertEquals("its first page", 1, places.stack(Tab.Library).size)
        assertFalse("your own books", places.discovering)
    }
}
