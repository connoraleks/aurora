package live.bookworms.app.auth

import android.net.Uri
import androidx.compose.foundation.text.input.setTextAndPlaceCursorAtEnd
import androidx.lifecycle.SavedStateHandle
import kotlinx.coroutines.CompletableDeferred
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.ExperimentalCoroutinesApi
import kotlinx.coroutines.test.UnconfinedTestDispatcher
import kotlinx.coroutines.test.resetMain
import kotlinx.coroutines.test.setMain
import live.bookworms.app.data.BackendError
import live.bookworms.app.data.FakeBackend
import live.bookworms.app.data.Provider
import live.bookworms.app.data.Providers
import live.bookworms.app.data.Session
import live.bookworms.app.data.SignInMethod
import live.bookworms.rules.SignInWords
import org.junit.After
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Before
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner

private const val SAM = "sam@example.com"

private fun AuthModel.typeEmail(text: String) = email.setTextAndPlaceCursorAtEnd(text)
private fun AuthModel.typePassword(text: String) = password.setTextAndPlaceCursorAtEnd(text)
private fun AuthModel.typeNewPassword(text: String) = newPassword.setTextAndPlaceCursorAtEnd(text)
private fun AuthModel.typeCode(text: String) {
    code.setTextAndPlaceCursorAtEnd(text)
    codeTyped()
}

@OptIn(ExperimentalCoroutinesApi::class)
@RunWith(RobolectricTestRunner::class)
class AuthModelTest {
    private val service = FakeBackend()
    private val model by lazy { AuthModel(service) }
    private val shown get() = model.state.value

    @Before fun start() = Dispatchers.setMain(UnconfinedTestDispatcher())
    @After fun stop() = Dispatchers.resetMain()

    private fun failing(vararg answers: Exception?) {
        val left = answers.toMutableList()
        service.before = { if (it != "providers") left.removeFirstOrNull()?.let { e -> throw e } }
    }

    private fun email(address: String) {
        model.typeEmail(address)
        model.continueWithEmail()
    }

    private fun asked() = service.asked.filter { it != "providers" }

    // The address

    @Test fun `an address is trimmed and in small letters`() {
        email("  Sam@Example.com \n")
        assertEquals(listOf("signInMethod $SAM", "sendCode $SAM"), asked())
        assertEquals(Step.Code(SAM), shown.step)
    }

    @Test fun `a mistyped address is called that, and nothing is asked`() {
        email("sam@example")
        assertEquals(SignInWords.BAD_EMAIL, shown.error)
        assertEquals(emptyList<String>(), asked())
        assertEquals(Step.Email, shown.step)
    }

    @Test fun `without an @ there is nothing to go on with`() {
        model.typeEmail("sam")
        assertFalse(model.canContinue)
        email("sam")
        assertNull(shown.error)
        model.typeEmail("sam@")
        assertTrue(model.canContinue)
    }

    @Test fun `a lookup that fails once is tried again`() {
        failing(BackendError(500, "", "broken"))
        email(SAM)
        assertEquals(listOf("signInMethod $SAM", "signInMethod $SAM", "sendCode $SAM"), asked())
        assertNull(shown.error)
    }

    @Test fun `a lookup that fails twice says so and sends no code`() {
        failing(BackendError(500, "", "broken"), BackendError(null, "offline", ""))
        email(SAM)
        assertEquals("Couldn't check that email. Try again in a moment.", shown.error)
        assertFalse(asked().any { it.startsWith("sendCode") })
        assertEquals(Step.Email, shown.step)
        assertFalse(shown.working)
    }

    @Test fun `an account with a password is asked for it, and sent nothing`() {
        service.method = SignInMethod.Password
        email(SAM)
        assertEquals(Step.Password(SAM), shown.step)
        assertEquals(listOf("signInMethod $SAM"), asked())
    }

    @Test fun `a code that can't be sent keeps you on the first step`() {
        failing(null, BackendError(500, "unexpected_failure", "Error sending magic link email"))
        email(SAM)
        assertEquals(SignInWords.EMAIL_NOT_SENT, shown.error)
        assertEquals(Step.Email, shown.step)
    }

    // The code

    @Test fun `six digits send themselves, once`() {
        email(SAM)
        "123456".indices.forEach { model.typeCode("123456".take(it + 1)) }
        assertEquals(1, asked().count { it == "verify $SAM" })
        assertTrue(service.session.value is Session.SignedIn)
    }

