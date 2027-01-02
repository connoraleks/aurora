package live.bookworms.app.notifications

import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.semantics.SemanticsActions
import androidx.compose.ui.test.SemanticsNodeInteraction
import androidx.compose.ui.test.assertIsDisplayed
import androidx.compose.ui.test.getUnclippedBoundsInRoot
import androidx.compose.ui.test.hasClickAction
import androidx.compose.ui.test.hasContentDescription
import androidx.compose.ui.test.hasText
import androidx.compose.ui.test.isHeading
import androidx.compose.ui.test.performClick
import androidx.compose.ui.test.performSemanticsAction
import androidx.compose.ui.test.performTouchInput
import androidx.lifecycle.lifecycleScope
import java.time.ZoneId
import kotlinx.coroutines.CompletableDeferred
import kotlinx.coroutines.launch
import live.bookworms.app.data.ME
import live.bookworms.app.design.everyTargetIsBigEnough
import live.bookworms.app.friends.OnPeople
import live.bookworms.rules.AppPlace
import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Before
import org.junit.Test
import org.robolectric.annotation.Config
import org.robolectric.annotation.GraphicsMode

/** The bell's list: what's new, what was, and reading it. */
class NotificationsPageTest : OnPeople() {
    private val waiting by lazy { NotificationStore(service, store, copies, ME, notes) { time } }
    private val went = mutableListOf<AppPlace>()

    @Before fun news() { service.withNews() }

    private fun show() = shows { NotificationsPage(waiting, covers = true, { time }, { went += it }) { opened += "back" } }
    private fun SemanticsNodeInteraction.press() = performSemanticsAction(SemanticsActions.OnClick)
    private fun heading(words: String) = isHeading() and hasText(words)
    private fun words(id: String) = service.notifications.single { it.id == id }.text(ZoneId.systemDefault(), filter = true)
    private fun title(id: String) = words(id).title
    private fun row(id: String) = page.onNode(hasClickAction() and hasContentDescription(title(id), substring = true) and !hasContentDescription("Mark read", substring = true))
    private fun isNew(id: String) = has(hasContentDescription("New: ${title(id)}", substring = true))
    private fun tick(id: String) = called("Mark read: ${title(id)}")
    private fun later(work: suspend () -> Unit) { page.runOnIdle { page.activity.lifecycleScope.launch { work() } } }
    private fun marked() = service.asked.filter { it.startsWith("markRead") }

    @Test fun `what's new, and under it what was`() {
        show()
        appears(title("n-reply"))
        until { has(heading("New")) && has(heading("Earlier")) }
        val (new, earlier) = listOf("New", "Earlier").map { page.onNode(heading(it)).getUnclippedBoundsInRoot().top }
        assertTrue(row("n-poll").getUnclippedBoundsInRoot().top in new..earlier)
        assertTrue(page.onNode(hasContentDescription(title("n-gone"), substring = true)).getUnclippedBoundsInRoot().top > earlier)
        assertTrue(isNew("n-poll") && !isNew("n-gone"))
        page.everyTargetIsBigEnough()
    }

    @Test fun `what's unread but older than the list can be read too`() {
        service.notifications = List(60) { news("n-read-$it", "poll", at = "2026-12-31T11:00:00+00:00", read = true) } + news("n-first", "guestbook", at = "2026-01-01T12:00:00+00:00")
        show()
        appears("1 older one is unread too.")
        page.onNode(hasText("Mark all read")).press()
        goes("1 older one is unread too.")
        assertEquals(listOf("markRead all"), marked())
        assertTrue(!has(hasText("Mark all read")) && has(heading("Earlier")))
    }

    @Test fun `TalkBack hears a row in one go, and how old it is in words`() {
        show()
        appears(title("n-reply"))
        row("n-reply").assertExists()
        assertTrue(has(hasContentDescription("New: ${title("n-reply")}. ${words("n-reply").body}, 5 minutes ago")))
        assertTrue(has(hasContentDescription("${title("n-gone")}, 5 weeks ago")))
    }

    @Test fun `a tap opens what it's about, and it isn't new anymore`() {
        show()
        appears(title("n-asks"))
        row("n-asks").press()
        page.waitForIdle()
        assertEquals(listOf<AppPlace>(AppPlace.Friends), went)
        assertEquals(listOf("markRead n-asks"), marked())
        assertTrue(!isNew("n-asks"))
        // It opens again from under the others, and that needn't be saved.
        row("n-asks").press()
        page.waitForIdle()
        assertEquals(2, went.size)
        assertEquals(1, marked().size)
    }

