package live.bookworms.app.auth

import androidx.compose.foundation.text.input.setTextAndPlaceCursorAtEnd
import live.bookworms.app.data.BackendError
import live.bookworms.app.data.FakeBackend
import live.bookworms.app.data.Providers
import live.bookworms.app.data.SignInMethod
import live.bookworms.app.design.picture
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.shadows.ShadowLooper.idleMainLooper

@RunWith(RobolectricTestRunner::class)
class SignInPictures {
    private val service = FakeBackend().apply { switchedOn = Providers(apple = true, google = true) }
    private val model = AuthModel(service)

    private fun email() {
        model.email.setTextAndPlaceCursorAtEnd("sam@example.com")
        model.continueWithEmail()
        idleMainLooper()
    }

    @Test fun `the first step`() = picture("sign-in", glow = true) { SignInScreen(model) }

    @Test fun `a wrong password`() {
        service.method = SignInMethod.Password
        service.before = { if (it.startsWith("signIn ")) throw BackendError(400, "invalid_credentials", "") }
        email()
        model.password.setTextAndPlaceCursorAtEnd("wrong-one")
        model.signIn()
        idleMainLooper()
        picture("sign-in-password") { SignInScreen(model) }
    }

    @Test fun `the code`() {
        email()
        model.code.setTextAndPlaceCursorAtEnd("123")
        picture("sign-in-code") { SignInScreen(model) }
    }
}
