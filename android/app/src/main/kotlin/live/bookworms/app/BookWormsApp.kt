package live.bookworms.app

import androidx.compose.foundation.layout.Box
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.ui.Modifier
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import live.bookworms.app.auth.AuthModel
import live.bookworms.app.auth.SetPasswordSheet
import live.bookworms.app.auth.SignInScreen
import live.bookworms.app.data.Backend
import live.bookworms.app.data.Session
import live.bookworms.app.design.BookWormsTheme
import live.bookworms.app.design.page

/** What the app shows: nothing until the phone knows who you are, then sign-in or your pages. */
@Composable
fun BookWormsApp(backend: Backend, auth: AuthModel) {
    val session by backend.session.collectAsStateWithLifecycle()
    val signIn by auth.state.collectAsStateWithLifecycle()
    BookWormsTheme {
        when (val now = session) {
            Session.Loading -> Box(Modifier.page())
            is Session.SignedOut -> SignInScreen(auth)
            is Session.SignedIn -> {
                Box(Modifier.page())
                if (signIn.offersPassword) SetPasswordSheet(auth, now.email)
            }
        }
    }
}
