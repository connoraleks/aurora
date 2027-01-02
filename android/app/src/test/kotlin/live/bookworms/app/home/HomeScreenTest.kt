package live.bookworms.app.home

import android.content.Intent
import androidx.activity.ComponentActivity
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import androidx.compose.ui.test.SemanticsNodeInteraction
import androidx.compose.ui.test.assert
import androidx.compose.ui.test.assertIsDisplayed
import androidx.compose.ui.test.assertIsNotDisplayed
import androidx.compose.ui.test.getUnclippedBoundsInRoot
import androidx.compose.ui.test.hasClickAction
import androidx.compose.ui.test.hasContentDescription
import androidx.compose.ui.test.hasSetTextAction
import androidx.compose.ui.test.hasText
import androidx.compose.ui.test.isHeading
import androidx.compose.ui.test.isToggleable
import androidx.compose.ui.test.junit4.v2.createAndroidComposeRule
import androidx.compose.ui.test.onNodeWithContentDescription
import androidx.compose.ui.test.onNodeWithText
import androidx.compose.ui.test.performClick
import androidx.compose.ui.test.performScrollTo
import androidx.compose.ui.test.performTextInput
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.height
import java.time.LocalDateTime
import kotlinx.coroutines.CompletableDeferred
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.launch
import kotlinx.coroutines.runBlocking
import kotlinx.serialization.builtins.serializer
import live.bookworms.app.clubs.ClubDoors
import live.bookworms.app.clubs.ClubStore
import live.bookworms.app.clubs.ClubsHere
import live.bookworms.app.clubs.OpenVotes
import live.bookworms.app.data.BackendError
import live.bookworms.app.data.FakeBackend
import live.bookworms.app.data.Invitation
import live.bookworms.app.data.ME
import live.bookworms.app.data.Me
import live.bookworms.app.data.MyClub
import live.bookworms.app.data.ReadingStats
import live.bookworms.app.data.copiesHere
import live.bookworms.app.design.BookWormsTheme
import live.bookworms.app.design.everyTargetIsBigEnough
import live.bookworms.app.design.heard
import live.bookworms.app.discover.Dismissals
import live.bookworms.app.discover.NextReadCard
import live.bookworms.app.discover.NextReadModel
import live.bookworms.app.discover.SeenSuggestions
import live.bookworms.app.discover.SuggestionDoors
import live.bookworms.app.discover.SuggestionParts
import live.bookworms.app.discover.Tastes
import live.bookworms.app.friends.ActivityStore
import live.bookworms.app.friends.FriendStore
import live.bookworms.app.friends.LeagueStore
import live.bookworms.app.friends.LendingDoors
import live.bookworms.app.friends.NOON
import live.bookworms.app.friends.PeopleDoors
import live.bookworms.app.friends.stamps
import live.bookworms.app.friends.withPeople
import live.bookworms.app.library.Adding
import live.bookworms.app.library.BookActions
import live.bookworms.app.library.Notes
import live.bookworms.app.library.Outcome
import live.bookworms.app.library.ShelfModel
import live.bookworms.app.library.ShelfModelTest
import live.bookworms.app.library.row
import live.bookworms.app.messages.MessageDoors
import live.bookworms.app.shell.LocalPageRoom
import live.bookworms.app.stats.someStats
import live.bookworms.rules.ClubRole
import live.bookworms.rules.FinishEstimate
import live.bookworms.rules.FoundBook
import live.bookworms.rules.GoalChoice
import live.bookworms.rules.HomeOrder
import live.bookworms.rules.OutsideRating
import live.bookworms.rules.Suggestion
import live.bookworms.rules.SuggestionRow
import live.bookworms.rules.UpcomingGoal
import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Rule
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.RuntimeEnvironment
import org.robolectric.Shadows.shadowOf
import org.robolectric.annotation.Config

@RunWith(RobolectricTestRunner::class)
@Config(qualifiers = "w411dp-h891dp-xhdpi")
class HomeScreenTest {
    @get:Rule val page = createAndroidComposeRule<ComponentActivity>()

    private val tidewater get() = listOf(MyClub("tide", "Tidewater", ClubRole.Member, 4))
    private val service = FakeBackend().apply {
        withPeople()
        clubs = tidewater
        youAsked = emptyList()
        readers = emptyList()
        stats = ReadingStats("2026-12-29", mapOf("Piranesi" to FinishEstimate("160 pages left", 4.0, 1, "2026-12-30"), "Emma" to FinishEstimate("9h left")))
    }
    private val copies = copiesHere()
    private val opened = mutableListOf<String>()
    private val toTop = mutableIntStateOf(0)
    private var me by mutableStateOf<Me?>(Me("Ana Maria Lopez", "ana"))

    private var finds = 0
    private var imports = 0
    private var more = 0
    private var asks = 0
    private var stats = 0
    private var goals = 0
    private val people = mutableListOf<String>()
    private val trophies = mutableListOf<String>()
    private lateinit var friends: FriendStore
    private lateinit var start: GettingStarted
    private lateinit var home: HomeCards
    private lateinit var almost: AlmostThere

