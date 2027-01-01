package live.bookworms.app.home

import androidx.activity.ComponentActivity
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.semantics.SemanticsActions
import androidx.compose.ui.semantics.SemanticsProperties
import androidx.compose.ui.test.SemanticsMatcher
import androidx.compose.ui.test.assertIsEnabled
import androidx.compose.ui.test.assertIsNotEnabled
import androidx.compose.ui.test.assertIsOff
import androidx.compose.ui.test.assertIsOn
import androidx.compose.ui.test.getUnclippedBoundsInRoot
import androidx.compose.ui.test.hasClickAction
import androidx.compose.ui.test.hasContentDescription
import androidx.compose.ui.test.hasText
import androidx.compose.ui.test.isToggleable
import androidx.compose.ui.test.junit4.StateRestorationTester
import androidx.compose.ui.test.junit4.v2.createAndroidComposeRule
import androidx.compose.ui.test.onNodeWithContentDescription
import androidx.compose.ui.test.performClick
import androidx.compose.ui.test.performScrollTo
import androidx.compose.ui.test.performTouchInput
import androidx.compose.ui.test.swipe
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.launch
import live.bookworms.app.data.BackendError
import live.bookworms.app.data.FakeBackend
import live.bookworms.app.data.ME
import live.bookworms.app.data.copiesHere
import live.bookworms.app.design.BookWormsTheme
import live.bookworms.app.design.everyTargetIsBigEnough
import live.bookworms.app.library.Notes
import live.bookworms.rules.HomeCard
import live.bookworms.rules.HomeOrder
import org.junit.Assert.assertEquals
import org.junit.Rule
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.RuntimeEnvironment
import org.robolectric.annotation.Config

@RunWith(RobolectricTestRunner::class)
@Config(qualifiers = "w411dp-h1200dp-xhdpi")
class ArrangeHomeTest {
    @get:Rule val page = createAndroidComposeRule<ComponentActivity>()

    private val service = FakeBackend()
    private val home by lazy { HomeCards(service, copiesHere(), ME, Notes()) }
    private val turn = StateRestorationTester(page)
    private var closes = 0

    private fun show() {
        turn.setContent { BookWormsTheme { ArrangeHome(home) { closes++ } } }
        load()
        until { home.known.value }
        until { rows().size == 7 }
    }
    private fun load() { CoroutineScope(Dispatchers.Main).launch { home.load() } }

    private fun until(what: () -> Boolean) = page.waitUntil(5_000) { page.waitForIdle(); what() }
    private fun appears(words: String) = until { page.onAllNodes(hasText(words, substring = true)).fetchSemanticsNodes().isNotEmpty() }
    private fun rows() = page.onAllNodes(SemanticsMatcher.keyIsDefined(SemanticsActions.CustomActions)).fetchSemanticsNodes().sortedBy { it.boundsInRoot.top }.map { it.config[SemanticsProperties.Text].joinToString(" ") { words -> words.text } }
    private fun button(name: String) = page.onNode(hasClickAction() and hasText(name))
    private fun handle(card: String) = page.onNodeWithContentDescription("Move $card")
    private fun switch(card: String) = page.onNode(isToggleable() and hasContentDescription("Show $card"))
    private val saved get() = service.asked.filter { it.startsWith("save") }

    private val usual = listOf(
        "1 Continue reading The book you're in, ready to pick up", "2 Last week's league How your friends' league ended, on Mondays", "3 Reading now Friends who are reading right now", "4 This week Your streak, the week's reading and your goal", "5 Also reading The other books you have on the go", "6 Your clubs Your clubs and what they're reading", "7 Up next The next books on your list",
    )

    @Test fun `the cards in your order, each with what it's for`() {
        show()
        assertEquals(usual, rows())
        switch("Up next").assertIsOn()
        button("Back to the usual Home").assertIsNotEnabled()
        page.everyTargetIsBigEnough()
    }

