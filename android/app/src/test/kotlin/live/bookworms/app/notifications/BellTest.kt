package live.bookworms.app.notifications

import androidx.activity.ComponentActivity
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.SemanticsActions
import androidx.compose.ui.semantics.SemanticsProperties
import androidx.compose.ui.test.SemanticsMatcher
import androidx.compose.ui.test.SemanticsNodeInteraction
import androidx.compose.ui.test.assertIsDisplayed
import androidx.compose.ui.test.getUnclippedBoundsInRoot
import androidx.compose.ui.test.hasClickAction
import androidx.compose.ui.test.hasContentDescription
import androidx.compose.ui.test.hasText
import androidx.compose.ui.test.isHeading
import androidx.compose.ui.test.junit4.createAndroidComposeRule
import androidx.compose.ui.test.performSemanticsAction
import androidx.compose.ui.text.TextLayoutResult
import java.time.Instant
import java.time.LocalDateTime
import java.time.ZoneId
import live.bookworms.app.clubs.withClubs
import live.bookworms.app.data.FakeBackend
import live.bookworms.app.data.ME
import live.bookworms.app.data.Me
import live.bookworms.app.data.Session
import live.bookworms.app.data.copiesHere
import live.bookworms.app.design.BookWormsTheme
import live.bookworms.app.design.everyTargetIsBigEnough
import live.bookworms.app.friends.NOON
import live.bookworms.app.friends.withPeople
import live.bookworms.app.shell.Account
import live.bookworms.app.shell.MainScreen
import live.bookworms.app.shell.NotificationsKey
import live.bookworms.app.shell.Places
import live.bookworms.app.shell.Tab
import live.bookworms.app.social.SocialPart
import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Rule
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.annotation.Config
import org.robolectric.annotation.GraphicsMode

/** The bell on every tab, and how much is new on Social. */
@RunWith(RobolectricTestRunner::class)
@Config(qualifiers = "w411dp-h891dp-xhdpi")
class BellTest {
    @get:Rule val page = createAndroidComposeRule<ComponentActivity>()

    private val service = FakeBackend(Session.SignedIn(ME, "sam@example.com", true)).apply { me = Me("Sam Reed", "sam") }.withPeople().withClubs().withNews()
    private val places = Places()

    private fun show(now: () -> Instant = { NOON }) {
        page.setContent { BookWormsTheme { MainScreen(service, copiesHere(), Account(ME, "sam@example.com"), places, { LocalDateTime.ofInstant(now(), ZoneId.systemDefault()) }) { } } }
        page.waitForIdle()
    }

    private val isTab = SemanticsMatcher.expectValue(SemanticsProperties.Role, Role.Tab)
    private fun SemanticsNodeInteraction.press() = performSemanticsAction(SemanticsActions.OnClick)
    private fun until(done: () -> Boolean) = page.waitUntil(5_000) { page.waitForIdle(); done() }
    private fun has(what: SemanticsMatcher) = page.onAllNodes(what).fetchSemanticsNodes().isNotEmpty()
    private fun called(name: String) = hasClickAction() and hasContentDescription(name)
    private fun go(tab: Tab) = page.runOnIdle { places.select(tab) }

    @Test fun `it's on every tab, left of the gear, and opens the list there`() {
        show()
        for (tab in Tab.entries) {
            if (tab != places.tab) go(tab)
            // Who asks to be your friend is on Social's page, so after that it isn't new.
            val name = if (tab.ordinal < Tab.Social.ordinal) "Notifications, 5 unread" else "Notifications, 4 unread"
            until { has(called(name)) && has(called("Settings")) }
            val (bell, gear) = listOf(name, "Settings").map { page.onNode(called(it)).assertIsDisplayed().getUnclippedBoundsInRoot() }
            assertTrue("$tab", bell.right <= gear.left && bell.top == gear.top)
            page.onNode(called(name)).press()
            page.waitForIdle()
            assertEquals(NotificationsKey, places.stack(tab).last())
            page.runOnIdle { places.back() }
        }
    }

    @Test fun `it says no number when there's nothing new`() {
        service.notifications = service.notifications.filter { !it.isUnread }
        show()
        until { has(called("Notifications")) }
        assertTrue(!has(isTab and hasContentDescription("Social", substring = true)))
    }

    @Test fun `it's less as soon as something is read`() {
        show()
        until { has(called("Notifications, 5 unread")) }
        page.onNode(called("Notifications, 5 unread")).press()
        until { has(hasText("Mark all read")) }
        page.onNode(hasText("Mark all read")).press()
        until { !has(hasText("Mark all read")) }
        page.runOnIdle { places.back() }
        until { has(called("Notifications")) }
    }

    @Test fun `going to another tab asks again, unless it was just asked`() {
        var now = NOON
        show { now }
        until { has(called("Notifications, 5 unread")) }
        service.notifications += news("n-more", "guestbook")
        go(Tab.Library)
        page.waitForIdle()
        assertTrue(has(called("Notifications, 5 unread")))
        now = NOON.plusSeconds(60)
        go(Tab.You)
        until { has(called("Notifications, 6 unread")) }
    }

    @Test fun `Social says how much waits there, and which half has it`() {
        show()
        until { has(isTab and hasContentDescription("Social, 3 new")) }
        page.runOnIdle { places.turn(SocialPart.Clubs); places.select(Tab.Social) }
        until { has(hasContentDescription("Clubs, 2 new")) }
        assertTrue(has(hasContentDescription("Friends, 1 new")))
        page.onNode(hasContentDescription("Friends, 1 new")).press()
        until { !has(hasContentDescription("Friends, 1 new")) }
        assertTrue(has(hasContentDescription("Clubs, 2 new")))
    }

    @Test
    @Config(qualifiers = "w840dp-h700dp-xhdpi")
    fun `and on the rail of a wide screen`() {
        show()
        until { has(isTab and hasContentDescription("Social, 3 new")) }
    }

    @Test
    @Config(qualifiers = "w320dp-h640dp-xhdpi", fontScale = 2f)
    @GraphicsMode(GraphicsMode.Mode.NATIVE)
    fun `every tab's name is whole on a small phone with large text`() {
        show()
        for ((tab, name) in listOf(Tab.Library to "Library", Tab.Social to "Social", Tab.Search to "Search")) {
            go(tab)
            until { has(isHeading() and hasText(name)) }
            val laid = mutableListOf<TextLayoutResult>()
            page.onNode(isHeading() and hasText(name)).performSemanticsAction(SemanticsActions.GetTextLayoutResult) { it(laid) }
            assertEquals(name, 1, laid.single().lineCount)
            page.everyTargetIsBigEnough()
        }
    }
}