    @Test fun `the box takes digits only, and six at most`() {
        failing(null, null, BackendError(403, "otp_expired", ""))
        email(SAM)
        model.typeCode("12a 3")
        assertEquals("123", model.code.text.toString())
        val answer = CompletableDeferred<Unit>()
        service.before = { answer.await() }
        model.typeCode("Your code is 654321789")
        assertEquals("654321", model.code.text.toString())
        model.typeCode("654321")
        assertEquals(1, asked().count { it == "verify $SAM" })
    }

    @Test fun `a wrong code empties the box and says so`() {
        failing(null, null, BackendError(403, "otp_expired", "Token has expired or is invalid"))
        email(SAM)
        model.typeCode("123456")
        assertEquals("", model.code.text.toString())
        assertEquals(SignInWords.BAD_CODE, shown.error)
        assertEquals(Step.Code(SAM), shown.step)
        model.typeCode("123456")
        assertTrue(service.session.value is Session.SignedIn)
    }

    @Test fun `no connection doesn't blame the code`() {
        failing(null, null, BackendError(null, "offline", ""))
        email(SAM)
        model.typeCode("123456")
        assertEquals(SignInWords.OFFLINE, shown.error)
    }

    @Test fun `a new code empties the box`() {
        email(SAM)
        model.typeCode("12")
        model.sendCode()
        assertEquals("", model.code.text.toString())
        assertEquals(2, asked().count { it == "sendCode $SAM" })
    }

    // The password

    @Test fun `a wrong password empties the box and keeps the step`() {
        service.method = SignInMethod.Password
        failing(null, BackendError(400, "invalid_credentials", "Invalid login credentials"))
        email(SAM)
        model.typePassword("wrong-one")
        model.signIn()
        assertEquals("", model.password.text.toString())
        assertEquals(SignInWords.BAD_PASSWORD, shown.error)
        assertEquals(Step.Password(SAM), shown.step)
    }

    @Test fun `an empty password asks nothing`() {
        service.method = SignInMethod.Password
        email(SAM)
        model.signIn()
        assertEquals(1, asked().size)
    }

    @Test fun `a forgotten password gets a code instead`() {
        service.method = SignInMethod.Password
        email(SAM)
        model.sendCode()
        assertEquals(Step.Code(SAM), shown.step)
    }

    @Test fun `changing the address starts over with it still there`() {
        service.method = SignInMethod.Password
        failing(null, BackendError(400, "invalid_credentials", ""))
        email(SAM)
        model.typePassword("wrong-one")
        model.signIn()
        model.changeEmail()
        assertEquals(Step.Email, shown.step)
        assertEquals(SAM, model.email.text.toString())
        assertEquals("", model.password.text.toString())
        assertNull(shown.error)
    }

    @Test fun `a second tap while one is going does nothing`() {
        val answer = CompletableDeferred<Unit>()
        service.before = { if (it != "providers") answer.await() }
        email(SAM)
        model.continueWithEmail()
        assertTrue(shown.working)
        assertFalse(model.canContinue)
        model.open(Provider.Google)
        assertEquals(1, asked().size)
        answer.complete(Unit)
        assertFalse(shown.working)
    }

    // Adding a password

    @Test fun `after a code, somebody without a password is offered one`() {
        email(SAM)
        model.typeCode("123456")
        assertTrue(shown.offersPassword)
    }

    @Test fun `after a code, somebody who has one isn't`() {
        service.hasPassword = true
        service.method = SignInMethod.Password
        email(SAM)
        model.sendCode()
        model.typeCode("123456")
        assertFalse(shown.offersPassword)
    }

    @Test fun `after a password, nothing is offered`() {
        service.method = SignInMethod.Password
        email(SAM)
        model.typePassword("right-one")
        model.signIn()
        assertFalse(shown.offersPassword)
    }

    @Test fun `not now isn't asked again for that sign-in`() {
        email(SAM)
        model.typeCode("123456")
        model.notNow()
        assertFalse(shown.offersPassword)
        service.signedInAs()
        assertFalse(shown.offersPassword)
    }

    private fun offered(answer: Exception? = null): AuthModel {
        email(SAM)
        model.typeCode("123456")
        failing(answer)
        return model
    }

    @Test fun `a password is saved and the offer closes`() {
        offered().apply { typeNewPassword("a long one"); savePassword() }
        assertTrue("setPassword" in asked())
        assertFalse(shown.offersPassword)
        assertEquals("", model.newPassword.text.toString())
    }

