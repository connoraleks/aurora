package live.bookworms.app.home

import androidx.compose.ui.semantics.SemanticsActions
import androidx.compose.ui.test.SemanticsNodeInteraction
import androidx.compose.ui.test.getUnclippedBoundsInRoot
import androidx.compose.ui.test.hasClickAction
import androidx.compose.ui.test.hasContentDescription
import androidx.compose.ui.test.hasScrollAction
import androidx.compose.ui.test.hasText
import androidx.compose.ui.test.isHeading
import androidx.compose.ui.test.onFirst
import androidx.compose.ui.test.performSemanticsAction
import androidx.compose.ui.test.performTouchInput
import androidx.compose.ui.test.swipeDown
import java.time.ZoneId
import live.bookworms.app.data.BackendError
import live.bookworms.app.design.everyTargetIsBigEnough
import live.bookworms.app.friends.EMMA
import live.bookworms.app.friends.before
import live.bookworms.app.notifications.news
import live.bookworms.app.notifications.withNews
import live.bookworms.rules.AppPlace
import live.bookworms.rules.Cheer
import live.bookworms.rules.CheeredCopy
import live.bookworms.rules.ReceivedCheer
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test
import org.robolectric.annotation.Config

/** "New for you" on Home. */
class NewForYouTest : OnHome() {
    private fun SemanticsNodeInteraction.press() = performSemanticsAction(SemanticsActions.OnClick)
    private val heading = isHeading() and hasText("New for you")
    private fun title(id: String) = service.notifications.single { it.id == id }.text(ZoneId.systemDefault(), filter = true).title
    private fun lines() = page.onAllNodes(hasClickAction() and hasContentDescription("New: ", substring = true)).fetchSemanticsNodes().size
    private fun line(id: String) = page.onNode(hasClickAction() and hasContentDescription("New: ${title(id)}", substring = true))
    private fun marked() = service.asked.filter { it.startsWith("markRead") }
    private fun some(count: Int) {
        service.notifications = List(count) { news("n-$it", "friend_accepted", """{"actor_ids":["leo"],"actor_name":"Leo the $it.","username":"leo_reads"}""", at = "2026-12-31T10:${10 + it}:00+00:00") }
    }

    /** Home is on the screen, and what's new was asked for. */
    private fun home() {
        show()
        later { waiting.load() }
        until { waiting.now.value.rows != null }
        page.waitForIdle()
    }

    @Test fun `there's no card when nothing is new`() {
        service.notifications = listOf(news("n-old", "friend_accepted", """{"actor_ids":["leo"],"actor_name":"Leo Park","username":"leo_reads"}""", read = true))
        home()
        assertFalse(has(heading))
    }

    @Test fun `up to five stand under the book, with how many there are`() {
        service.withNews()
        home()
        appears("New for you")
        assertEquals(5, lines())
        button("5 new").assertExists()
        assertTrue(page.onNode(heading).getUnclippedBoundsInRoot().top > page.onAllNodes(says("The Salt Road")).onFirst().getUnclippedBoundsInRoot().top)
        page.everyTargetIsBigEnough()
        line("n-asks").press()
        until { went.isNotEmpty() }
        assertEquals(listOf<AppPlace>(AppPlace.Friends), went)
        assertEquals(listOf("markRead n-asks"), marked())
        appears("4 new")
        assertEquals("what's read is gone from here", 4, lines())
    }

    @Test fun `of more the newest five, and the way to all of them`() {
        some(7)
        home()
        appears("7 new · see all")
        assertEquals(5, lines())
        line("n-6").assertExists()
        assertFalse(has(hasContentDescription(title("n-1"), substring = true)))
        button("7 new · see all").press()
        until { "all the news" in opened }
        called("Mark read: ${title("n-6")}").press()
        appears("6 new · see all")
        assertEquals("the next one comes up", 5, lines())
    }

    @Test fun `all of it can be put away, and is back when that fails`() {
        service.withNews()
        home()
        appears("Clear all")
        service.before = { if (it.startsWith("markRead")) throw BackendError(500, "XX000", "no") }
        button("Clear all").press()
        until { notes.now.value != null }
        assertEquals("Couldn't mark those read. Try again.", notes.now.value?.text)
        appears("5 new")
        service.before = {}
        button("Clear all").press()
        until { !has(heading) }
        assertEquals("markRead all", marked().last())
    }

    @Test fun `cheers that stand over it aren't in it again`() {
        service.withNews()
        service.cheersGot = listOf(ReceivedCheer(service.somebody("leo"), Cheer.Fire, before(120), copy = CheeredCopy("copy-1", book = EMMA)))
        home()
        appears("4 new")
        assertFalse(has(hasContentDescription(title("n-cheer"), substring = true)))
        assertTrue(has(hasContentDescription("Clear cheers")))
    }

    @Test fun `pulled down, Home asks what's new again`() {
        service.withNews()
        home()
        appears("5 new")
        time = time.plusSeconds(60)
        service.notifications = service.notifications + news("n-more", "friend_accepted", """{"actor_ids":["leo"],"actor_name":"Leo Park","username":"leo_reads"}""", at = "2026-12-31T11:59:00+00:00")
        page.onAllNodes(hasScrollAction()).onFirst().performTouchInput { swipeDown() }
        appears("6 new · see all")
    }

    @Config(qualifiers = "w320dp-h640dp-xhdpi", fontScale = 2f)
    @Test fun `everything can be reached on a small phone with large text`() {
        some(7)
        home()
        appears("7 new · see all")
        for (name in listOf("7 new · see all", "Clear all")) button(name).getUnclippedBoundsInRoot().run { assertTrue(name, left.value >= 20 && right.value <= 300) }
        page.everyTargetIsBigEnough()
    }
}
