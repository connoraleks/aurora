package live.bookworms.app.auth

import androidx.compose.ui.autofill.ContentType
import androidx.compose.ui.semantics.LiveRegionMode
import androidx.compose.ui.semantics.SemanticsProperties
import androidx.compose.ui.semantics.getOrNull
import androidx.compose.ui.test.SemanticsMatcher
import androidx.compose.ui.test.assert
import androidx.compose.ui.test.assertCountEquals
import androidx.compose.ui.test.assertIsDisplayed
import androidx.compose.ui.test.assertIsEnabled
import androidx.compose.ui.test.assertIsFocused
import androidx.compose.ui.test.assertIsNotEnabled
import androidx.compose.ui.test.getUnclippedBoundsInRoot
import androidx.compose.ui.test.hasClickAction
import androidx.compose.ui.test.hasSetTextAction
import androidx.compose.ui.test.hasText
import androidx.compose.ui.test.onAllNodesWithText
import androidx.compose.ui.test.onNodeWithText
import androidx.compose.ui.test.performClick
import androidx.compose.ui.test.performImeAction
import androidx.compose.ui.test.performScrollTo
import androidx.compose.ui.test.performTextInput
import androidx.compose.ui.unit.dp
import androidx.activity.ComponentActivity
import androidx.compose.ui.test.junit4.v2.createAndroidComposeRule
import live.bookworms.app.data.BackendError
import live.bookworms.app.data.FakeBackend
import live.bookworms.app.data.Providers
import live.bookworms.app.data.Session
import live.bookworms.app.data.SignInMethod
import live.bookworms.app.design.BookWormsTheme
import live.bookworms.app.design.everyTargetIsBigEnough
import live.bookworms.app.design.heard
import live.bookworms.rules.SignInWords
import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Rule
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.RuntimeEnvironment
import org.robolectric.annotation.Config

private const val SAM = "sam@example.com"

@RunWith(RobolectricTestRunner::class)
@Config(qualifiers = "w411dp-h891dp-xhdpi")
class SignInScreenTest {
    @get:Rule val page = createAndroidComposeRule<ComponentActivity>()

    private val service = FakeBackend()
    private val model by lazy { AuthModel(service) }

    private fun show() = page.setContent { BookWormsTheme { SignInScreen(model) } }

    private fun field(name: String) = page.onNode(hasSetTextAction() and hasText(name))
    private fun button(name: String) = page.onNode(hasClickAction() and hasText(name))
    private fun fills(type: ContentType) = SemanticsMatcher("fills in $type") { it.config.getOrNull(SemanticsProperties.ContentType) == type }

    private fun toCode() {
        field("Email").performTextInput(SAM)
        button("Continue").performClick()
    }

    private fun toPassword() {
        service.method = SignInMethod.Password
        toCode()
    }

    @Test fun `TalkBack is told what a box is for, empty and full`() {
        show()
        fun boxes() = page.activity.heard().all.filter { it.kind == "android.widget.EditText" }.map { box -> box.inside.flatMap { it.all }.mapNotNull { it.text } }
        page.waitForIdle()
        assertEquals(listOf(listOf("Email")), boxes())
        field("Email").performTextInput("a.very.long.address.that.fills.the.whole.box.and.then.some.more@example.com")
        page.waitForIdle()
        assertEquals(listOf(listOf("Email")), boxes())
    }

    @Test fun `the first step says and asks what the iPhone's does`() {
        show()
        for (words in listOf("Book Worms", "Welcome in", "Sign in or create an account.",
            "By continuing you agree to the Terms of Use and Privacy Policy. No abusive or objectionable content.")) {
            page.onNodeWithText(words).assertIsDisplayed()
        }
        button("Continue").assertIsNotEnabled()
        field("Email").performTextInput(SAM)
        button("Continue").assertIsEnabled()
        page.onAllNodesWithText("or").assertCountEquals(0)
    }

    @Test fun `everything to tap is big enough on every step`() {
        service.switchedOn = Providers(google = true, apple = true)
        show()
        page.everyTargetIsBigEnough()
        toPassword()
        page.waitForIdle()
        page.everyTargetIsBigEnough()
    }

    @Test fun `everything to tap is big enough on the code's step`() {
        show()
        toCode()
        page.waitForIdle()
        page.everyTargetIsBigEnough()
    }

    @Test fun `Apple and Google come only when they're switched on, above the address`() {
        service.switchedOn = Providers(google = true)
        show()
        button("Continue with Google").assertIsDisplayed()
        page.onAllNodesWithText("Continue with Apple").assertCountEquals(0)
        assertTrue(button("Continue with Google").getUnclippedBoundsInRoot().bottom < field("Email").getUnclippedBoundsInRoot().top)
        button("Continue with Google").performClick()
        assertTrue("openProvider Google" in service.asked)
    }

