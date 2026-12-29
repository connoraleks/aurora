package live.bookworms.app.auth

import androidx.activity.ComponentActivity
import androidx.compose.ui.semantics.LiveRegionMode
import androidx.compose.ui.semantics.SemanticsProperties
import androidx.compose.ui.test.SemanticsMatcher
import androidx.compose.ui.test.assert
import androidx.compose.ui.test.assertIsDisplayed
import androidx.compose.ui.test.assertIsEnabled
import androidx.compose.ui.test.assertIsFocused
import androidx.compose.ui.test.assertIsNotEnabled
import androidx.compose.ui.test.assertIsNotSelected
import androidx.compose.ui.test.assertIsSelected
import androidx.compose.ui.test.getUnclippedBoundsInRoot
import androidx.compose.ui.test.hasClickAction
import androidx.compose.ui.test.hasSetTextAction
import androidx.compose.ui.test.hasText
import androidx.compose.ui.test.junit4.v2.createAndroidComposeRule
import androidx.compose.ui.test.onNodeWithContentDescription
import androidx.compose.ui.test.onNodeWithText
import androidx.compose.ui.test.performClick
import androidx.compose.ui.test.performImeAction
import androidx.compose.ui.test.performScrollTo
import androidx.compose.ui.test.performTextInput
import androidx.compose.ui.test.performTextReplacement
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.height
import kotlinx.coroutines.CompletableDeferred
import live.bookworms.app.data.FakeBackend
import live.bookworms.app.data.ME
import live.bookworms.app.data.Me
import live.bookworms.app.data.Session
import live.bookworms.app.data.UsernameTaken
import live.bookworms.app.design.BookWormsTheme
import live.bookworms.rules.HeardFrom
import live.bookworms.rules.Usernames
import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Rule
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.RuntimeEnvironment
import org.robolectric.annotation.Config

@RunWith(RobolectricTestRunner::class)
@Config(qualifiers = "w411dp-h891dp-xhdpi")
class WelcomeScreenTest {
    @get:Rule val page = createAndroidComposeRule<ComponentActivity>()

    private val service = FakeBackend(Session.SignedIn(ME, "sam@example.com", hasPassword = false)).apply { me = Me("sam", "sam") }
    private val model by lazy { WelcomeModel(service, ME, "sam@example.com", draw = { byteArrayOf(1) }) }

    private fun show() = page.setContent { BookWormsTheme { WelcomeScreen(model) } }

    private fun field(name: String) = page.onNode(hasSetTextAction() and hasText(name))
    private fun button(name: String) = page.onNode(hasClickAction() and !hasSetTextAction() and hasText(name))

    @Test fun `it says and asks what the iPhone's does, in the same order`() {
        show()
        val inOrder = listOf(
            "Book Worms", "Set up your profile", "This is how your friends and clubs will see you, and how they find you.", "Your picture",
            "Your name", "Username", "3 to 24 lowercase letters, numbers or underscores.",
            "How did you hear about Book Worms?", "Optional. It helps us find more readers like you.", "A friend", "Continue", "Sign out",
        ).map { page.onNode(hasText(it)).performScrollTo().assertIsDisplayed() }
        inOrder.first().performScrollTo()
        val tops = inOrder.map { it.getUnclippedBoundsInRoot().top }
        assertEquals(tops.sorted(), tops)
        for (choice in HeardFrom.entries) button(choice.label).performScrollTo().assertIsDisplayed()
    }

    @Test fun `your starter picture is named`() {
        show()
        page.onNode(SemanticsMatcher("names a drawing") { node ->
            node.config.getOrElse(SemanticsProperties.ContentDescription) { listOf() }.any { Regex("[A-Z][a-z ]+ on [a-z]+").matches(it) }
        }).assertIsDisplayed()
    }

    @Test fun `the cursor goes to the name when it's empty, else to the username`() {
        show()
        field("Your name").assertIsFocused()
    }