    @Test fun `what leads nowhere is only read, and then is no button`() {
        service.notifications = listOf(news("n-lost", "poll", """{"question":"Where do we meet?"}"""))
        show()
        appears(title("n-lost"))
        row("n-lost").press()
        until { !isNew("n-lost") }
        assertEquals(emptyList<AppPlace>(), went)
        assertTrue(!has(hasClickAction() and hasContentDescription(title("n-lost"), substring = true)))
    }

    @Test fun `its cross marks one read and opens nothing`() {
        show()
        appears(title("n-cheer"))
        tick("n-cheer").press()
        until { !isNew("n-cheer") }
        assertEquals(listOf("markRead n-cheer"), marked())
        assertEquals(emptyList<AppPlace>(), went)
        tick("n-cheer").assertDoesNotExist()
    }

    private fun swipe(id: String, part: Float) = row(id).performTouchInput {
        down(center)
        for (step in 1..10) moveBy(Offset(width * part / 10, 0f), delayMillis = 60)
        // It stands still before it's let go, so it's no flick.
        advanceEventTime(400)
        up()
    }

    @Test fun `a swipe past a third does the same to either side`() {
        show()
        appears(title("n-asks"))
        swipe("n-asks", -0.45f)
        until { !isNew("n-asks") }
        swipe("n-note", 0.45f)
        until { !isNew("n-note") }
        assertEquals(listOf("markRead n-asks", "markRead n-note"), marked())
        assertEquals(emptyList<AppPlace>(), went)
    }

    @Test fun `a shorter one does nothing, and one that's read stays where it is`() {
        show()
        appears(title("n-asks"))
        swipe("n-asks", -0.25f)
        page.waitForIdle()
        assertTrue(isNew("n-asks"))
        swipe("n-gone", -0.6f)
        page.waitForIdle()
        assertEquals(emptyList<String>(), marked())
        assertEquals(emptyList<AppPlace>(), went)
    }

    @Test fun `all of it at once`() {
        show()
        appears("Mark all read")
        button("Mark all read").press()
        until { !has(heading("New")) }
        assertEquals(listOf("markRead all"), marked())
        button("Mark all read").assertDoesNotExist()
        assertTrue(has(heading("Earlier")))
    }

    @Test fun `it says that there's nothing only once it was asked`() {
        service.notifications = emptyList()
        val asking = CompletableDeferred<Unit>()
        service.before = { if (it.startsWith("notifications")) asking.await() }
        show()
        appears("Loading your notifications")
        assertTrue(!has(says("Nothing yet")))
        asking.complete(Unit)
        appears("Nothing yet")
        assertTrue(has(hasText("Replies, club posts you can read without spoilers, meetings, votes and friend requests show up here.")))
    }

    @Test fun `it couldn't be loaded, and then it could`() {
        service.before = { if (it.startsWith("notifications")) throw lost }
        show()
        appears("You're not connected. Connect to see your notifications.")
        assertTrue(!has(says("Nothing yet")))
        service.before = {}
        button("Try again").press()
        appears(title("n-reply"))
    }

    @Test fun `the last one shows without a connection, and says so`() {
        show()
        appears(title("n-reply"))
        time = time.plusSeconds(60)
        service.before = { throw lost }
        later { waiting.load() }
        appears("These may be out of date. You're not connected.")
        row("n-reply").assertIsDisplayed()
    }

    @Test fun `back`() {
        show()
        called("Back").performClick()
        assertEquals(listOf("back"), opened)
    }

    @Test
    @Config(fontScale = 2f)
    @GraphicsMode(GraphicsMode.Mode.NATIVE)
    fun `with large text its age stands under the words`() {
        show()
        appears(title("n-reply"))
        val age = page.onNode(hasText("5m"), useUnmergedTree = true).getUnclippedBoundsInRoot()
        val body = page.onNode(hasText(words("n-reply").body!!), useUnmergedTree = true).getUnclippedBoundsInRoot()
        assertTrue(age.top >= body.bottom)
        assertEquals(body.left, age.left)
        page.everyTargetIsBigEnough()
    }
}