    private fun show() {
        val shelf = ShelfModel(service, copies, ME)
        val notes = Notes()
        val actions = BookActions(service, shelf, notes) { "2026-12-29" }
        val adding = Adding(service, shelf, actions)
        val next = NextReadModel(service, SuggestionParts(shelf, adding, Dismissals(service, notes), Tastes(service, notes), SeenSuggestions(copies, ME), notes, OpenVotes(service, adding, ME, notes)))
        friends = FriendStore(service, copies, ME, notes) { NOON }
        val clubs = ClubStore(service, copies, ME, notes) { NOON }
        start = GettingStarted(service, friends, clubs, copies, ME, notes)
        home = HomeCards(service, copies, ME, notes)
        val activity = ActivityStore(service, friends, copies, ME, notes) { NOON }
        almost = AlmostThere(service, copies, ME)
        CoroutineScope(Dispatchers.Main).launch { home.load() }
        CoroutineScope(Dispatchers.Main).launch { almost.load() }
        page.setContent {
            BookWormsTheme {
                CompositionLocalProvider(LocalPageRoom provides PaddingValues(horizontal = 20.dp)) {
                    HomeScreen(
                        shelf, me, home, actions, service::chapters, start, yearGoals(service, shelf, copies, notes), { finds++ }, { imports++ }, { stats++ }, { goals++ }, HomeFriends(activity, PeopleDoors({}, {}, { people += if (it) "find" else "all" }, { _, _ -> }, {}, { _, _ -> }, {}, LendingDoors({}, {}, {}, {}), { _, _ -> }, MessageDoors({}, {})), {}, LeagueStore(service, friends, ME, notes) { NOON }, {}) { NOON }, ClubsHere(clubs, shelf, ClubDoors({}, {}, {}, {}, {}, {}, {}, {}, {}, {}, {}, { _, _ -> }, {}, { _, _ -> }, {}, { _, _ -> }, {}, {}, {}, {}, {}, {}, {}, {}, { _, _ -> }) { Outcome.Saved }), CardClubs(service, ME), almost, trophies::add, toTop.intValue, { LocalDateTime.of(2026, 12, 29, 9, 0) },
                        next = { NextReadCard(next, SuggestionDoors(opened::add, {}, {}) {}, { more++ }, { asks++ }, it) }, open = opened::add,
                    )
                }
            }
        }
    }

    private fun appears(words: String) = page.waitUntil(5_000) { page.waitForIdle(); page.onAllNodes(hasText(words, substring = true)).fetchSemanticsNodes().isNotEmpty() }
    private fun until(what: () -> Boolean) = page.waitUntil(5_000) { page.waitForIdle(); what() }
    private fun heading(name: String) = page.onNode(isHeading() and hasText(name))
    private fun button(name: String) = page.onNode(hasClickAction() and hasText(name))
    private fun opens(words: String) = page.onNode(hasClickAction() and hasText(words))
    private fun cover(says: String) = page.onNode(hasClickAction() and hasContentDescription(says))
    private fun isGone(words: String) = page.onNodeWithText(words).assertDoesNotExist()
    private fun SemanticsNodeInteraction.place() = getUnclippedBoundsInRoot()

    private val shelf = listOf(
        row("Emma", percent = 63.0, author = "Jane Austen", updated = "2026-12-28T10:00:00Z").copy(lastActiveAt = "2026-12-20T10:00:00Z"),
        row("Piranesi", percent = 41.8, author = "Susanna Clarke", updated = "2026-12-01T10:00:00Z").copy(lastActiveAt = "2026-12-28T10:00:00Z"),
        row("Circe", "want_to_read"), row("Ulysses", "finished", 100.0),
    )

    @Test fun `it greets you by your first name`() {
        show()
        appears("Good morning, Ana.")
        heading("Good morning, Ana.").assertIsDisplayed()
        page.onNodeWithText("TUESDAY MORNING").assertIsDisplayed()
    }

    @Test fun `it greets you without a name until that's known`() {
        me = null
        show()
        heading("Good morning.").assertIsDisplayed()
    }

    @Test fun `the book you were last in leads, then what else you're reading, then what's next`() {
        service.books = shelf
        show()
        appears("160 pages left · Could finish tomorrow")
        val lead = opens("Piranesi").assert(hasText("CONTINUE READING") and hasText("Susanna Clarke") and hasText("41%")).place()
        val also = heading("Also reading").performScrollTo().place()
        val emma = opens("Emma").assert(hasText("Jane Austen") and hasText("63%") and hasText("9h left")).place()
        val next = heading("Up next").place()
        assertTrue(lead.bottom <= also.top && also.bottom <= emma.top && emma.bottom <= next.top)
        assertTrue(next.bottom <= cover("Circe by Ana Writer").place().top)
        page.onNode(hasText("Ulysses", substring = true) or hasContentDescription("Ulysses", substring = true)).assertDoesNotExist()
        page.everyTargetIsBigEnough()
    }

    @Test fun `a tap on any of them opens its page`() {
        service.books = shelf
        show()
        appears("Up next")
        opens("Piranesi").performClick()
        opens("Emma").performScrollTo().performClick()
        cover("Circe by Ana Writer").performScrollTo().performClick()
        assertEquals(listOf("book-Piranesi", "book-Emma", "book-Circe"), opened)
    }