    @Test fun `with a name, it goes to the username`() {
        service.me = Me("Sam Reed", "sam")
        show()
        field("Username").assertIsFocused()
    }

    @Test fun `the keyboard's own buttons go on and save`() {
        show()
        field("Your name").performTextInput("Sam Reed")
        field("Your name").performImeAction()
        field("Username").assertIsFocused().performTextReplacement("sam_reed")
        field("Username").performImeAction()
        page.waitForIdle()
        assertTrue("completeProfile sam_reed, Sam Reed" in service.asked)
        assertTrue(model.state.value.done)
    }

    @Test fun `Continue waits until it's loaded, and turns while it saves`() {
        val loading = CompletableDeferred<Unit>()
        val saving = CompletableDeferred<Unit>()
        service.before = { if (it == "me") loading.await() else if (it.startsWith("completeProfile")) saving.await() }
        show()
        button("Continue").assertIsNotEnabled()
        loading.complete(Unit)
        page.waitForIdle()
        button("Continue").assertIsEnabled()
        field("Your name").performTextInput("Sam Reed")
        button("Continue").performScrollTo().performClick()
        page.onNodeWithContentDescription("Continue").assertIsNotEnabled()
        saving.complete(Unit)
    }

    @Test fun `one answer at a time, and none again`() {
        show()
        button("Reddit").performScrollTo().assertIsNotSelected().performClick().assertIsSelected()
        button("A friend").performScrollTo().performClick().assertIsSelected()
        button("Reddit").assertIsNotSelected()
        button("A friend").performClick().assertIsNotSelected()
    }

    @Test fun `an error is said out loud`() {
        service.before = { if (it.startsWith("completeProfile")) throw UsernameTaken() }
        show()
        field("Your name").performTextInput("Sam Reed")
        button("Continue").performScrollTo().performClick()
        page.onNodeWithText("That username is taken.").assertIsDisplayed()
            .assert(SemanticsMatcher.expectValue(SemanticsProperties.LiveRegion, LiveRegionMode.Polite))
        field("Username").assert(hasText("sam"))
    }

    @Test fun `signing out from here`() {
        show()
        button("Sign out").performScrollTo().performClick()
        page.waitForIdle()
        assertTrue("signOut" in service.asked)
    }

    @Test fun `everything to tap is big enough`() {
        show()
        for (name in HeardFrom.entries.map { it.label } + listOf("Continue", "Sign out")) {
            val size = button(name).performScrollTo().getUnclippedBoundsInRoot().height
            assertTrue("$name is $size high", size >= 48.dp)
        }
    }

    /** A small phone, the largest text most phones have, and a keyboard over a good half of it. */
    @Test @Config(qualifiers = "w360dp-h640dp-xhdpi")
    fun `with large text and the keyboard up, everything can be reached`() {
        RuntimeEnvironment.setFontScale(2f)
        show()
        page.keyboard(300)
        for (node in listOf(field("Your name"), field("Username"), button("Somewhere else"), button("Continue"), button("Sign out"))) {
            val place = node.performScrollTo().getUnclippedBoundsInRoot()
            assertTrue("ends at ${place.bottom}", place.top >= 0.dp && place.bottom <= 341.dp)
        }
    }

    /** What's wrong stands under the answers, which is a long way below the keyboard. */
    @Test @Config(qualifiers = "w360dp-h640dp-xhdpi")
    fun `an error after the keyboard's own button comes into view`() {
        show()
        page.keyboard(300)
        field("Your name").performTextInput("Sam Reed")
        field("Username").performTextReplacement("sr")
        field("Username").performImeAction()
        page.waitForIdle()
        val place = page.onNodeWithText(Usernames.problem("Sam Reed", "sr")!!).getUnclippedBoundsInRoot()
        assertTrue("from ${place.top} to ${place.bottom}", place.top >= 0.dp && place.bottom <= 341.dp)
    }
}
