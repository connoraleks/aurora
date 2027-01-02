package live.bookworms.app.shell

import android.os.Looper
import androidx.activity.ComponentActivity
import androidx.compose.runtime.key
import androidx.compose.runtime.remember
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.SemanticsActions
import androidx.compose.ui.semantics.SemanticsProperties
import androidx.compose.ui.semantics.getOrNull
import androidx.compose.ui.test.SemanticsMatcher
import androidx.compose.ui.test.assertCountEquals
import androidx.compose.ui.test.assertIsDisplayed
import androidx.compose.ui.test.assertIsNotSelected
import androidx.compose.ui.test.assertIsSelected
import androidx.compose.ui.test.getUnclippedBoundsInRoot
import androidx.compose.ui.test.hasAnyAncestor
import androidx.compose.ui.test.hasClickAction
import androidx.compose.ui.test.hasContentDescription
import androidx.compose.ui.test.hasScrollToNodeAction
import androidx.compose.ui.test.hasSetTextAction
import androidx.compose.ui.test.hasText
import androidx.compose.ui.test.hasTextExactly
import androidx.compose.ui.test.isDialog
import androidx.compose.ui.test.isHeading
import androidx.compose.ui.test.isSelectable
import androidx.compose.ui.test.isToggleable
import androidx.compose.ui.test.junit4.StateRestorationTester
import androidx.compose.ui.test.junit4.v2.createAndroidComposeRule
import androidx.compose.ui.test.onAllNodesWithContentDescription
import androidx.compose.ui.test.onAllNodesWithText
import androidx.compose.ui.test.onFirst
import androidx.compose.ui.test.onNodeWithContentDescription
import androidx.compose.ui.test.onNodeWithText
import androidx.compose.ui.test.onRoot
import androidx.compose.ui.test.performClick
import androidx.compose.ui.test.performScrollTo
import androidx.compose.ui.test.performScrollToNode
import androidx.compose.ui.test.performSemanticsAction
import androidx.compose.ui.test.performTextInput
import androidx.compose.ui.test.performTextReplacement
import androidx.compose.ui.unit.dp
import androidx.lifecycle.Lifecycle
import androidx.navigation3.runtime.NavKey
import java.time.Duration
import java.time.LocalDateTime
import kotlinx.coroutines.CompletableDeferred
import live.bookworms.app.clubs.SHOWN
import live.bookworms.app.clubs.withClubs
import live.bookworms.app.clubs.withGoal
import live.bookworms.app.clubs.withLibrary
import live.bookworms.app.clubs.withReports
import live.bookworms.app.clubs.withTalk
import live.bookworms.app.clubs.withVote
import live.bookworms.app.data.BackendError
import live.bookworms.app.data.BookDetails
import live.bookworms.app.data.BookRow
import live.bookworms.app.data.ClubCareBackend
import live.bookworms.app.data.ComicPage
import live.bookworms.app.data.FakeBackend
import live.bookworms.app.data.FoundComics
import live.bookworms.app.data.ImportCheck
import live.bookworms.app.data.Imports
import live.bookworms.app.data.InvitePreview
import live.bookworms.app.data.ME
import live.bookworms.app.data.Me
import live.bookworms.app.data.Reply
import live.bookworms.app.data.Session
import live.bookworms.app.data.THIS_YEAR
import live.bookworms.app.data.copiesHere
import live.bookworms.app.design.BookWormsTheme
import live.bookworms.app.design.everyTargetIsBigEnough
import live.bookworms.app.friends.NumbersReader
import live.bookworms.app.friends.anaShows
import live.bookworms.app.friends.before
import live.bookworms.app.friends.withActivity
import live.bookworms.app.friends.withBuddies
import live.bookworms.app.friends.withLeague
import live.bookworms.app.friends.withPeople
import live.bookworms.app.library.Layout
import live.bookworms.app.library.row
import live.bookworms.app.social.SocialPart
import live.bookworms.app.stats.someStats
import live.bookworms.rules.ClubRole
import live.bookworms.rules.ClubShowing
import live.bookworms.rules.ClubStage
import live.bookworms.rules.ComicIssue
import live.bookworms.rules.ComicSeries
import live.bookworms.rules.FoundBook
import live.bookworms.rules.NumbersChart
import live.bookworms.rules.NumbersGroup
import live.bookworms.rules.PickVotes
import live.bookworms.rules.QuickRead
import live.bookworms.rules.ReaderNumbers
import live.bookworms.rules.Suggestion
import live.bookworms.rules.SuggestionRow
import live.bookworms.rules.Trophy
import live.bookworms.rules.Unlock
import live.bookworms.rules.VoteStatus
import live.bookworms.rules.WebLink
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
class MainScreenTest {
    @get:Rule val page = createAndroidComposeRule<ComponentActivity>()

    private val service = FakeBackend(Session.SignedIn(ME, "sam@example.com", true)).apply { me = Me("Sam Reed", "sam") }
    private val copies = copiesHere()
    private val places = Places()
    private var signedOut = 0

    private fun show() = page.setContent { BookWormsTheme { MainScreen(service, copies, Account(ME, "sam@example.com"), places, { LocalDateTime.of(2026, 12, 29, 19, 0) }) { signedOut++ } } }

    private val isTab = SemanticsMatcher.expectValue(SemanticsProperties.Role, Role.Tab)
    private fun tab(name: String) = page.onNode(isTab and (hasText(name) or hasContentDescription(name)))
    private fun heading(name: String) = page.onNode(isHeading() and hasText(name))
    private fun button(name: String) = page.onNode(hasClickAction() and hasText(name) and !isTab)
    private fun appears(words: String) = page.waitUntil(5_000) { page.waitForIdle(); page.onAllNodes(hasText(words) or hasContentDescription(words)).fetchSemanticsNodes().isNotEmpty() }

    @Test fun `every tab has its heading, and what belongs there`() {
        show()
        appears("Good evening, Sam.")
        appears("Getting started")
        for ((name, line) in listOf(
            "Social" to "Friends",
            "Search" to "Add another way",
        )) {
            tab(name).performClick().assertIsSelected()
            heading(name).assertIsDisplayed()
            page.onAllNodesWithText(line).onFirst().assertIsDisplayed()
        }
        // Your page is headed by you.
        tab("You").performClick().assertIsSelected()
        appears("@sam")
        heading("Sam Reed").assertIsDisplayed()
        tab("Library").performClick().assertIsSelected()
        heading("Library").assertIsDisplayed()
        tab("Home").assertIsNotSelected()
    }