    @Test fun `Log progress logs right there, and Home shows it`() {
        service.books = shelf.map { if (it.id == "Piranesi") it.copy(format = "physical", totalPages = 272) else it }
        show()
        appears("Log progress")
        button("Log progress").performClick()
        appears("Save")
        assertEquals(emptyList<String>(), opened)
        page.onNode(hasSetTextAction() and hasText("Page you're on")).performTextInput("136")
        button("Save").performClick()
        appears("50%")
    }

    @Test fun `one book has nothing beside it`() {
        service.books = listOf(row("Piranesi", percent = 41.8))
        show()
        appears("Piranesi")
        isGone("Also reading")
        isGone("Up next")
    }

    @Test fun `what's next stops at ten`() {
        service.books = List(12) { row("Book $it", "want_to_read", author = null) }
        show()
        appears("Up next")
        assertEquals(10, page.onAllNodes(hasClickAction() and hasContentDescription("Book", substring = true)).fetchSemanticsNodes().size)
    }

    @Test fun `only a cover with art has its title under it`() {
        service.books = listOf(row("Circe", "want_to_read", cover = "https://covers.example/circe.jpg"), row("Dune", "want_to_read"))
        show()
        appears("Up next")
        assertTrue(cover("Circe by Ana Writer").place().height > cover("Dune by Ana Writer").place().height + 10.dp)
    }

    @Test fun `nothing on the go says so, and leads to Search`() {
        service.books = listOf(row("Circe", "want_to_read"))
        show()
        appears("NOTHING ON THE GO")
        heading("Up next").assertIsDisplayed()
        page.onNodeWithText("Add a book").performClick()
        assertEquals(1, finds)
    }

    private fun pick(name: String, reason: String = "Because you loved Emma", shelf: String? = null) = Suggestion(
        name, null, FoundBook(name, authors = listOf("Ana Writer"), openLibraryId = name), reason, OutsideRating(4.16, 1204, "Open Library"), onShelf = shelf == "want_to_read", shelf = shelf,
    )
    private val picks = listOf(
        SuggestionRow("picked", "Picked for you", items = listOf(pick("Lantern"), pick("Circe", shelf = "want_to_read"))),
        SuggestionRow("friends", "Friends loved", items = listOf(pick("Lantern"), pick("Harbor"), pick("Salt"), pick("Tide"))),
    )

    private fun nobody() {
        service.friendIds = emptyList()
        service.clubs = emptyList()
    }

    /** In no club, which is said nothing about because the first steps were put away. */
    private fun noClub() {
        service.clubs = emptyList()
        val notes = Notes()
        GettingStarted(service, FriendStore(service, copies, ME, notes) { NOON }, ClubStore(service, copies, ME, notes) { NOON }, copies, ME, notes).hide()
    }

    @Test fun `a first day asks for a book, or for your library from elsewhere, and for a friend`() {
        nobody()
        show()
        appears("Getting started")
        page.onNodeWithText("Any format: paper, e-reader or audiobook.").assertIsDisplayed()
        isGone("NOTHING ON THE GO")
        isGone("Up next")
        cover("Add a book you're reading").performClick()
        button("Or bring your library from Goodreads, StoryGraph, Hardcover or Audible").performClick()
        cover("Add a friend").performClick()
        assertEquals(Triple(1, 1, listOf("find")), Triple(finds, imports, people.toList()))
        page.onNodeWithText("Friends see what you're reading and can cheer you on.").assertIsDisplayed()
        page.everyTargetIsBigEnough()
    }

    @Test fun `Getting started stays away once it's hidden, for this person`() {
        show()
        appears("Getting started")
        page.onNodeWithContentDescription("Hide getting started").performClick()
        appears("NOTHING ON THE GO")
        isGone("Getting started")
        runBlocking {
            assertEquals(true, GettingStarted(service, friends, ClubStore(service, copies, ME, Notes()), copies, ME, Notes()).known())
            assertEquals(false, GettingStarted(service, friends, ClubStore(service, copies, "someone else", Notes()), copies, "someone else", Notes()).known())
        }
    }

    @Test fun `with a book and a friend it's done`() {
        service.books = listOf(row("Circe", "want_to_read"))
        show()
        appears("NOTHING ON THE GO")
        until { friends.lists.value != null }
        isGone("Getting started")
    }

    @Test fun `what you did is ticked off, and asks nothing more`() {
        nobody()
        service.books = listOf(row("Circe", "want_to_read"))
        show()
        appears("Getting started")
        cover("Add a book you're reading").assertDoesNotExist()
        page.onNodeWithContentDescription("Add a book you're reading, done").assertExists()
        isGone("Any format: paper, e-reader or audiobook.")
        isGone("Or bring your library from Goodreads, StoryGraph, Hardcover or Audible")
        assertTrue(heading("Getting started").place().bottom < page.onNodeWithText("NOTHING ON THE GO").place().top)
        cover("Add a friend").performClick()
        assertEquals(listOf("find"), people)
    }

    @Test fun `with a friend and no book, only the book is asked for`() {
        show()
        appears("Getting started")
        cover("Add a friend").assertDoesNotExist()
        page.onNodeWithContentDescription("Add a friend, done").assertExists()
        cover("Add a book you're reading").assertExists()
        isGone("NOTHING ON THE GO")
    }

