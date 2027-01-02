package live.bookworms.app.friends

import androidx.activity.ComponentActivity
import androidx.compose.runtime.Composable
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.ui.test.SemanticsMatcher
import androidx.compose.ui.test.SemanticsNodeInteraction
import androidx.compose.ui.test.hasAnyAncestor
import androidx.compose.ui.test.hasClickAction
import androidx.compose.ui.test.hasContentDescription
import androidx.compose.ui.test.hasScrollToNodeAction
import androidx.compose.ui.test.hasText
import androidx.compose.ui.test.isDialog
import androidx.compose.ui.test.isPopup
import androidx.compose.ui.test.junit4.StateRestorationTester
import androidx.compose.ui.test.junit4.v2.createAndroidComposeRule
import androidx.compose.ui.test.onFirst
import androidx.compose.ui.test.performClick
import androidx.compose.ui.test.performScrollToNode
import java.time.Instant
import java.time.ZoneOffset
import live.bookworms.app.clubs.ClubDoors
import live.bookworms.app.clubs.ClubStore
import live.bookworms.app.clubs.ClubsHere
import live.bookworms.app.data.BackendError
import live.bookworms.app.data.FakeBackend
import live.bookworms.app.data.ME
import live.bookworms.app.data.copiesHere
import live.bookworms.app.design.BookWormsTheme
import live.bookworms.app.library.Adding
import live.bookworms.app.library.BookActions
import live.bookworms.app.library.Notes
import live.bookworms.app.library.Outcome
import live.bookworms.app.library.ShelfLooks
import live.bookworms.app.library.ShelfModel
import live.bookworms.app.messages.ChatsStore
import live.bookworms.app.messages.MessageDoors
import live.bookworms.app.push.Alerts
import live.bookworms.app.push.LocalAlerts
import org.junit.Assert.assertTrue
import org.junit.Rule
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.annotation.Config

/** A page about people, with the made-up ones. */
@RunWith(RobolectricTestRunner::class)
@Config(qualifiers = "w411dp-h891dp-xhdpi")
abstract class OnPeople {
    @get:Rule val page = createAndroidComposeRule<ComponentActivity>()

    protected val service = FakeBackend().withPeople()
    protected var time: Instant = NOON
    protected val lost = BackendError(null, "offline", "")
    protected val copies = copiesHere()
    protected val notes = Notes()
    protected val store by lazy { FriendStore(service, copies, ME, notes) { time } }
    protected val activity by lazy { ActivityStore(service, store, copies, ME, notes) { time } }
    protected val quotes by lazy { QuotesOnPage(service, ShelfModel(service, copies, ME), notes) }
    protected val league by lazy { LeagueStore(service, store, ME, notes, { ZoneOffset.UTC }) { time } }
    protected val between by lazy { NotesStore(service, store, notes, yourBooks.savedChanges) { time } }
    protected val buddies by lazy { BuddyStore(service, store, ME, notes, yourBooks.savedChanges) { time } }
    protected val loans by lazy { LendingStore(service, store, notes, yourBooks.savedChanges, yourBooks::refresh) { time } }
    /** How often what waits was counted again. */
    protected var waitsCounted = 0
    protected val messages by lazy { ChatsStore(service, store, copies, ME, notes) { waitsCounted++ } }
    protected val looks by lazy { ShelfLooks(service, copies, ME, notes) }
    protected val trophies by lazy { Trophies(service, notes) }
    protected val moves by lazy { TrophyMoves(trophies, looks, notes::show) }
    protected val opened = mutableListOf<String>()
    protected val doors = PeopleDoors(person = { opened += "person $it" }, book = { opened += "book $it" }, people = { opened += if (it) "find people" else "people" }, review = { id, shown -> opened += "review $id${if (shown) " shown" else ""}" }, guestbook = { opened += "guestbook $it" }, trophy = { who, key -> opened += "trophy ${who?.id ?: "yours"} $key" }, buddyRead = { opened += "buddy read $it" }, lending = LendingDoors({ opened += "friends' lending" }, { opened += "borrow $it" }, { opened += "your lending" }, { opened += "library" }), shelf = { id, replies -> opened += "shelf $id${if (replies) " at its replies" else ""}" }, messages = MessageDoors({ opened += "chat $it" }, { opened += "write to ${it.id}" }))
    protected val yourClubs by lazy { ClubStore(service, copies, ME, notes) { time } }
    protected val yourBooks by lazy { ShelfModel(service, copies, ME) }