    @Test fun `it says you're here`() {
        show()
        page.waitUntil(5_000) { page.waitForIdle(); "badges" in service.asked }
    }

    @Test fun `Social leads to all your people, and to somebody's own page, which goes everywhere once they're blocked`() {
        service.withPeople()
        show()
        tab("Social").performClick()
        appears("See all 2")
        button("See all 2").performClick()
        appears("Your friends")
        button("Ana Reyes").performClick()
        appears("Mostly sea stories.")
        assertEquals(PersonKey("ana_reads"), places.stack(Tab.Social).last())
        val ana = NumbersReader("ana", "Ana")
        places.stack(Tab.Home) += listOf(PersonKey("ana_reads"), NumbersKey(ana), NumbersBooksKey("all", NumbersChart.ALL, reader = ana), TheirStackKey("ana_reads"))
        page.onNodeWithContentDescription("More").performClick()
        button("Block").performClick()
        page.onNode(hasText("Block") and hasClickAction() and hasAnyAncestor(isDialog())).performClick()
        page.waitUntil(5_000) { page.waitForIdle(); places.stack(Tab.Social).last() == PeopleKey() }
        assertEquals(listOf<NavKey>(FirstPage(Tab.Home)), places.stack(Tab.Home).toList())
    }

    @Test fun `a review opens from Social with its replies, and your own name there leads to your tab`() {
        service.withActivity()
        service.replies = mapOf("r-ana" to listOf(Reply("a1", service.you, "Next on my list.", before(5))))
        service.me = Me(service.you.displayName, service.you.username)
        show()
        tab("Social").performClick()
        page.onAllNodes(hasScrollToNodeAction()).onFirst().performScrollToNode(hasText("I read it twice."))
        // It can stand under the tabs, where a finger would have to scroll first.
        button("1 reply").performSemanticsAction(SemanticsActions.OnClick)
        appears("Replies")
        assertEquals(ReviewKey("r-ana"), places.stack(Tab.Social).last())
        page.onNodeWithContentDescription("Sam Rivers' page").performClick()
        tab("You").assertIsSelected()
    }

    @Test fun `a cheer on Home leads to it among what your friends do, and Back to Home`() {
        service.withActivity()
        show()
        page.waitUntil(5_000) { page.waitForIdle(); page.onAllNodes(hasClickAction() and hasText("Leo cheered your progress in Emma", substring = true)).fetchSemanticsNodes().isNotEmpty() }
        page.onNode(hasClickAction() and hasText("Leo cheered your progress in Emma", substring = true)).performClick()
        tab("Social").assertIsSelected()
        appears("🔥 · at 40%")
        page.onNodeWithText("🔥 · at 40%").assertIsDisplayed()
        page.waitUntil(5_000) { page.waitForIdle(); !places.cheering }
        back()
        tab("Home").assertIsSelected()
    }

    @Test fun `somebody's page asks for your own books when it's the first page after Android closed the app`() {
        service.withPeople()
        places.select(Tab.Social)
        places.open(PersonKey("ana_reads"))
        show()
        appears("Mostly sea stories.")
        page.waitUntil(5_000) { page.waitForIdle(); "library" in service.asked }
    }

    @Test fun `on a first day Home leads to Search, to your old library, and to books to read next`() {
        service.quickRows = listOf(SuggestionRow("picked", "Picked for you", items = listOf(Suggestion("Lantern", null, FoundBook("Lantern", openLibraryId = "Lantern")))))
        show()
        appears("Find your next read")
        page.onNodeWithContentDescription("Add a book you're reading").performClick()
        tab("Search").assertIsSelected()
        for ((name, page) in listOf("Or bring your library from Goodreads, StoryGraph, Hardcover or Audible" to "Import books", "Let friends pick" to PickVotes.TITLE)) {
            tab("Home").performClick()
            appears(name)
            button(name).performScrollTo().performClick()
            appears(page)
            tab("Home").performClick()
        }
        appears("See more")
        button("See more").performScrollTo().performClick()
        tab("Library").assertIsSelected()
        assertTrue(places.discovering)
    }

    /** What TalkBack makes "Home, tab, 1 of 4, selected" of. */
    @Test fun `people are invited from a club's page, and that ends when you aren't in it anymore`() {
        service.withClubs()
        show()
        page.runOnIdle { places.open(ClubKey("tide")) }
        appears("Members")
        tab("Members").performSemanticsAction(SemanticsActions.OnClick)
        appears("4 members")
        button("Invite").performSemanticsAction(SemanticsActions.OnClick)
        appears("Priya Nair")
        page.onNodeWithContentDescription("Close").performClick()
        page.waitUntil(5_000) { page.waitForIdle(); page.onAllNodesWithText("Priya Nair").fetchSemanticsNodes().isEmpty() }
        button("Invite").performSemanticsAction(SemanticsActions.OnClick)
        appears("Priya Nair")
        service.clubs = service.clubs.filter { it.id != "tide" }
        service.before = { if (it.startsWith("inviteToClub")) throw BackendError(403, ClubCareBackend.NOT_YOURS, "only club admins can invite people") }
        page.onNodeWithContentDescription("Invite Priya Nair").performSemanticsAction(SemanticsActions.OnClick)
        appears("You're not in Tidewater anymore.")
        page.onAllNodesWithText("Create invite link").assertCountEquals(0)
    }