    @Test fun `somebody you asked counts, as soon as you did`() {
        nobody()
        service.clubs = tidewater
        service.books = shelf
        show()
        appears("Getting started")
        page.runOnIdle { CoroutineScope(Dispatchers.Main).launch { friends.add(service.somebody("tom")) } }
        until { page.onAllNodes(hasText("Getting started")).fetchSemanticsNodes().isEmpty() }
    }

    @Test fun `with a book on the go it stands under the book`() {
        nobody()
        service.books = shelf
        show()
        appears("Getting started")
        val card = heading("Getting started").performScrollTo().place()
        assertTrue(card.top > button("Log progress").place().bottom && card.bottom < heading("Also reading").place().top)
    }

    @Test @Config(qualifiers = "w600dp-h960dp-xhdpi")
    fun `from 600 wide it stands under the book too`() {
        nobody()
        service.books = shelf
        service.stats = someStats
        show()
        appears("Getting started")
        val card = heading("Getting started").performScrollTo().place()
        assertTrue(card.top > button("Log progress").place().bottom && card.bottom < heading("Also reading").place().top)
        page.everyTargetIsBigEnough()
    }

    @Test @Config(qualifiers = "w600dp-h960dp-xhdpi")
    fun `from 600 wide, with a book you want to read, it stands over nothing on the go`() {
        nobody()
        service.books = listOf(row("Circe", "want_to_read"))
        service.stats = someStats
        show()
        appears("Getting started")
        assertTrue(heading("Getting started").place().bottom < page.onNodeWithText("NOTHING ON THE GO").place().top)
    }

    @Test fun `in your own order it stands under the book as well, before what you put next`() {
        nobody()
        service.books = shelf
        service.home = HomeOrder.of(listOf("current", "next", "also"), emptyList())
        show()
        appears("Getting started")
        until { home.known.value }
        val card = heading("Getting started").performScrollTo().place()
        assertTrue(card.top > button("Log progress").place().bottom && card.bottom < heading("Up next").place().top)
    }

    @Test fun `with another card first it stands before that one`() {
        nobody()
        service.books = shelf
        service.home = HomeOrder.of(listOf("next", "current", "also"), emptyList())
        show()
        appears("Getting started")
        until { home.known.value }
        assertTrue(heading("Getting started").place().bottom < heading("Up next").place().top)
    }

    @Test fun `it waits until your friends are known`() {
        nobody()
        service.books = shelf
        val answer = CompletableDeferred<Unit>()
        service.before = { if (it == "friendships") answer.await() }
        show()
        appears("Piranesi")
        isGone("Getting started")
        answer.complete(Unit)
        appears("Getting started")
    }

    @Test fun `when nobody can say who your friends are it isn't guessed`() {
        nobody()
        service.before = { if (it == "friendships") throw BackendError(500, "", "") }
        show()
        appears("NOTHING ON THE GO")
        isGone("Getting started")
    }

    private fun logged() {
        nobody()
        service.invitation = Invitation(hasLogged = true, done = false)
        service.books = shelf
    }

    @Test fun `after your first log it asks you to bring a friend, and shares your page`() {
        logged()
        show()
        appears("Reading's better together")
        page.onNodeWithText("Bring a friend or your whole club along. They can log however they read: paper, e-reader or audiobook.").assertExists()
        isGone("Getting started")
        page.everyTargetIsBigEnough()
        button("Invite a friend").performScrollTo().performClick()
        val sent = shadowOf(page.activity).nextStartedActivity.getParcelableExtra(Intent.EXTRA_INTENT, Intent::class.java)
        assertEquals("Add me on Book Worms\nhttps://bookworms.live/people/ana", sent?.getStringExtra(Intent.EXTRA_TEXT))
        heading("Reading's better together").assertExists()
    }

    @Test fun `closed, it stays away on all your devices, and what's left to do comes in its place`() {
        logged()
        show()
        appears("Reading's better together")
        page.onNodeWithContentDescription("Hide invite card").performScrollTo().performClick()
        appears("Getting started")
        isGone("Reading's better together")
        until { service.invitation.done }
    }

    @Test fun `when closing didn't save it's back, and says so`() {
        logged()
        show()
        appears("Reading's better together")
        service.before = { if (it == "closeInvitation") throw BackendError(500, "", "") }
        page.onNodeWithContentDescription("Hide invite card").performScrollTo().performClick()
        appears("That didn't save")
        page.onNodeWithText("OK").performClick()
        heading("Reading's better together").assertExists()
    }

    @Test fun `an answer from before you closed it doesn't bring it back`() {
        logged()
        show()
        appears("Reading's better together")
        val answer = CompletableDeferred<Unit>()
        service.after = { if (it == "invitation") answer.await() }
        val asked = CoroutineScope(Dispatchers.Main).launch { start.load() }
        until { service.asked.count { it == "invitation" } == 2 }
        page.onNodeWithContentDescription("Hide invite card").performScrollTo().performClick()
        appears("Getting started")
        answer.complete(Unit)
        until { asked.isCompleted }
        isGone("Reading's better together")
    }

    @Test fun `with a friend nobody is asked to bring one`() {
        logged()
        service.clubs = tidewater
        service.friendIds = listOf("ana")
        show()
        appears("Up next")
        until { friends.lists.value != null }
        isGone("Reading's better together")
        isGone("Getting started")
    }

