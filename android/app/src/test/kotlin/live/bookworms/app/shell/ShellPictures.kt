package live.bookworms.app.shell

import androidx.compose.ui.test.hasText
import java.io.File
import live.bookworms.app.data.FakeBackend
import live.bookworms.app.data.ME
import live.bookworms.app.data.Me
import live.bookworms.app.data.SavedCopies
import live.bookworms.app.data.Session
import live.bookworms.app.design.picture
import live.bookworms.rules.PageTheme
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.RuntimeEnvironment

@RunWith(RobolectricTestRunner::class)
class ShellPictures {
    private val service = FakeBackend(Session.SignedIn(ME, "sam@example.com", true)).apply { me = Me("Sam Reed", "sam") }
    private val copies = SavedCopies(File(RuntimeEnvironment.getApplication().cacheDir, "copies"))
    private fun on(tab: Tab) = Places().apply { select(tab) }

    @Test fun home() = picture("home") { MainScreen(service, copies, Account(ME, "sam@example.com"), on(Tab.Home)) {} }

    @Test fun `you, in a theme of your own`() =
        picture("you", theme = PageTheme(backdrop = "rain", accent = "sky", font = "rounded"), until = hasText("@sam")) { MainScreen(service, copies, Account(ME, "sam@example.com"), on(Tab.You)) {} }
}
