package live.bookworms.app.home

import androidx.compose.runtime.remember
import androidx.compose.ui.semantics.SemanticsActions
import androidx.compose.ui.test.ComposeUiTest
import androidx.compose.ui.test.ExperimentalTestApi
import androidx.compose.ui.test.SemanticsMatcher
import androidx.compose.ui.test.hasText
import androidx.compose.ui.test.onNodeWithText
import androidx.compose.ui.test.performScrollTo
import androidx.compose.ui.test.performSemanticsAction
import androidx.compose.ui.test.waitUntilAtLeastOneExists
import java.time.LocalDateTime
import java.time.ZoneId
import live.bookworms.app.data.ClubCard
import live.bookworms.app.data.FakeBackend
import live.bookworms.app.data.Invitation
import live.bookworms.app.data.ME
import live.bookworms.app.data.Me
import live.bookworms.app.data.MyClub
import live.bookworms.app.data.NextMeeting
import live.bookworms.app.data.ReadingNow
import live.bookworms.app.data.Session
import live.bookworms.app.data.copiesHere
import live.bookworms.app.design.picture
import live.bookworms.app.friends.reader
import live.bookworms.app.friends.stamps
import live.bookworms.app.friends.week
import live.bookworms.app.library.row
import live.bookworms.app.shell.Account
import live.bookworms.app.shell.MainScreen
import live.bookworms.app.shell.Places
import live.bookworms.app.stats.someStats
import live.bookworms.rules.BookPerson
import live.bookworms.rules.Bookplate
import live.bookworms.rules.Cheer
import live.bookworms.rules.CheeredCopy
import live.bookworms.rules.CheeredLog
import live.bookworms.rules.ClubLook
import live.bookworms.rules.ClubPlace
import live.bookworms.rules.ClubRole
import live.bookworms.rules.FinishEstimate
import live.bookworms.rules.FoundBook
import live.bookworms.rules.FriendBook
import live.bookworms.rules.HomeOrder
import live.bookworms.rules.OutsideRating
import live.bookworms.rules.PlateFrame
import live.bookworms.rules.PlateInk
import live.bookworms.rules.PlateMotif
import live.bookworms.rules.ReceivedCheer
import live.bookworms.rules.ReviewPart
import live.bookworms.rules.SpaceBook
import live.bookworms.rules.Suggestion
import live.bookworms.rules.SuggestionRow
import live.bookworms.rules.UpcomingGoal
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner

@OptIn(ExperimentalTestApi::class)
@RunWith(RobolectricTestRunner::class)
class HomePictures {
    private val service = FakeBackend(Session.SignedIn(ME, "sam@example.com", true)).apply {
        me = Me("Sam Reed", "sam")
        people = listOf(reader("ana", "Ana Reyes"))
        friendIds = listOf("ana")
        clubs = listOf(MyClub("thursday", "Thursday Night Readers", ClubRole.Member, 4, look = ClubLook(Bookplate(PlateFrame.entries.last(), PlateInk.entries.last(), PlateMotif.Coffee))))
        clubCards = mapOf("thursday" to ClubCard(
            "thursday", SpaceBook("book-The Lantern Keeper", "The Lantern Keeper", listOf("Mara Ellison")), "cb", mine = 42.0, average = 52.4, readers = 4, newComments = 3,
            meeting = NextMeeting("m", "2027-01-05T19:00:00+00:00", "America/New_York"),
        ))
        places = mapOf("cb" to listOf(ClubPlace(ME, 42.0), ClubPlace("ana", 88.0), ClubPlace("leo", 55.0), ClubPlace("priya", 21.0)))
        bookPeople = listOf("ana" to "Ana Reyes", "leo" to "Leo Park", "priya" to "Priya Nair").map { (id, name) -> BookPerson(id, id, name, status = "reading") }
    }
    private val copies = copiesHere()

    private val evening = LocalDateTime.of(2026, 12, 29, 19, 0)
    private fun ago(minutes: Long) = evening.minusMinutes(minutes).atZone(ZoneId.systemDefault()).toInstant().toString()

    private fun draw(name: String, shown: SemanticsMatcher, now: () -> LocalDateTime = { evening }, then: ComposeUiTest.() -> Unit = {}) = picture(name, until = shown, then = { waitUntilAtLeastOneExists(hasText("Good evening, Sam."), 5_000); then() }) {
        MainScreen(service, copies, remember { Account(ME, "sam@example.com") }, remember { Places() }, now) {}
    }

    private fun reading() {
        service.books = listOf(
            row("The Lantern Keeper", percent = 42.0, author = "Mara Ellison", updated = "2026-12-29T09:00:00Z"),
            row("The Glass Orchard", percent = 63.0, author = "Theo Vance", updated = "2026-12-08T09:00:00Z"),
            row("Night Trains of the Upper Valley and Other Unreliable Timetables", percent = 99.6, author = "P. Q. Abernathy-Featherstone", updated = "2026-12-06T09:00:00Z"),
            row("The Quiet Tide", "want_to_read", author = "Ines Moreau"), row("Violet Hour", "want_to_read", author = "A. K. Lindqvist"),
            row("A Map of Rain", "want_to_read", author = "Sol Vega"), row("Winter Bees", "want_to_read", author = "Ida Strand"),
            row("Small Hours", "want_to_read", author = null), row("Hollow Pines", "want_to_read", author = "R. J. Okafor"),
        )
        service.stats = someStats.copy(estimates = mapOf("The Lantern Keeper" to FinishEstimate("223 pages left", 3.0, 14, "2027-01-12"), "The Glass Orchard" to FinishEstimate("3h 10m left")))
    }