    @Test fun `without a username there's no page to share, so it isn't asked`() {
        logged()
        me = null
        show()
        appears("Getting started")
        isGone("Reading's better together")
    }

    @Test fun `when it can't be asked whether you logged, you aren't invited`() {
        logged()
        service.before = { if (it == "invitation") throw BackendError(500, "", "") }
        show()
        appears("Getting started")
        isGone("Reading's better together")
    }

    @Test fun `once there's nothing left to show, nothing is asked for it`() {
        runBlocking { copies.write(ME, "getting-started-hidden", Boolean.serializer(), true) }
        service.invitation = Invitation(hasLogged = true, done = true)
        nobody()
        service.books = shelf
        show()
        appears("Up next")
        until { "invitation" in service.asked && friends.lists.value != null }
        val before = service.asked.size
        runBlocking { start.load() }
        assertEquals(before, service.asked.size)
    }

    @Test fun `with nothing on the go three books to read next follow, before what's next`() {
        service.books = listOf(row("Circe", "want_to_read"))
        service.quickRows = picks
        show()
        appears("Find your next read")
        val card = heading("Find your next read").place()
        assertTrue(card.top >= page.onNodeWithText("NOTHING ON THE GO").place().bottom && card.bottom <= heading("Up next").performScrollTo().place().top)
        for (name in listOf("Lantern", "Harbor", "Salt")) opens(name).assert(hasText("Because you loved Emma") and hasText("4.2★ · 1,204 on Open Library"))
        isGone("Tide")
        page.everyTargetIsBigEnough()
        opens("Harbor").performScrollTo().performClick()
        page.waitUntil(5_000) { page.waitForIdle(); opened.isNotEmpty() }
        assertEquals(listOf("cat-Harbor"), opened)
        button("See more").performScrollTo().performClick()
        button("Let friends pick").performScrollTo().performClick()
        assertEquals(1 to 1, more to asks)
    }

    @Test fun `one you want to read leaves the three, and no other takes its place under your finger`() {
        service.quickRows = picks
        show()
        appears("Find your next read")
        cover("Want to read Lantern").performScrollTo().performClick()
        page.waitUntil(5_000) { page.waitForIdle(); page.onAllNodes(hasClickAction() and hasText("Lantern")).fetchSemanticsNodes().isEmpty() }
        isGone("Tide")
        opens("Harbor").assertExists()
        appears("Up next")
        cover("Lantern by Ana Writer").assertExists()
    }

    @Test fun `one that couldn't be added stays, and says so`() {
        service.quickRows = picks
        show()
        appears("Find your next read")
        service.before = { if (it.startsWith("addToCatalog")) throw BackendError(null, "", "") }
        cover("Want to read Lantern").performScrollTo().performClick()
        appears("Couldn't")
        page.onNodeWithText("OK").performClick()
        cover("Want to read Lantern").assertExists()
    }

    @Test fun `without suggestions, or with a book on the go, there's no such card`() {
        service.before = { if (it.startsWith("discover")) throw BackendError(500, "", "") }
        service.books = listOf(row("Circe", "want_to_read"))
        show()
        appears("Up next")
        isGone("Find your next read")
    }

    @Test fun `suggestions aren't asked for while you read`() {
        service.books = shelf
        service.quickRows = picks
        show()
        appears("Up next")
        isGone("Find your next read")
        assertEquals(emptyList<String>(), service.asked.filter { it.startsWith("discover") })
    }

    @Test @Config(qualifiers = "w600dp-h960dp-xhdpi")
    fun `from 600 wide they run under what's next`() {
        noClub()
        service.books = listOf(row("Circe", "want_to_read"))
        service.quickRows = picks
        show()
        appears("Find your next read")
        val nothing = page.onNodeWithText("NOTHING ON THE GO").place()
        val next = heading("Up next").place()
        assertTrue(next.left > nothing.right && heading("Find your next read").place().top > next.bottom)
        page.everyTargetIsBigEnough()
    }

    @Test fun `with large text the three still fit`() {
        RuntimeEnvironment.setFontScale(2f)
        service.quickRows = picks
        show()
        appears("Find your next read")
        val pill = cover("Want to read Harbor").performScrollTo().place()
        assertTrue((pill.top + pill.bottom) / 2 > opens("Harbor").place().bottom && pill.right - pill.left > 100.dp)
        page.everyTargetIsBigEnough()
    }

    @Test fun `without a connection the last copy stays, with a line that says so`() {
        runBlocking { ShelfModelTest.keep(copies, shelf) }
        service.before = { throw BackendError(null, "", "") }
        show()
        appears("These may be out of date. You're not connected.")
        opens("Piranesi").assertIsDisplayed()
    }

    @Test fun `a load that failed isn't an empty Home`() {
        service.before = { throw BackendError(500, "", "") }
        show()
        appears("Couldn't load your library.")
        isGone("NOTHING ON THE GO")
        service.before = {}
        service.books = shelf
        button("Try again").performClick()
        appears("CONTINUE READING")
    }

    @Test fun `while a first load takes long, a place for your book shows`() {
        service.before = { CompletableDeferred<Unit>().await() }
        show()
        page.waitUntil(5_000) { page.onAllNodes(hasContentDescription("Loading your books")).fetchSemanticsNodes().isNotEmpty() }
        isGone("NOTHING ON THE GO")
    }