    @Test fun `a club's room is decorated from its page and its settings, and that ends when you aren't in it anymore`() {
        service.withClubs()
        show()
        page.runOnIdle { places.open(ClubKey("tide")) }
        appears("Shelf")
        tab("Shelf").performSemanticsAction(SemanticsActions.OnClick)
        appears("Club card")
        page.onNodeWithContentDescription("Decorate the club room").performSemanticsAction(SemanticsActions.OnClick)
        appears("2 of 2 set out")
        page.onNodeWithContentDescription("Cancel").performClick()
        page.waitUntil(5_000) { page.waitForIdle(); page.onAllNodesWithText("2 of 2 set out").fetchSemanticsNodes().isEmpty() }
        page.runOnIdle { places.open(ClubSettingsKey("tide")) }
        appears("Glass, 2 keepsakes")
        page.onNode(hasClickAction() and hasText("Club room")).performSemanticsAction(SemanticsActions.OnClick)
        appears("2 of 2 set out")
        button("Oak").performSemanticsAction(SemanticsActions.OnClick)
        service.clubs = service.clubs.filter { it.id != "tide" }
        service.clubPages = emptyMap()
        service.before = { if (it.startsWith("saveClubRoom")) throw BackendError(403, ClubCareBackend.NOT_YOURS, "no") }
        // The page under it has one too.
        page.onNode(hasClickAction() and hasText("Save") and hasAnyAncestor(isDialog())).performSemanticsAction(SemanticsActions.OnClick)
        appears("You're not in Tidewater anymore.")
        page.onAllNodesWithText("2 of 2 set out").assertCountEquals(0)
    }

    @Test fun `a club's card opens from its page, and goes with the club`() {
        service.withClubs()
        show()
        page.runOnIdle { places.open(ClubKey("tide")) }
        appears("Shelf")
        tab("Shelf").performSemanticsAction(SemanticsActions.OnClick)
        appears("Club card")
        button("Club card").performSemanticsAction(SemanticsActions.OnClick)
        appears("The picture has the club's name, what it has read, and books you have in common. It names nobody.")
        service.clubs = service.clubs.filter { it.id != "tide" }
        service.clubPages = emptyMap()
        for (state in listOf(Lifecycle.State.STARTED, Lifecycle.State.RESUMED)) page.activityRule.scenario.moveToState(state)
        appears("You're not in Tidewater anymore.")
        page.onAllNodesWithContentDescription("Close").assertCountEquals(0)
    }

    @Test fun `a club's next book is chosen from its Books page, and that ends when you aren't in it anymore`() {
        service.withClubs()
        show()
        page.runOnIdle { places.open(ClubBooksKey("tide")) }
        appears("Add a book")
        button("Add a book").performSemanticsAction(SemanticsActions.OnClick)
        appears("Choose the club's book")
        page.onNodeWithContentDescription("Cancel").performClick()
        page.waitUntil(5_000) { page.waitForIdle(); page.onAllNodesWithText("Choose the club's book").fetchSemanticsNodes().isEmpty() }
        button("Add a book").performSemanticsAction(SemanticsActions.OnClick)
        appears("Can't find it? Add it by hand")
        button("Can't find it? Add it by hand").performSemanticsAction(SemanticsActions.OnClick)
        appears("Use this book")
        page.onNode(hasSetTextAction() and hasText("Title")).performTextInput("Our zine")
        button("Use this book").performSemanticsAction(SemanticsActions.OnClick)
        appears("Choose for the club")
        service.clubs = service.clubs.filter { it.id != "tide" }
        service.clubPages = emptyMap()
        service.before = { if (it.startsWith("chooseClubBook")) throw BackendError(403, ClubCareBackend.NOT_YOURS, "no") }
        button("Choose for the club").performSemanticsAction(SemanticsActions.OnClick)
        appears("You're not in Tidewater anymore.")
        page.onAllNodesWithText("Choose the club's book").assertCountEquals(0)
        assertEquals(listOf<NavKey>(FirstPage(Tab.Home)), places.stack(Tab.Home).toList())
    }

    @Test fun `a club's vote opens from its page, and the wishlists from there`() {
        service.withVote(VoteStatus.Nominating)
        show()
        page.runOnIdle { places.open(ClubKey("tide")) }
        appears("Nominations open")
        button("Vote").performSemanticsAction(SemanticsActions.OnClick)
        appears("Pick the next book")
        assertEquals(VoteKey("tide"), places.stack(Tab.Home).last())
        appears("Bring your wishlist, and its books show here")
        button("Bring your wishlist, and its books show here").performSemanticsAction(SemanticsActions.OnClick)
        appears("February pick: see nominations")
        button("February pick: see nominations").performSemanticsAction(SemanticsActions.OnClick)
        appears("Pick the next book")
    }

    @Test fun `a link to your clubs' goals leads to one of them`() {
        service.withGoal()
        show()
        page.runOnIdle { places.follow(WebLink.Goals) }
        appears("Pick a club to see its goal.")
        button("Tidewater").performSemanticsAction(SemanticsActions.OnClick)
        appears("Who's adding to it")
        assertEquals(ClubGoalKey("tide"), places.stack(Tab.Social).last())
        page.runOnIdle { places.follow(WebLink.ClubGoal("quiet", 2027)) }
        appears("No goal yet")
        assertTrue("it was asked for that year", "clubGoal quiet 2027" in service.asked)
    }

    @Test fun `in no club that link leads to your own goal too`() {
        service.withGoal().clubs = emptyList()
        show()
        page.runOnIdle { places.follow(WebLink.Goals) }
        appears("Set my goal")
        button("Set my goal").performSemanticsAction(SemanticsActions.OnClick)
        page.waitForIdle()
        assertEquals(GoalsKey, places.stack(Tab.Social).last())
        page.runOnIdle { places.back() }
        appears("Start or join a club")
        button("Start or join a club").performSemanticsAction(SemanticsActions.OnClick)
        page.waitForIdle()
        assertEquals(1, places.stack(Tab.Social).size)
    }

    @Test fun `an invite shows its books, each on its page and back, and leads to the vote`() {
        service.withVote(VoteStatus.Voting)
        service.invites = mapOf("ABCDE23456" to InvitePreview("tide", "Tidewater", 4, ClubRole.Member, showing = ClubShowing(ClubStage.Voting, "February pick", 3, SHOWN)))
        val phone = StateRestorationTester(page)
        phone.setContent { BookWormsTheme { MainScreen(service, copies, Account(ME, "sam@example.com"), places, { LocalDateTime.of(2026, 12, 29, 19, 0) }) { signedOut++ } } }
        page.runOnIdle { places.follow(WebLink.Join("ABCDE23456")) }
        appears("Vote on our next book")
        button("The Salt Road").performSemanticsAction(SemanticsActions.OnClick)
        page.waitForIdle()
        assertEquals(BookKey("salt"), places.stack(Tab.Social).last())
        page.onAllNodesWithText("Vote on our next book").assertCountEquals(0)
        phone.emulateSavedInstanceStateRestore()
        page.onAllNodesWithText("Vote on our next book").assertCountEquals(0)
        page.runOnIdle { places.back() }
        appears("Vote on our next book")
        button("Go to the vote").performSemanticsAction(SemanticsActions.OnClick)
        appears("Pick the next book")
        assertEquals(listOf(ClubKey("tide"), VoteKey("tide")), places.stack(Tab.Social).drop(1))
    }