    @Test fun home() {
        reading()
        draw("home", hasText("Up next"))
    }

    @Test fun `home, down to your clubs`() {
        reading()
        draw("home-clubs", hasText("Your clubs")) { onNodeWithText("Up next").performScrollTo() }
    }

    @Test fun `home, almost there`() {
        reading()
        service.boards = mapOf(ME to stamps())
        draw("home-almost", hasText("This week")) {
            waitUntilAtLeastOneExists(hasText("Almost there: Page turner, Level 2"), 5_000)
            onNodeWithText("Also reading").performScrollTo()
        }
    }

    /** A friend with a book open and one who just logged, and three cheers for two things. */
    private fun friends() {
        reading()
        service.people = listOf(reader("ana", "Ana Reyes"), reader("leo", "Leo Park"), reader("priya", "Priya Nair"))
        service.friendIds = listOf("ana", "leo", "priya")
        val (ana, leo, priya) = service.people.map { it.person }
        val keeper = FriendBook("keeper", "The Lantern Keeper", "Mara Ellison")
        service.readers = listOf(ReadingNow(leo, FriendBook("salt", "The Salt Road of the Northern Isles"), ago(65), ago(1), fromLog = false), ReadingNow(ana, FriendBook("emma", "Emma"), ago(3), ago(3), fromLog = true))
        service.cheersGot = listOf(
            ReceivedCheer(priya, Cheer.Fire, ago(20), log = CheeredLog(1, 42.0, keeper)), ReceivedCheer(ana, Cheer.Clap, ago(30), log = CheeredLog(1, 42.0, keeper)),
            ReceivedCheer(leo, Cheer.Party, ago(90), copy = CheeredCopy("r", ReviewPart.Review, FriendBook("tide", "The Quiet Tide"))),
        )
    }

    @Test fun `home, with friends reading and cheering`() {
        friends()
        draw("home-friends", hasText("READING NOW"))
    }

    @Test fun `home on a Monday, with how the league ended`() {
        friends()
        val monday = LocalDateTime.of(2026, 12, 28, 19, 0)
        service.itIs = monday.atZone(ZoneId.systemDefault()).toInstant()
        service.leagueJoined = true
        service.leagues = mapOf(1 to listOf("ana" to 640, "priya" to 410, "leo" to 200, ME to 35).mapIndexed { i, (who, points) -> service.week(who, points, i + 1, start = "2026-12-21") })
        draw("home-monday", hasText("Last week's league"), { monday })
    }

    @Test fun `home, with friends, in your own order`() {
        friends()
        service.home = HomeOrder.of(listOf("current", "friends", "also", "next", "week"), emptyList())
        draw("home-friends-arranged", hasText("READING NOW"))
    }

    @Test fun `home, in your own order`() {
        reading()
        service.home = HomeOrder.of(listOf("week", "also", "next", "current"), emptyList())
        draw("home-arranged", hasText("This week"))
    }

    @Test fun `arrange home`() {
        reading()
        service.home = HomeOrder.of(emptyList(), listOf("also"))
        draw("home-arrange", hasText("Arrange Home")) {
            onNodeWithText("Arrange Home").performSemanticsAction(SemanticsActions.OnClick)
            waitUntilAtLeastOneExists(hasText("Back to the usual Home"), 5_000)
        }
    }

    @Test fun `home, one book on the go`() {
        service.books = listOf(row("The Lantern Keeper", percent = 42.0, author = "Mara Ellison"))
        draw("home-one", hasText("The Lantern Keeper"))
    }

    private fun pick(name: String, author: String, reason: String, average: Double, count: Int) =
        Suggestion(name, null, FoundBook(name, authors = listOf(author), openLibraryId = name), reason, OutsideRating(average, count, "Open Library"))
    private val picks = listOf(
        SuggestionRow(
            "picked", "Picked for you",
            items = listOf(
                pick("Salt and Lanterns", "Mara Ellison", "More by Mara Ellison", 4.2, 1204), pick("The Harbor at the End of Every Map", "Ines Moreau", "Because you loved The Glass Orchard", 4.0, 389),
                pick("Slow Weather", "Theo Vance", "Friends loved it", 3.9, 57),
            ),
        ),
    )

    @Test fun `home, nothing on the go`() {
        service.books = listOf(row("The Quiet Tide", "want_to_read", author = "Ines Moreau"), row("Violet Hour", "want_to_read", author = "A. K. Lindqvist"))
        service.quickRows = picks
        draw("home-empty", hasText("Find your next read"))
    }

    private fun nobody() {
        service.friendIds = emptyList()
        service.clubs = emptyList()
    }

    @Test fun `home, a book in and nobody here yet`() {
        reading()
        nobody()
        draw("home-steps", hasText("Getting started")) { onNodeWithText("Add a friend").performScrollTo() }
    }

    @Test fun `home, after your first log`() {
        reading()
        nobody()
        service.invitation = Invitation(hasLogged = true, done = false)
        draw("home-invite", hasText("Reading's better together")) { onNodeWithText("Also reading").performScrollTo() }
    }

    @Test fun `home, asking for next year's goal`() {
        reading()
        service.stats = service.stats.copy(yearGoal = null, upcomingGoal = UpcomingGoal(2027), goalPrompt = 2027)
        draw("home-goal-card", hasText("Set your 2027 reading goal"))
    }

    @Test fun `home, the first day`() {
        nobody()
        service.quickRows = picks
        draw("home-first", hasText("Find your next read"))
    }
}