    @Test @Config(qualifiers = "w600dp-h960dp-xhdpi")
    fun `from 600 wide your other books stand beside the one you're in`() {
        noClub()
        service.books = shelf
        show()
        appears("Also reading")
        val lead = opens("Piranesi").place()
        val also = heading("Also reading").place()
        assertTrue(also.left >= lead.right && also.top < lead.bottom)
        assertTrue(heading("Up next").performScrollTo().place().left < lead.right)
        page.everyTargetIsBigEnough()
    }

    @Test @Config(qualifiers = "w600dp-h960dp-xhdpi")
    fun `with only one other shelf, that one stands beside it`() {
        noClub()
        service.books = shelf.filter { it.id != "Emma" }
        show()
        appears("Up next")
        assertTrue(heading("Up next").place().left >= opens("Piranesi").place().right)
    }

    @Test fun `with large text everything still fits its card`() {
        RuntimeEnvironment.setFontScale(2f)
        service.books = shelf
        show()
        appears("Piranesi")
        val lead = opens("Piranesi").place()
        val log = button("Log progress").place()
        assertTrue(log.left >= lead.left && log.right <= lead.right && log.right - log.left > 300.dp)
        page.everyTargetIsBigEnough()
    }

    private fun week() = opens("This week")
    private fun withStats() {
        service.stats = someStats.copy(estimates = service.stats.estimates)
        service.books = shelf
        show()
        appears("This week")
    }

    @Test fun `your week follows the book you're in, and opens your stats`() {
        withStats()
        val card = week().place()
        assertTrue(card.top >= opens("Piranesi").place().bottom && card.bottom <= heading("Also reading").place().top)
        week().performScrollTo().performClick()
        assertEquals(1 to emptyList<String>(), stats to opened)
        page.everyTargetIsBigEnough()
    }

    @Test fun `the week is one button that says all that's on it`() {
        withStats()
        val card = page.runOnIdle { page.activity.heard() }.all.filter { it.clickable }.map { button -> button.all.flatMap { listOfNotNull(it.text, it.description) } }.single { "This week" in it }
        for (words in listOf("55 pages · 1h 5m listened", "See all stats", "5-day streak. Nice.", "Wednesday: 40 pages", "Tuesday: 35 pages · 1h 5m listened")) {
            assertTrue("$words in $card", words in card)
        }
        assertTrue(card.none { "in 2026" in it })
    }

    private val today = hasContentDescription("Today: 67 of 30 pages, done. This week: 4 of 5 days. Streak: 5 of 7 days")

    @Test fun `under the greeting stands what today comes to`() {
        withStats()
        val row = page.onNode(today)
        row.assertIsDisplayed()
        page.onNodeWithText("67 of 30 pages today", useUnmergedTree = true).assertIsDisplayed()
        assertTrue(row.place().top >= heading("Good morning, Ana.").place().bottom && row.place().bottom <= opens("Piranesi").place().top)
    }

    @Test fun `yesterday's pages aren't told as today's`() {
        service.stats = someStats.copy(today = "2026-12-28")
        show()
        appears("This week")
        page.onNode(today).assertDoesNotExist()
        page.onNodeWithText("pages today", substring = true, useUnmergedTree = true).assertDoesNotExist()
    }

    @Test fun `without rings nothing is said of today`() {
        service.stats = someStats.copy(rings = emptyList())
        show()
        appears("This week")
        page.onNodeWithText("today", substring = true, useUnmergedTree = true).assertDoesNotExist()
    }

    @Test fun `the goal under the week is a button of its own`() {
        withStats()
        opens("23 of 24 books in 2026").assert(hasText("1 to go, 2 days left.") and hasText("See your goals")).performScrollTo().performClick()
        assertEquals(1 to 0, goals to stats)
    }

    @Test fun `without a goal there's a way to set one`() {
        service.stats = someStats.copy(yearGoal = null)
        service.books = shelf
        show()
        appears("This week")
        button("Set a goal").performScrollTo().performClick()
        assertEquals(1, goals)
        page.onNodeWithText("in 2026", substring = true).assertDoesNotExist()
        page.everyTargetIsBigEnough()
    }

    @Test fun `next year's goal is one of your goals too`() {
        service.stats = someStats.copy(yearGoal = null, upcomingGoal = UpcomingGoal(2027, GoalChoice("books", 30)))
        show()
        appears("See your goals")
        isGone("Set a goal")
    }

    @Test @Config(qualifiers = "w600dp-h960dp-xhdpi")
    fun `beside the book the goal has an arrow`() {
        withStats()
        opens("23 of 24 books in 2026").performClick()
        assertEquals(1, goals)
        isGone("See your goals")
    }

    @Test fun `a week read without a page count or a length isn't told as nothing`() {
        service.stats = someStats.copy(thisWeek = ReadingStats.Totals(), lastSevenDays = someStats.lastSevenDays.map { it.copy(pages = 0, seconds = 0, listenedPages = 0, percent = 4.0) })
        show()
        appears("This week")
        week().assert(!hasText("Nothing logged"))
        week().assert(hasText("5-day streak. Nice."))
    }