    @Test fun `both of them, Apple first`() {
        service.switchedOn = Providers(apple = true, google = true)
        show()
        assertTrue(button("Continue with Apple").getUnclippedBoundsInRoot().bottom < button("Continue with Google").getUnclippedBoundsInRoot().top)
        page.onNodeWithText("or").assertIsDisplayed()
    }

    @Test fun `the code step`() {
        show()
        toCode()
        page.onNodeWithText("Check your email").assertIsDisplayed()
        page.onNodeWithText("We sent a 6-digit code to $SAM.").assertIsDisplayed()
        button("Send a new code").assertIsDisplayed()
        field("6-digit code").assertIsFocused().performTextInput("123456")
        page.waitForIdle()
        assertTrue(service.session.value is Session.SignedIn)
    }

    @Test fun `the password step`() {
        show()
        toPassword()
        page.onNodeWithText("Welcome back").assertIsDisplayed()
        page.onNodeWithText(SAM).assertIsDisplayed()
        button("Sign in").assertIsNotEnabled()
        field("Password").assertIsFocused().performTextInput("right-one")
        field("Password").assert(SemanticsMatcher.expectValue(SemanticsProperties.IsPasswordObfuscated, true))
        field("Password").performImeAction()
        assertTrue("signIn $SAM" in service.asked)
    }

    @Test fun `a forgotten password, and another address`() {
        show()
        toPassword()
        button("Forgot it? Email me a code").performClick()
        page.onNodeWithText("Check your email").assertIsDisplayed()
        button("Change").performClick()
        page.onNodeWithText("Welcome in").assertIsDisplayed()
        field("Email").assert(hasText(SAM))
    }

    @Test fun `the phone knows what each box is for`() {
        show()
        field("Email").assert(fills(AddressContent))
        toCode()
        field("6-digit code").assert(fills(ContentType.SmsOtpCode))
        button("Change").performClick()
        service.method = SignInMethod.Password
        button("Continue").performClick()
        field("Password").assert(fills(ContentType.Password))
    }

    @Test fun `an error is said out loud`() {
        show()
        field("Email").performTextInput("sam@example")
        button("Continue").performClick()
        page.onNodeWithText(SignInWords.BAD_EMAIL).assertIsDisplayed()
            .assert(SemanticsMatcher.expectValue(SemanticsProperties.LiveRegion, LiveRegionMode.Polite))
    }

    @Test fun `why you're here when the service ended it`() {
        service.session.value = Session.SignedOut(ended = true)
        show()
        page.onNodeWithText("You were signed out. Sign in again to go on.").assertIsDisplayed()
    }

    /** A small phone, the largest text most phones have, and a keyboard over a good half of it. */
    @Test @Config(qualifiers = "w360dp-h640dp-xhdpi")
    fun `with large text and the keyboard up, the box and its button can be reached`() {
        RuntimeEnvironment.setFontScale(2f)
        service.switchedOn = Providers(apple = true, google = true)
        show()
        page.keyboard(300)
        reach("Email", "Continue")
        toCode()
        reach("6-digit code", "Continue")
        button("Change").performScrollTo().performClick()
        service.method = SignInMethod.Password
        button("Continue").performScrollTo().performClick()
        reach("Password", "Sign in")
    }

    private fun reach(name: String, action: String) {
        for (node in listOf(field(name), button(action))) {
            val place = node.performScrollTo().getUnclippedBoundsInRoot()
            assertTrue("$name / $action ends at ${place.bottom}", place.top >= 0.dp && place.bottom <= 341.dp)
        }
    }

    // Adding a password

    @Test fun `the offer of a password`() {
        service.signedInAs()
        page.setContent { BookWormsTheme { SetPasswordSheet(model, SAM) } }
        page.onNodeWithText("Add a password?").assertIsDisplayed()
        page.onNodeWithText("Sign in faster next time, on any device.").assertIsDisplayed()
        page.onNodeWithText(SAM).assertIsDisplayed()
        button("Save password").assertIsNotEnabled()
        field("New password (at least 8 characters)").assert(fills(ContentType.NewPassword)).performTextInput("a long one")
        button("Save password").performClick()
        assertTrue("setPassword" in service.asked)
    }

    @Test fun `not now closes it, and a weak one is said`() {
        service.signedInAs()
        service.before = { if (it == "setPassword") throw BackendError(422, BackendError.WEAK_PASSWORD, "") }
        page.setContent { BookWormsTheme { SetPasswordSheet(model, SAM) } }
        field("New password (at least 8 characters)").performTextInput("password1")
        button("Save password").performClick()
        page.onNodeWithText("Pick a less common password.").assertIsDisplayed()
        button("Not now").performClick()
        assertEquals("", model.newPassword.text.toString())
    }
}