    @Test fun `a card is dragged to another place, and only Save keeps it`() {
        show()
        val high = handle("Continue reading").getUnclippedBoundsInRoot().run { bottom - top }
        handle("Continue reading").performTouchInput { swipe(center, center + Offset(0f, (high * 1.9f).toPx()), 400) }
        until { rows().first().startsWith("1 Last week's league") }
        assertEquals("2 Continue reading The book you're in, ready to pick up", rows()[1])
        assertEquals(emptyList<String>(), saved)
        button("Save").performClick()
        until { closes == 1 }
        assertEquals(listOf("saveHomeOrder league,current,friends,week,also,clubs,next|"), saved)
        assertEquals(HomeCard.League, home.order.value.order.first())
    }

    @Test fun `or moved from its handle's menu`() {
        show()
        handle("Up next").performClick()
        button("Move to the top").performClick()
        until { rows().first().startsWith("1 Up next") }
        button("Back to the usual Home").assertIsEnabled()
    }

    @Test fun `a card that's switched off says so, and comes back`() {
        show()
        switch("This week").performClick()
        until { rows()[3] == "4 This week Hidden from Home" }
        switch("This week").assertIsOff()
        button("Save").performClick()
        until { closes == 1 }
        assertEquals(listOf("saveHomeOrder |week"), saved)
        switch("This week").performClick()
        until { rows() == usual }
    }

    @Test fun `back to the usual Home in one tap, still for you to save`() {
        service.home = HomeOrder.of(listOf("next", "current"), listOf("also"))
        show()
        assertEquals("1 Up next The next books on your list", rows().first())
        button("Back to the usual Home").performScrollTo().performClick()
        until { rows() == usual }
        button("Back to the usual Home").assertIsNotEnabled()
        assertEquals(emptyList<String>(), saved)
        button("Save").performClick()
        until { closes == 1 }
        assertEquals(listOf("saveHomeOrder |"), saved)
    }

    @Test fun `the usual Home with a card off keeps the others usual too`() {
        service.home = HomeOrder.of(listOf("clubs", "current"), listOf("league"))
        show()
        button("Back to the usual Home").performScrollTo().performClick()
        until { rows() == usual }
        turn.emulateSavedInstanceStateRestore()
        until { rows() == usual }
        switch("This week").performClick()
        button("Save").performClick()
        until { closes == 1 }
        assertEquals(listOf("saveHomeOrder |week"), saved)
    }

    @Test fun `without a change Save only closes`() {
        show()
        button("Save").performClick()
        until { closes == 1 }
        assertEquals(emptyList<String>(), saved)
    }

    @Test fun `one that couldn't be saved is told here, and stays`() {
        show()
        switch("Also reading").performClick()
        service.before = { throw BackendError(null, "offline", "") }
        button("Save").performClick()
        appears("Couldn't save your Home. Check your connection and try again.")
        assertEquals(0, closes)
        assertEquals("5 Also reading Hidden from Home", rows()[4])
    }

    @Test fun `turning the phone keeps what you changed`() {
        show()
        switch("Also reading").performClick()
        until { rows()[4] == "5 Also reading Hidden from Home" }
        turn.emulateSavedInstanceStateRestore()
        until { rows().getOrNull(4) == "5 Also reading Hidden from Home" }
    }

    @Test fun `what changed elsewhere shows until you change something`() {
        show()
        service.home = HomeOrder.of(listOf("next", "current"), emptyList())
        load()
        until { rows().first().startsWith("1 Up next") }
        switch("Up next").performClick()
        service.home = HomeOrder()
        load()
        until { home.order.value == HomeOrder() }
        page.waitForIdle()
        assertEquals("1 Up next Hidden from Home", rows().first())
    }

    @Test fun `with large text each still fits`() {
        RuntimeEnvironment.setFontScale(2f)
        show()
        page.everyTargetIsBigEnough()
    }
}
