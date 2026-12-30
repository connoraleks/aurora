package live.bookworms.app.shell

import androidx.compose.ui.test.hasText
import live.bookworms.app.data.FakeBackend
import live.bookworms.app.data.ME
import live.bookworms.app.data.Me
import live.bookworms.app.data.Session
import live.bookworms.app.data.copiesHere
import live.bookworms.app.design.picture
import live.bookworms.rules.PageTheme
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner

@RunWith(RobolectricTestRunner::class)
class ShellPictures {
    private val service = FakeBackend(Session.SignedIn(ME, "sam@example.com", true)).apply { me = Me("Sam Reed", "sam") }
    private val copies = copiesHere()
    private fun on(tab: Tab) = Places().apply { select(tab) }

    @Test fun `you, in a theme of your own`() =
        picture("you", theme = PageTheme(backdrop = "rain", accent = "sky", font = "rounded"), until = hasText("@sam")) { MainScreen(service, copies, Account(ME, "sam@example.com"), on(Tab.You)) {} }
}