    @Test fun `fewer than eight letters can't be saved`() {
        offered().apply { typeNewPassword("1234567") }
        assertFalse(model.canSavePassword)
        model.savePassword()
        assertFalse("setPassword" in asked())
        model.typeNewPassword("12345678")
        assertTrue(model.canSavePassword)
    }

    @Test fun `a common password says to pick another`() {
        offered(BackendError(422, BackendError.WEAK_PASSWORD, "Password is known to be weak")).apply { typeNewPassword("password1"); savePassword() }
        assertEquals("Pick a less common password.", shown.passwordError)
        assertTrue(shown.offersPassword)
    }

    @Test fun `the same password as before is already saved`() {
        offered(BackendError(422, BackendError.SAME_PASSWORD, "New password should be different")).apply { typeNewPassword("the same one"); savePassword() }
        assertFalse(shown.offersPassword)
    }

    @Test fun `any other failure stays and says so`() {
        offered(BackendError(null, "offline", "")).apply { typeNewPassword("a long one"); savePassword() }
        assertEquals(SignInWords.OFFLINE, shown.passwordError)
        assertTrue(shown.offersPassword)
        assertFalse(shown.working)
    }

    // Google and Apple

    @Test fun `only what the service has switched on is offered`() {
        assertEquals(Providers(), shown.providers)
        service.switchedOn = Providers(google = true)
        assertEquals(Providers(google = true), AuthModel(service).state.value.providers)
    }

    @Test fun `not knowing which are on offers none, without an error`() {
        service.before = { throw BackendError(null, "offline", "") }
        assertEquals(Providers(), shown.providers)
        assertNull(shown.error)
    }

    @Test fun `the browser opens, and saying no there says so`() {
        model.open(Provider.Google)
        assertEquals(listOf("openProvider Google"), asked())
        assertFalse(shown.working)
        failing(BackendError(400, BackendError.CANCELED, ""))
        model.returned(Uri.parse("aurora://auth-callback?error=access_denied"))
        assertEquals(SignInWords.CANCELED, shown.error)
    }

    @Test fun `coming back from the browser signs in`() {
        model.returned(Uri.parse("aurora://auth-callback?code=abc"))
        assertTrue(service.session.value is Session.SignedIn)
        assertFalse(shown.offersPassword)
    }

    @Test fun `a link that comes while something is going isn't lost`() {
        val answer = CompletableDeferred<Unit>()
        service.before = { if (it.startsWith("openProvider")) answer.await() }
        model.open(Provider.Google)
        model.returned(Uri.parse("aurora://auth-callback?code=abc"))
        assertEquals(listOf("openProvider Google"), asked())
        answer.complete(Unit)
        assertTrue(service.session.value is Session.SignedIn)
    }

    // Around it

    @Test fun `a sign-in the service ended says why you're here`() {
        service.session.value = Session.SignedOut(ended = true)
        assertTrue(shown.wasEnded)
        email(SAM)
        model.typeCode("123456")
        assertFalse(shown.wasEnded)
        service.session.value = Session.SignedOut()
        assertFalse(shown.wasEnded)
    }

    @Test fun `signing out leaves nothing of the last person in the boxes`() {
        email(SAM)
        model.typeCode("123456")
        service.session.value = Session.SignedOut()
        assertEquals(Step.Email, shown.step)
        assertEquals(listOf("", "", "", ""), listOf(model.email.text.toString(), model.password.text.toString(), model.code.text.toString(), model.newPassword.text.toString()))
        assertFalse(shown.offersPassword)
    }

    /** Fetching the code from the mail app is when a phone short of memory closes this one. */
    @Test fun `the code step is still there after the phone closed the app`() {
        val kept = SavedStateHandle()
        AuthModel(service, kept).apply { typeEmail(SAM); continueWithEmail() }
        val again = AuthModel(service, kept)
        assertEquals(Step.Code(SAM), again.state.value.step)
        assertEquals(SAM, again.email.text.toString())
        again.typeCode("123456")
        assertTrue(service.session.value is Session.SignedIn)
    }

    @Test fun `the password is never put away with it`() {
        service.method = SignInMethod.Password
        val kept = SavedStateHandle()
        AuthModel(service, kept).apply { typeEmail(SAM); continueWithEmail(); typePassword("right-one") }
        assertFalse(kept.keys().any { kept.get<Any?>(it).toString().contains("right-one") })
    }
}