    @Test fun `a club's library opens from its page, a book of it in a sheet and then its page`() {
        service.withLibrary()
        show()
        page.runOnIdle { places.open(ClubKey("tide")) }
        appears("Shelf")
        tab("Shelf").performSemanticsAction(SemanticsActions.OnClick)
        appears("3 free books")
        button("Club library").performSemanticsAction(SemanticsActions.OnClick)
        appears("The club never sees which books you have.")
        assertEquals(LibraryKey("tide"), places.stack(Tab.Home).last())
        page.onNodeWithContentDescription("The Secret Garden, Frances Hodgson Burnett, Read").performSemanticsAction(SemanticsActions.OnClick)
        appears("You added it Dec 22")
        button("The Secret Garden").performSemanticsAction(SemanticsActions.OnClick)
        page.waitForIdle()
        assertEquals(BookKey("b-garden"), places.stack(Tab.Home).last())
        page.runOnIdle { places.back() }
        appears("You added it Dec 22")
        page.runOnIdle { places.leaveClub("tide") }
        page.onAllNodesWithText("You added it Dec 22").assertCountEquals(0)
    }

    @Test fun `leaving a club closes everything of it, and says so`() {
        service.withClubs()
        show()
        page.runOnIdle { places.open(ClubKey("quiet")) }
        appears("Club settings")
        page.onNodeWithContentDescription("Club settings").performClick()
        appears("Leave Quiet Pages…")
        button("Leave Quiet Pages…").performSemanticsAction(SemanticsActions.OnClick)
        page.onNode(hasText("Leave the club") and hasClickAction() and hasAnyAncestor(isDialog())).performClick()
        appears("You left Quiet Pages.")
        assertEquals(listOf<NavKey>(FirstPage(Tab.Home)), places.stack(Tab.Home).toList())
    }

    @Test fun `a discussion opened from somewhere else closes with the club, and says so`() {
        service.withTalk()
        show()
        page.runOnIdle { places.open(DiscussionKey("tide", "cb-salt")) }
        appears("What did you think?")
        service.clubs = service.clubs.filter { it.id != "tide" }
        page.runOnIdle { places.open(ClubBooksKey("quiet")) }
        page.runOnIdle { places.back() }
        appears("You're not in Tidewater anymore.")
        assertEquals(listOf<NavKey>(FirstPage(Tab.Home)), places.stack(Tab.Home).toList())
    }

    @Test fun `what was reported in a club opens from its settings, and goes with the club`() {
        service.withClubs().withReports()
        show()
        page.runOnIdle { places.open(ClubSettingsKey("tide")) }
        appears("4 open")
        button("Reports").performSemanticsAction(SemanticsActions.OnClick)
        appears("Ana Reyes reported a comment · Dec 30")
        service.clubs = service.clubs.filter { it.id != "tide" }
        service.clubPages = emptyMap()
        page.runOnIdle { places.open(ClubKey("tide")) }
        appears("You're not in Tidewater anymore.")
        assertEquals(listOf<NavKey>(FirstPage(Tab.Home)), places.stack(Tab.Home).toList())
    }

    @Test fun `the four are a list of tabs to TalkBack, in order`() {
        show()
        val group = page.onNode(SemanticsMatcher.keyIsDefined(SemanticsProperties.SelectableGroup)).fetchSemanticsNode()
        val tabs = group.children.filter { it.config.getOrNull(SemanticsProperties.Role) == Role.Tab }
        assertEquals(listOf("Home", "Library", "Social", "You"), tabs.map { it.config[SemanticsProperties.Text].joinToString { t -> t.text } })
        assertEquals(listOf(true, false, false, false), tabs.map { it.config[SemanticsProperties.Selected] })
    }

    @Test fun `Search finds Settings and your theme`() {
        show()
        tab("Search").performClick()
        page.onNode(hasSetTextAction()).performTextReplacement("password")
        appears("Settings")
        page.onNode(hasClickAction() and hasText("Settings")).performClick()
        appears("Who can see my reading")
        assertEquals(SettingsKey, places.stack(Tab.Search).last())
        page.runOnIdle { places.back() }
        appears("In Book Worms")
        page.onNode(hasSetTextAction()).performTextReplacement("dark mode")
        appears("Theme and colors")
        page.onNode(hasClickAction() and hasText("Theme and colors")).performClick()
        appears("Ready-made themes")
        assertEquals(1, places.stack(Tab.Search).size)
    }

    @Test fun `a phone has them along the foot, Search round at the end`() {
        show()
        val height = page.onRoot().getUnclippedBoundsInRoot().bottom
        val names = listOf("Home", "Library", "Social", "You", "Search")
        val places = names.map { tab(it).getUnclippedBoundsInRoot() }
        assertTrue(places.all { it.top > height - 120.dp && it.bottom <= height })
        assertEquals(places.map { it.left }.sorted(), places.map { it.left })
    }

    @Test @Config(qualifiers = "w600dp-h960dp-xhdpi")
    fun `from 600 wide they stand at the side`() {
        show()
        appears("Good evening, Sam.")
        val places = listOf("Home", "Library", "Social", "You", "Search").map { tab(it).getUnclippedBoundsInRoot() }
        assertTrue(places.all { it.right < 100.dp })
        assertEquals(places.map { it.top }.sorted(), places.map { it.top })
        assertTrue(heading("Good evening, Sam.").getUnclippedBoundsInRoot().left > places.maxOf { it.right })
    }