    protected val adding by lazy { Adding(service, yourBooks, BookActions(service, yourBooks, notes)) }

    /** What comes of starting a club's book. */
    protected var started: Outcome = Outcome.Saved
    protected val clubDoors = ClubDoors(
        club = { opened += "club $it" }, people = { opened += "people of $it" }, book = { opened += "book $it" }, person = { opened += "person $it" }, all = { opened += "clubs" }, start = { opened += "start" }, join = { opened += "join" }, invite = { opened += "invite to $it" }, settings = { opened += "settings of $it" }, reports = { opened += "reports of $it" },
        books = { opened += "books of $it" }, choose = { club, now -> opened += "choose for $club ${if (now) "now" else "next"}" }, past = { opened += "past books of $it" }, talk = { club, book -> opened += "talk of $club about $book" }, meetings = { opened += "meetings of $it" }, meeting = { club, meeting -> opened += "meeting $meeting of $club" }, wishlists = { opened += "wishlists of $it" }, polls = { opened += "polls of $it" }, vote = { opened += "vote of $it" }, library = { opened += "library of $it" }, goal = { opened += "goal of $it" }, chat = { club, chat -> opened += "chat of $club${chat?.let { ", $it" } ?: ", unknown"}" }, decorate = { opened += "decorate $it" }, card = { opened += "card of $it" }, switches = { opened += "switches of $it" },
        read = {
            opened += "read ${it.id}"
            started
        },
    )
    protected val clubs by lazy { ClubsHere(yourClubs, yourBooks, clubDoors) }
    protected val turn = StateRestorationTester(page)

    protected var alerts: Alerts? = null

    protected fun shows(content: @Composable () -> Unit) = turn.setContent { CompositionLocalProvider(LocalAlerts provides alerts) { BookWormsTheme(content = content) } }
    protected fun until(what: () -> Boolean) = page.waitUntil(5_000) { page.waitForIdle(); what() }
    protected fun has(what: SemanticsMatcher) = page.onAllNodes(what).fetchSemanticsNodes().isNotEmpty()
    protected fun says(words: String) = hasText(words, substring = true) or hasContentDescription(words, substring = true)
    protected fun appears(words: String) = until { has(says(words)) }
    protected fun goes(words: String) = until { !has(says(words)) }
    protected fun button(name: String) = page.onNode(hasClickAction() and hasText(name))

    /** Of a page that lays out only what's on the screen: goes there first. */
    protected fun to(words: String): SemanticsNodeInteraction {
        until { runCatching { page.onAllNodes(hasScrollToNodeAction()).onFirst().performScrollToNode(says(words)) }.isSuccess }
        return page.onAllNodes(says(words) and hasClickAction()).run { if (fetchSemanticsNodes().isEmpty()) page.onAllNodes(says(words)).onFirst() else onFirst() }
    }

    /** Nowhere on a page that lays out only what's on the screen, from its top to its end. */
    protected fun nowhere(what: SemanticsMatcher) {
        val list = page.onAllNodes(hasScrollToNodeAction()).onFirst().assertExists()
        assertTrue("it's there", runCatching { list.performScrollToNode(what) }.exceptionOrNull() is AssertionError)
    }

    protected fun called(name: String) = page.onNode(hasClickAction() and hasContentDescription(name))

    /** From the menu that is open. */
    protected fun pick(name: String) = page.onNode(hasText(name) and hasClickAction() and hasAnyAncestor(isPopup())).performClick()

    /** In the question that is open. */
    protected fun dialog(name: String) = page.onNode(hasText(name) and hasClickAction() and hasAnyAncestor(isDialog()))
}