    @Test fun `a week from last time says so, also when your books came`() {
        runBlocking { copies.write(ME, "stats", ReadingStats.serializer(), someStats) }
        service.before = { if (it.startsWith("stats")) throw BackendError(503, "", "") }
        show()
        appears("This week")
        appears("These may be out of date. Couldn't load your stats.")
    }

    @Test fun `what an older version kept has no week to show`() {
        service.books = shelf
        show()
        appears("160 pages left")
        isGone("This week")
    }

    @Test fun `the week shows with nothing on the go too`() {
        service.stats = someStats
        service.books = listOf(row("Circe", "want_to_read"))
        show()
        appears("This week")
        assertTrue(week().performScrollTo().place().bottom <= heading("Up next").place().top)
    }

    @Test @Config(qualifiers = "w600dp-h960dp-xhdpi")
    fun `from 600 wide the week stands beside the book, as high as it, and your other books go under both`() {
        withStats()
        val lead = opens("Piranesi").place()
        val card = week().place()
        assertTrue(card.left >= lead.right)
        assertEquals(lead.top.value, card.top.value, 0.6f)
        assertEquals(lead.bottom.value, opens("23 of 24 books in 2026").place().bottom.value, 0.6f)
        val also = heading("Also reading").place()
        assertTrue(also.top >= card.bottom && also.left < lead.right)
        page.everyTargetIsBigEnough()
    }

    /** 24 of 25 books, the closest of three. */
    private fun close() {
        service.boards = mapOf(ME to stamps().map { if (it.key == "bookworm") it.copy(value = 24.0, levels = listOf(1, 2)) else it })
    }
    private fun closest() = opens("Almost there: Bookworm, Level 3")

    @Test fun `what you're closest to earning stands under the goal, and leads to it`() {
        close()
        withStats()
        appears("Almost there")
        closest().assert(hasText("Finish 25 books · 24 of 25"))
        assertTrue(closest().performScrollTo().place().top >= opens("23 of 24 books in 2026").place().bottom)
        assertTrue(closest().place().bottom <= heading("Also reading").place().top)
        page.everyTargetIsBigEnough()
        closest().performClick()
        assertEquals(Triple(listOf("bookworm"), 0, 0), Triple(trophies, stats, goals))
    }

    @Test fun `with nothing close there's nothing of it`() {
        service.boards = mapOf(ME to stamps().filter { it.key == "duelist" })
        withStats()
        until { service.asked.any { it == "trophies $ME" } }
        assertTrue(page.onAllNodes(hasText("Almost there", substring = true)).fetchSemanticsNodes().isEmpty())
    }

    @Test fun `without your numbers it stands on a card of its own`() {
        close()
        service.books = shelf
        show()
        appears("Almost there")
        isGone("This week")
        assertTrue(closest().performScrollTo().place().bottom <= heading("Also reading").place().top)
        page.everyTargetIsBigEnough()
        closest().performClick()
        assertEquals(listOf("bookworm"), trophies)
    }

    @Test @Config(qualifiers = "w600dp-h960dp-xhdpi")
    fun `beside the book too, whether your numbers are there or not`() {
        close()
        withStats()
        appears("Almost there")
        val row = closest().place()
        assertTrue(row.left >= opens("Piranesi").place().right)
        assertTrue(row.bottom <= heading("Also reading").place().top)
    }

    @Test @Config(qualifiers = "w600dp-h960dp-xhdpi")
    fun `and with two to a row it's there without your numbers`() {
        close()
        service.books = shelf
        show()
        appears("Almost there")
        closest().performScrollTo().assertIsDisplayed()
    }

    @Test fun `it goes with your week when that's switched off`() {
        close()
        placed(without = listOf("week"))
        show()
        ordered()
        until { almost.now.value != null }
        assertTrue(page.onAllNodes(hasText("Almost there", substring = true)).fetchSemanticsNodes().isEmpty())
    }

    @Test fun `with large text the week's words go under each other`() {
        RuntimeEnvironment.setFontScale(2f)
        withStats()
        val card = week().performScrollTo().place()
        assertTrue(card.right - card.left <= 372.dp)
        page.everyTargetIsBigEnough()
    }

    @Test fun `a tap on the open tab goes back to the top`() {
        service.books = List(12) { row("Book $it", percent = 10.0, updated = "2026-12-01T10:00:${10 + it}Z") }
        show()
        appears("Also reading")
        opens("Book 0").performScrollTo()
        heading("Good morning, Ana.").assertIsNotDisplayed()
        toTop.intValue++
        page.waitForIdle()
        heading("Good morning, Ana.").assertIsDisplayed()
    }

    private fun placed(vararg cards: String, without: List<String> = emptyList()) {
        service.home = HomeOrder.of(cards.toList(), without)
        service.stats = someStats.copy(estimates = service.stats.estimates)
        service.books = shelf
    }
    private fun ordered() = until { home.known.value }

    @Test fun `the cards stand in your order`() {
        placed("next", "week", "also", "current")
        show()
        ordered()
        appears("Up next")
        val tops = listOf(heading("Up next"), week(), heading("Also reading"), opens("Piranesi")).map { it.place().top }
        assertEquals(tops.sorted(), tops)
        assertTrue(tops.first() > heading("Good morning, Ana.").place().bottom)
        page.everyTargetIsBigEnough()
    }