    @Test @Config(qualifiers = "w740dp-h360dp-land-xhdpi")
    fun `a phone on its side has room for all of them`() {
        show()
        val height = page.onRoot().getUnclippedBoundsInRoot().bottom
        for (name in listOf("Home", "Library", "Social", "You", "Search")) {
            val place = tab(name).getUnclippedBoundsInRoot()
            assertTrue("$name at ${place.top}", place.top >= 0.dp && place.bottom <= height)
        }
        page.everyTargetIsBigEnough()
    }

    @Test fun `Back goes to Home, and from there leaves the app`() {
        show()
        tab("Social").performClick()
        page.waitForIdle()
        page.runOnUiThread { page.activity.onBackPressedDispatcher.onBackPressed() }
        tab("Home").assertIsSelected()
        heading("Good evening, Sam.").assertIsDisplayed()
        page.runOnUiThread { assertTrue(!page.activity.onBackPressedDispatcher.hasEnabledCallbacks()) }
    }

    @Test fun `the Library keeps its place, and a tap on its open tab goes to the top`() {
        service.books = List(90) { row("Book $it", "want_to_read", author = null, updated = "2026-12-01T10:00:00Z") }
        show()
        tab("Library").performClick()
        appears("90 books")
        page.onNode(hasScrollToNodeAction()).performScrollToNode(hasContentDescription("Book 80"))
        tab("Home").performClick()
        tab("Library").performClick()
        page.waitForIdle()
        page.onNodeWithContentDescription("Book 80").assertIsDisplayed()
        assertEquals(1, service.asked.count { it == "library" })
        tab("Library").performClick()
        page.waitForIdle()
        heading("Library").assertIsDisplayed()
    }

    // A book's page

    private fun back() = page.runOnUiThread { page.activity.onBackPressedDispatcher.onBackPressed() }

    @Test fun `a duel is asked for on the league's page, or on a friend's with them picked`() {
        service.withLeague()
        places.select(Tab.Social)
        places.open(LeagueKey())
        show()
        appears("League and duels")
        appears("RUNNING")
        page.onNode(hasClickAction() and hasText("Challenge a friend")).performSemanticsAction(SemanticsActions.OnClick)
        appears("What decides it")
        page.onNode(hasClickAction() and hasContentDescription("Cancel")).performSemanticsAction(SemanticsActions.OnClick)
        page.waitUntil(5_000) { page.waitForIdle(); page.onAllNodes(hasText("What decides it")).fetchSemanticsNodes().isEmpty() }
        page.runOnIdle { places.open(PersonKey("leo_reads")) }
        appears("Challenge to a duel")
        page.onNode(hasClickAction() and hasContentDescription("Challenge to a duel")).performSemanticsAction(SemanticsActions.OnClick)
        appears("Friend: Leo Park")
    }

    @Test fun `a buddy read leads to its book, and a note from there is for who reads along`() {
        service.withBuddies()
        places.open(BuddyReadKey("b-salt"))
        show()
        appears("Where everyone is")
        val leave = hasClickAction() and hasText("Leave a note")
        page.onNode(leave).performSemanticsAction(SemanticsActions.OnClick)
        appears("Leave the note")
        page.onNode(isToggleable() and hasText("Ana Reyes")).assertExists()
        page.onAllNodes(isToggleable()).assertCountEquals(1)
        page.onNode(hasClickAction() and hasContentDescription("Cancel")).performSemanticsAction(SemanticsActions.OnClick)
        page.waitUntil(5_000) { page.waitForIdle(); page.onAllNodes(hasText("Leave the note")).fetchSemanticsNodes().isEmpty() }
        page.onNode(hasClickAction() and hasText("Leave this buddy read")).performSemanticsAction(SemanticsActions.OnClick)
        page.onNode(hasText("Leave") and hasAnyAncestor(isDialog())).performClick()
        page.waitUntil(5_000) { page.waitForIdle(); places.stack(Tab.Home).size == 1 }
    }

    private fun openPiranesi() {
        service.books = listOf(row("Piranesi", percent = 41.0, id = "c1"), row("Circe", "want_to_read", id = "c2"))
        service.book = BookRow("book-c1", "Piranesi")
        show()
        tab("Library").performClick()
        appears("2 books")
        page.onNodeWithContentDescription("Piranesi by Ana Writer, 41%").performClick()
        appears("More")
    }

    @Test fun `a cover opens the book's page over its tab, and Back goes back to the covers`() {
        openPiranesi()
        assertEquals(BookKey("book-c1"), places.stack(Tab.Library).last())
        tab("Library").assertIsSelected()
        page.onNode(hasClickAction() and hasContentDescription("Back")).performClick()
        appears("2 books")
        page.onNodeWithContentDescription("Piranesi by Ana Writer, 41%").performClick()
        appears("More")
        back()
        appears("2 books")
        tab("Library").assertIsSelected()
    }

    @Test fun `a page left open is there again when you come back to its tab`() {
        openPiranesi()
        tab("Home").performClick()
        heading("Good evening, Sam.").assertIsDisplayed()
        tab("Library").performClick()
        appears("I finished it")
        assertEquals("It was asked for once", 1, service.asked.count { it == "details book-c1" })
    }

    @Test fun `a book found in Search opens there, and its page can be left`() {
        service.found = { listOf(FoundBook("Emma", authors = listOf("Jane Austen"), openLibraryId = "OL1W")) }
        service.book = BookRow("cat-Emma", "Emma")
        show()
        tab("Search").performClick()
        page.onNode(hasSetTextAction()).performTextInput("emma")
        page.waitUntil(5_000) { page.mainClock.advanceTimeBy(100); page.waitForIdle(); page.onAllNodes(hasText("Book · Jane Austen")).fetchSemanticsNodes().isNotEmpty() }
        page.onNode(hasClickAction() and hasText("Book · Jane Austen")).performClick()
        appears("Already read")
        assertEquals(BookKey("cat-Emma"), places.stack(Tab.Search).last())
        back()
        page.waitUntil(5_000) { page.waitForIdle(); page.onAllNodes(hasSetTextAction() and hasText("emma")).fetchSemanticsNodes().isNotEmpty() }
    }

