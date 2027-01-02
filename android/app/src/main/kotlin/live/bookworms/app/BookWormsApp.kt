package live.bookworms.app

import androidx.compose.foundation.layout.Box
import androidx.compose.runtime.Composable
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.key
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalContext
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import androidx.lifecycle.viewmodel.compose.LocalViewModelStoreOwner
import androidx.lifecycle.viewmodel.compose.viewModel
import live.bookworms.app.auth.AuthModel
import live.bookworms.app.auth.SetPasswordSheet
import live.bookworms.app.auth.SignInScreen
import live.bookworms.app.auth.WelcomeModel
import live.bookworms.app.auth.WelcomeScreen
import live.bookworms.app.design.BookWormsTheme
import live.bookworms.app.design.PictureFile
import live.bookworms.app.design.page
import live.bookworms.app.design.rememberGlow
import live.bookworms.app.push.LocalAlerts
import live.bookworms.app.shell.Account
import live.bookworms.app.shell.AppModel
import live.bookworms.app.shell.MainScreen
import live.bookworms.app.shell.Phase
import live.bookworms.app.usage.CountScreen
import live.bookworms.app.usage.LocalCounts
import live.bookworms.rules.Screen

/** What the app shows, in your own look: the page alone until it knows who you are, then sign-in, setting up, or your pages. */
@Composable
fun BookWormsApp(app: BookWorms, model: AppModel, auth: AuthModel) {
    val phase by model.phase.collectAsStateWithLifecycle()
    val shown by app.themes.shown.collectAsStateWithLifecycle()
    CompositionLocalProvider(LocalCounts provides app.usage, LocalAlerts provides app.alerts) {
        BookWormsTheme(shown.look, shown.theme, rememberGlow(shown.glow)) {
            when (val now = phase) {
                Phase.Loading -> Box(Modifier.page())
                Phase.SignedOut -> {
                    CountScreen(Screen.SignIn)
                    SignInScreen(auth)
                }
                is Phase.SignedIn -> key(now.account) {
                    // Every screen's model lives as long as this account is signed in.
                    CompositionLocalProvider(LocalViewModelStoreOwner provides now.account) { Inside(app, model, auth, now.account, now.needsSetup) }
                }
            }
        }
    }
}

@Composable
private fun Inside(app: BookWorms, model: AppModel, auth: AuthModel, account: Account, needsSetup: Boolean) {
    val signIn by auth.state.collectAsStateWithLifecycle()
    if (needsSetup) {
        val context = LocalContext.current.applicationContext
        val welcome = viewModel { WelcomeModel(app.backend, account.userId, account.email, draw = { PictureFile.png(context, it) }, counts = app.usage) }
        val state by welcome.state.collectAsStateWithLifecycle()
        LaunchedEffect(state.done) { if (state.done) model.setUp() }
        CountScreen(Screen.Welcome)
        WelcomeScreen(welcome, model::signOut)
    } else {
        MainScreen(app.backend, app.copies, account, model.places, themes = app.themes, phone = app.phone, obey = app.usage::switched, signOut = model::signOut)
    }
    if (signIn.offersPassword) SetPasswordSheet(auth, account.email)
}