    @Test fun `one that's switched off is away, and without Continue reading all you're reading is on one list`() {
        placed(without = listOf("current", "week"))
        show()
        ordered()
        appears("Reading")
        isGone("Also reading")
        isGone("This week")
        isGone("CONTINUE READING")
        heading("Reading").assertExists()
        opens("Piranesi").assertExists()
        opens("Emma").assertExists()
    }

    @Test fun `with none switched on there's still your greeting and the way back`() {
        placed(without = listOf("current", "week", "also", "next"))
        show()
        ordered()
        appears("Arrange Home")
        heading("Good morning, Ana.").assertIsDisplayed()
        for (words in listOf("Piranesi", "Emma", "Up next", "This week", "Reading")) isGone(words)
        button("Arrange Home").performClick()
        appears("Back to the usual Home")
    }

    @Test fun `Arrange Home is at the foot, and what's saved there shows`() {
        placed()
        show()
        ordered()
        appears("Arrange Home")
        assertTrue(button("Arrange Home").place().top >= heading("Up next").place().bottom)
        button("Arrange Home").performScrollTo().performClick()
        appears("Back to the usual Home")
        page.onNode(isToggleable() and hasContentDescription("Show This week")).performClick()
        button("Save").performClick()
        page.waitUntil(5_000) { page.waitForIdle(); page.onAllNodes(hasText("Back to the usual Home")).fetchSemanticsNodes().isEmpty() }
        isGone("This week")
        assertEquals("saveHomeOrder |week", service.asked.last { it.startsWith("save") })
    }

    @Test fun `Arrange Home waits until your order is known`() {
        service.before = { if (it == "homeOrder") throw BackendError(null, "offline", "") }
        service.books = shelf
        show()
        appears("Up next")
        isGone("Arrange Home")
    }

    @Test fun `an empty library still starts with your first book`() {
        placed("next", "week", "also", "current")
        service.books = emptyList()
        service.quickRows = picks
        show()
        ordered()
        appears("Getting started")
        appears("Find your next read")
        assertTrue(page.onNodeWithText("Getting started").place().bottom <= week().place().top)
        assertTrue(week().place().bottom <= heading("Find your next read").place().top)
        isGone("NOTHING ON THE GO")
    }

    @Test fun `with nothing on the go what's said about it is where the book would be`() {
        placed("next", "current")
        service.books = listOf(row("Circe", "want_to_read"))
        service.quickRows = picks
        show()
        ordered()
        appears("Find your next read")
        val nothing = page.onNodeWithText("NOTHING ON THE GO").place()
        assertTrue(heading("Up next").place().bottom <= nothing.top && nothing.bottom <= heading("Find your next read").place().top)
    }

    @Test fun `and it's away with Continue reading switched off`() {
        placed(without = listOf("current"))
        service.books = listOf(row("Circe", "want_to_read"))
        service.quickRows = picks
        show()
        ordered()
        appears("Up next")
        isGone("NOTHING ON THE GO")
        isGone("Find your next read")
    }

    @Test @Config(qualifiers = "w600dp-h960dp-xhdpi")
    fun `from 600 wide your own order stands two to a row, and what's next on its own`() {
        noClub()
        placed("also", "week", "next", "current")
        show()
        ordered()
        appears("Also reading")
        val also = heading("Also reading").place()
        val week = week().place()
        val next = heading("Up next").place()
        val book = opens("Piranesi").place()
        assertTrue(week.left >= opens("Emma").place().right && week.top < opens("Emma").place().bottom)
        assertTrue(next.top >= week.bottom && next.left == also.left)
        assertTrue(book.top >= cover("Circe by Ana Writer").place().bottom && book.left == also.left)
        page.everyTargetIsBigEnough()
    }

    @Test @Config(qualifiers = "w600dp-h960dp-xhdpi")
    fun `the week beside your book is as tall as it is, whichever comes first`() {
        placed("week", "current", "also", "next")
        show()
        ordered()
        appears("Also reading")
        val week = week().place()
        val book = opens("Piranesi").place()
        assertTrue(book.left >= week.right)
        assertEquals(book.bottom - book.top, opens("23 of 24 books in 2026").place().bottom - week.top)
    }

    @Test @Config(qualifiers = "w600dp-h960dp-xhdpi")
    fun `the league switched off doesn't change how Home looks`() {
        placed("league", "current", "friends", "week", "also", "clubs", "next", without = listOf("league", "clubs"))
        show()
        ordered()
        appears("Also reading")
        assertTrue(week().place().left >= opens("Piranesi").place().right)
        assertTrue("the width of the page", opens("Emma").place().right > week().place().left)
    }

    @Test @Config(qualifiers = "w600dp-h960dp-xhdpi")
    fun `two columns with nothing on the go`() {
        noClub()
        placed("week", "current", "next")
        service.books = listOf(row("Circe", "want_to_read"))
        service.quickRows = picks
        show()
        ordered()
        appears("Find your next read")
        val nothing = page.onNodeWithText("NOTHING ON THE GO").place()
        assertTrue(nothing.left > week().place().right && heading("Find your next read").place().left > week().place().right)
        page.everyTargetIsBigEnough()
    }
}