    @Test fun `a comic's series opens its page, and an issue you name its sheet`() {
        val issue = ComicIssue("m12", "33", "Saga (2012)", "12", 12.0, "Saga (2012) #12", kind = "issue")
        service.foundComics = { FoundComics(listOf(ComicSeries("33", "Saga (2012)", kind = "issue")), listOf(issue)) }
        service.issues = listOf(ComicPage(listOf(issue, issue.copy(metronId = "m13", title = "Saga (2012) #13"))))
        show()
        tab("Search").performClick()
        page.onNode(hasSetTextAction()).performTextInput("saga 12")
        page.onNode(isSelectable() and hasText("Comics")).performClick()
        page.waitUntil(5_000) { page.mainClock.advanceTimeBy(100); page.waitForIdle(); page.onAllNodes(hasText("Saga (2012) #12")).fetchSemanticsNodes().isNotEmpty() }
        button("Saga (2012) #12").performClick()
        appears("Single issue")
        button("Add").performClick()
        page.waitUntil(5_000) { page.waitForIdle(); "addComic m12" in service.asked }
        page.waitUntil(5_000) { page.waitForIdle(); page.onAllNodes(hasText("Single issue")).fetchSemanticsNodes().isEmpty() }
        appears("Added to Reading now")
        page.onNode(hasClickAction() and hasTextExactly("Saga (2012)")).performClick()
        appears("Add the whole series")
        back()
        appears("saga 12")
    }

    @Test fun `a book you read quickly has its menu on Stats, and opens`() {
        val mine = row("Salt Road", "finished", 100.0)
        service.books = listOf(mine)
        service.stats = someStats
        service.quickest = listOf(QuickRead(mine.bookId, "Salt Road", null, 357, 4), QuickRead("elsewhere", "Hollow Pines", null, 40, 1))
        places.open(StatsKey)
        show()
        appears("More options for Salt Road")
        // It isn't on this phone.
        page.onNodeWithContentDescription("More options for Hollow Pines").assertDoesNotExist()
        // Clear of the tabs.
        heading("Every day").performScrollTo()
        button("Salt Road").performClick()
        assertEquals(BookKey(mine.bookId), places.stack(places.tab).last())
    }

    @Test fun `from Stats to your books in numbers, the books behind one, and one of them`() {
        val mine = row("Salt and Starlight", "finished", 100.0).let { it.copy(book = it.book.copy(id = "00000000-0000-4000-8000-000000000105")) }
        service.books = listOf(mine)
        service.stats = someStats
        service.teaser = THIS_YEAR.teaser
        places.open(StatsKey)
        show()
        appears("You read most in 2026")
        heading("Last 7 days").performScrollTo()
        button("See all").performClick()
        appears("PAGES IN THOSE BOOKS")
        button("BOOKS FINISHED").performClick()
        appears("Books finished in 2026")
        appears("More options for Salt and Starlight")
        // It isn't on this phone.
        page.onNodeWithContentDescription("More options for The Ninth Lantern").assertDoesNotExist()
        button("Salt and Starlight").performClick()
        assertEquals(listOf(StatsKey, NumbersKey(), NumbersBooksKey("2026", NumbersChart.ALL), BookKey(mine.bookId)), places.stack(places.tab).drop(1))
    }

    @Test fun `a link to your own page leads to the You tab, as soon as it's known to be yours`() {
        val late = CompletableDeferred<Unit>()
        service.before = { if (it == "me") late.await() }
        service.withPeople()
        show()
        page.runOnIdle { places.follow(WebLink.Person("sam")) }
        page.waitForIdle()
        assertEquals(Tab.Home, places.tab)
        late.complete(Unit)
        page.waitUntil(5_000) { page.waitForIdle(); places.tab == Tab.You }
        assertEquals(1, places.stack(Tab.Home).size)
        // And at once from then on.
        page.runOnIdle { places.follow(WebLink.Person("sam")) }
        page.waitUntil(5_000) { page.waitForIdle(); places.tab == Tab.You }
        page.runOnIdle { places.follow(WebLink.Person("ana_reads")) }
        page.waitForIdle()
        assertEquals(Tab.Home to PersonKey("ana_reads"), places.tab to places.stack(Tab.Home).last())
    }

    @Test fun `somebody's numbers and what they read now open from their page, and close to it`() {
        service.withPeople().anaShows()
        val ana = NumbersReader("ana", "Ana")
        places.open(PersonKey("ana_reads"))
        show()
        appears("1,204 books read")
        fun opens(says: String, page: OpenedPage, there: String) {
            this.page.onNodeWithContentDescription(says).performClick()
            appears(there)
            assertEquals(listOf(PersonKey("ana_reads"), page), places.stack(places.tab).drop(1))
            this.page.runOnUiThread { places.back() }
            appears("1,204 books read")
        }
        opens("1,204 books read", NumbersBooksKey("all", NumbersChart.ALL, reader = ana), "Salt and Starlight")
        opens("31 this year", NumbersBooksKey("2026", NumbersChart.ALL, reader = ana), "Books finished in 2026")
        opens("1 reading now", TheirStackKey("ana_reads", layout = Layout.List), "Reading now")
        page.onNode(hasScrollToNodeAction()).performScrollToNode(hasText("Ana's books in numbers"))
        button("Ana's books in numbers").performClick()
        appears("PAGES IN THOSE BOOKS")
        assertEquals(NumbersKey(ana), places.stack(places.tab).last())
        button("BOOKS FINISHED").performClick()
        appears("Books finished in 2026")
        assertEquals(NumbersBooksKey("2026", NumbersChart.ALL, reader = ana), places.stack(places.tab).last())
        assertTrue("hers, never yours", service.asked.filter { it.startsWith("numbers ") }.all { it.endsWith(" of ana") })
    }

    @Test fun `a book removed from the list behind a number leaves it, and the last one leaves nothing`() {
        val none = THIS_YEAR.numbers.ratings.unrated.copy(books = 0, ids = emptyList())
        val one = none.copy(books = 1, ids = listOf("00000000-0000-4000-8000-000000000105"))
        val left = { group: NumbersGroup -> mapOf<String?, ReaderNumbers>(null to THIS_YEAR.copy(numbers = THIS_YEAR.numbers.run { copy(ratings = ratings.copy(unrated = group)) })) }
        service.books = listOf(row("Salt and Starlight", "finished", 100.0).let { it.copy(book = it.book.copy(id = one.ids.single())) })
        service.numbers = left(one)
        service.before = { if (it.startsWith("removeCopy")) service.numbers = left(none) }
        places.open(NumbersBooksKey("2026", NumbersChart.RATING, "unrated"))
        show()
        appears("More options for Salt and Starlight")
        page.onNodeWithContentDescription("More options for Salt and Starlight").performClick()
        button("Remove from library").performClick()
        button("Remove").performClick()
        appears("Nothing here now")
    }

    private fun suggested(title: String, id: String? = null) = Suggestion(title, id, FoundBook(title, authors = listOf("Ana Writer"), openLibraryId = title), "Because")

    @Test fun `Discover in the Library, more like one of its books, and Undo above the tabs`() {
        service.rows = listOf(SuggestionRow("x", "New for you", items = listOf(suggested("Salt"))))
        service.alike = listOf(SuggestionRow("y", "More about the sea", items = listOf(suggested("Drift"))))
        show()
        tab("Library").performClick()
        button("Discover").performClick()
        appears("New for you")
        page.onNodeWithContentDescription("More options for Salt").performClick()
        button("More like this").performClick()
        appears("More about the sea")
        back()
        appears("New for you")
        page.onNodeWithContentDescription("More options for Salt").performClick()
        button("Not now").performClick()
        appears("Undo")
        page.waitUntil(5_000) { page.waitForIdle(); page.onAllNodes(hasText("New for you")).fetchSemanticsNodes().isEmpty() }
        button("Undo").performClick()
        appears("New for you")
    }

    @Test fun `a book's genres lead to Discover, and more like it stand at its foot`() {
        service.alike = listOf(SuggestionRow("y", "More about the sea", items = listOf(suggested("Drift"))))
        service.details = BookDetails(genres = listOf(BookDetails.Genre("fantasy", "Fantasy")))
        openPiranesi()
        appears("More like this")
        assertTrue("moreLike Piranesi" in service.asked)
        button("Fantasy").performScrollTo().performClick()
        appears("Tune your picks")
        page.onNodeWithContentDescription("Remove filter: Fantasy").assertIsDisplayed()
        assertEquals(DiscoverKey("fantasy"), places.stack(Tab.Library).last())
        back()
        appears("I finished it")
    }

    @Test fun `a book's award opens that prize and decade`() {
        service.details = BookDetails(awards = listOf(BookDetails.Award("Won the Pulitzer Prize for Fiction, 2025", true, "pulitzer", "Pulitzer Prize", "fiction", 2025)))
        openPiranesi()
        appears("Won the Pulitzer Prize for Fiction, 2025")
        button("Won the Pulitzer Prize for Fiction, 2025").performScrollTo().performClick()
        page.waitUntil(5_000) { page.waitForIdle(); "award pulitzer fiction years 2020" in service.asked }
        heading("Pulitzer Prize").assertIsDisplayed()
    }

    @Test fun `a vote started from Discover is told of there`() {
        service.books = listOf(row("Salt", "want_to_read"), row("Harbor", "want_to_read"))
        service.rows = listOf(SuggestionRow("x", "New for you", items = listOf(suggested("Reef"))))
        show()
        tab("Library").performClick()
        button("Discover").performClick()
        appears("Ask friends")
        button("Ask friends").performClick()
        for (title in listOf("Salt", "Harbor")) {
            appears("Add a book")
            page.onNodeWithContentDescription("Add a book").performClick()
            appears("$title, Ana Writer")
            page.onNodeWithContentDescription("$title, Ana Writer").performClick()
            appears("Remove $title")
        }
        button("Get the link").performScrollTo().performClick()
        appears("Share the link")
        page.onNodeWithContentDescription("Back").performClick()
        appears("See the vote")
    }

    @Test fun `Search takes you to your stats, your goals and your books in numbers`() {
        service.stats = someStats
        show()
        tab("Search").performClick()
        for ((typed, name) in listOf("streak" to "Reading stats", "yearly" to "Goals", "decades" to "Your books in numbers")) {
            page.onNode(hasSetTextAction()).performTextReplacement(typed)
            page.waitUntil(5_000) { page.mainClock.advanceTimeBy(100); page.waitForIdle(); page.onAllNodes(hasText(name)).fetchSemanticsNodes().isNotEmpty() }
            button(name).performClick()
            appears(mapOf("streak" to "Last 7 days", "yearly" to "This year").getOrDefault(typed, "PAGES IN THOSE BOOKS"))
            back()
            appears(typed)
        }
    }

    @Test fun `Search takes you to your notifications, your club's goal and your messages`() {
        show()
        tab("Search").performClick()
        for ((typed, name) in listOf("alerts" to "Notifications", "club goal" to "Club goal", "inbox" to "Messages")) {
            page.onNode(hasSetTextAction()).performTextReplacement(typed)
            page.waitUntil(5_000) { page.mainClock.advanceTimeBy(100); page.waitForIdle(); page.onAllNodes(hasText(name)).fetchSemanticsNodes().isNotEmpty() }
            button(name).performClick()
            page.waitForIdle()
            when (name) {
                "Notifications" -> assertEquals(NotificationsKey, places.stack(Tab.Search).last())
                "Club goal" -> assertEquals(ClubGoalsKey, places.stack(Tab.Search).last())
                else -> assertEquals(Tab.Social to SocialPart.Messages, places.tab to places.social)
            }
            if (name != "Messages") { back(); appears(typed) }
        }
    }

    @Test fun `books come in from another app while you look around`() {
        service.imports = Imports(checks = listOf(ImportCheck("c1", null, ImportCheck.Book("b1", "Emma"))))
        show()
        tab("Library").performClick()
        appears("1 imported book to check")
        button("1 imported book to check").performClick()
        appears("Check these matches")
        assertEquals(ImportKey, places.stack(Tab.Library).last())
        button("Looks right").performClick()
        page.waitUntil(5_000) { page.waitForIdle(); "resolveCheck c1 true" in service.asked }
        back()
        page.waitUntil(5_000) { page.waitForIdle(); page.onAllNodes(hasText("1 imported book to check")).fetchSemanticsNodes().isEmpty() }
        tab("Search").performClick()
        page.onNode(hasSetTextAction()).performTextInput("goodreads")
        page.waitUntil(5_000) { page.mainClock.advanceTimeBy(100); page.waitForIdle(); page.onAllNodes(hasText("Import from Goodreads and more")).fetchSemanticsNodes().isNotEmpty() }
        button("Import from Goodreads and more").performClick()
        appears("Import books")
    }

    @Test fun `Search's way to Discover`() {
        service.rows = listOf(SuggestionRow("x", "New for you", items = listOf(suggested("Salt"))))
        show()
        tab("Search").performClick()
        page.onNode(hasSetTextAction()).performTextInput("discover")
        page.waitUntil(5_000) { page.mainClock.advanceTimeBy(100); page.waitForIdle(); page.onAllNodes(hasClickAction() and hasText("Discover", substring = true)).fetchSemanticsNodes().isNotEmpty() }
        page.onAllNodes(hasClickAction() and hasText("Discover", substring = true))[0].performClick()
        appears("New for you")
        tab("Library").assertIsSelected()
    }

    @Test fun `finishing a book can be undone from the note above the tabs`() {
        openPiranesi()
        button("I finished it").performClick()
        appears("Finished. Nice one!")
        val note = page.onNodeWithText("Finished. Nice one!").getUnclippedBoundsInRoot()
        assertTrue(note.bottom < tab("Home").getUnclippedBoundsInRoot().top)
        page.everyTargetIsBigEnough()
        button("Undo").performClick()
        appears("41%")
        page.onNodeWithText("Finished. Nice one!").assertDoesNotExist()
        assertEquals("reading", service.books.first().status)
    }

    @Test fun `what you're closest to earning is on Home, moves on with your reading, and leads to it`() {
        fun board(value: Double) { service.boards = mapOf(ME to listOf(Trophy("bookworm", "milestones", listOf(1, 5, 25), value = value, levels = listOf(1, 2), earnedAt = "2026-12-20T10:00:00Z"))) }
        board(20.0)
        openPiranesi()
        board(21.0)
        button("I finished it").performClick()
        appears("Finished. Nice one!")
        tab("Home").performClick()
        appears("Finish 25 books · 21 of 25")
        page.onNode(hasClickAction() and hasText("Almost there: Bookworm, Level 3")).performSemanticsAction(SemanticsActions.OnClick)
        assertEquals(TrophiesKey(opensOn = "bookworm"), places.stack(Tab.Home).last())
        appears("Your trophies")
    }

    @Test fun `one you just earned isn't almost there anymore`() {
        val worm = Trophy("bookworm", "milestones", listOf(1, 5), value = 4.0, levels = listOf(1), earnedAt = "2026-12-20T10:00:00Z")
        service.boards = mapOf(ME to listOf(worm))
        service.books = listOf(row("Piranesi", percent = 41.0))
        show()
        appears("Finish 5 books · 4 of 5")
        service.boards = mapOf(ME to listOf(worm.copy(value = 5.0, levels = listOf(1, 2))))
        service.unseen = listOf(Unlock("bookworm", 2, 2, yearly = false, threshold = 5))
        shadowOf(Looper.getMainLooper()).idleFor(Duration.ofMillis(300))
        appears("Nice")
        page.waitUntil(5_000) { page.waitForIdle(); page.onAllNodes(hasText("Almost there", substring = true)).fetchSemanticsNodes().isEmpty() }
    }

    @Test fun `a book taken out of your library closes its page`() {
        openPiranesi()
        page.onNode(hasClickAction() and hasContentDescription("More")).performClick()
        button("Remove from library").performClick()
        button("Remove").performClick()
        appears("1 book")
        assertEquals(1, places.stack(Tab.Library).size)
    }

    // You

    /** Android closed it, and it starts over with what it kept. Nothing in it is the same but what's saved. */
    @Test fun `what you were typing is there after Android closed the app`() {
        service.books = listOf(row("Circe", percent = 41.0).copy(format = "physical", totalPages = 272))
        service.book = BookRow(service.books[0].bookId, "Circe")
        val phone = StateRestorationTester(page)
        phone.setContent {
            val account = remember { Account(ME, "sam@example.com") }
            key(account) { BookWormsTheme { MainScreen(service, copies, account, places) {} } }
        }
        page.runOnUiThread { places.open(BookKey(service.books[0].bookId)) }
        appears("Log progress")
        button("Log progress").performClick()
        val note = page.onNode(hasSetTextAction() and hasText("Add a note (optional)", substring = true))
        page.waitUntil(5_000) { page.waitForIdle(); page.onAllNodes(hasSetTextAction()).fetchSemanticsNodes().isNotEmpty() }
        note.performScrollTo().performTextInput("What a witch")
        phone.emulateSavedInstanceStateRestore()
        page.waitUntil(5_000) { page.waitForIdle(); page.onAllNodes(hasSetTextAction() and hasText("What a witch")).fetchSemanticsNodes().isNotEmpty() }
    }

    @Test fun `You shows your name`() {
        show()
        tab("You").performClick()
        appears("Sam Reed")
        page.onNodeWithText("@sam").assertIsDisplayed()
    }

    @Test fun `never having known it, it shows your email address`() {
        service.before = { throw BackendError(null, "", "") }
        show()
        tab("You").performClick()
        page.onNodeWithText("sam@example.com").assertIsDisplayed()
    }

    @Test fun `everything to tap is big enough`() {
        show()
        for (name in listOf("Home", "Library", "Social", "You", "Search")) {
            tab(name).performClick()
            page.everyTargetIsBigEnough()
        }
    }

    /** The smallest phones, and the largest text most phones have. */
    @Test @Config(qualifiers = "w320dp-h568dp-xhdpi")
    fun `the tabs keep their names on a small phone with large text`() {
        RuntimeEnvironment.setFontScale(2f)
        show()
        page.everyTargetIsBigEnough()
        for (name in listOf("Home", "Library", "Social", "You")) {
            val words = page.onNode(hasText(name) and !isTab and !isHeading(), useUnmergedTree = true).getUnclippedBoundsInRoot()
            val button = tab(name).getUnclippedBoundsInRoot()
            assertTrue("$name is $words in $button", words.left >= button.left && words.right <= button.right && words.bottom <= button.bottom)
        }
    }
}
