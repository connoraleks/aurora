package live.bookworms.app.friends

import androidx.compose.material3.Text
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.text.font.FontFamily
import androidx.core.view.WindowCompat
import live.bookworms.app.data.Look
import live.bookworms.app.design.BookWormsTheme
import live.bookworms.app.design.Dress
import live.bookworms.app.design.GlowArt
import live.bookworms.app.design.Theme
import live.bookworms.app.design.dress
import live.bookworms.rules.Mode
import live.bookworms.rules.PageTheme
import live.bookworms.rules.ProfileSpace
import live.bookworms.rules.SpaceBook
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertSame
import org.junit.Assert.assertTrue
import org.junit.Test

private val ROSE = PageTheme(accent = "rose", font = "mono")
private val SAGE = PageTheme(accent = "sage", font = "rounded")

/** A pale page, whatever the phone is in. */
private val PALE = PageTheme(backdrop = "custom", backdropColor = "#f3e9d8")

class PageLookTest : OnPeople() {
    private var look by mutableStateOf(Look())
    private var yours by mutableStateOf<PageTheme?>(SAGE)
    private var space by mutableStateOf<ProfileSpace?>(null)
    private var already by mutableStateOf(false)
    private var open by mutableStateOf(true)
    private lateinit var around: Dress
    private lateinit var worn: Dress
    private var glow: GlowArt? = null
    private val kept = mutableSetOf<Any>()

    private fun page() = page.setContent {
        BookWormsTheme(look, yours) {
            around = Theme.dress
            if (open) Worn(space, already) {
                worn = Theme.dress
                glow = Theme.glow
                kept += remember { Any() }
                Text("Here")
            }
        }
    }

    private fun now(change: () -> Unit = {}) {
        page.runOnIdle(change)
        page.waitForIdle()
    }

    private val lightBars get() = WindowCompat.getInsetsController(page.activity.window, page.activity.window.decorView).run { isAppearanceLightStatusBars to isAppearanceLightNavigationBars }

    @Test fun `it's yours until their theme is known, and then theirs, and nothing around it`() {
        page()
        now()
        assertEquals(dress(SAGE, Mode.Night), worn)
        now { space = ProfileSpace(theme = ROSE) }
        assertEquals(dress(ROSE, Mode.Night), worn)
        assertEquals(FontFamily.Monospace, worn.headings)
        assertEquals(dress(SAGE, Mode.Night), around)
        assertEquals("What was open on it stays.", 1, kept.size)
    }

    @Test fun `somebody in the app's own look has that, not yours`() {
        space = ProfileSpace()
        page()
        now()
        assertEquals(dress(null, Mode.Night), worn)
        assertNull(glow)
    }

    @Test fun `their page keeps to Night or Paper as you do`() {
        space = ProfileSpace(theme = ROSE)
        page()
        now { look = Look("paper") }
        assertEquals(dress(ROSE, Mode.Paper), worn)
    }

    @Test fun `their books light it`() {
        space = ProfileSpace(theme = PageTheme(backdrop = "cover"), topBooks = listOf(SpaceBook("emma", "Emma")))
        page()
        now()
        assertNotNull(glow)
    }

    @Test fun `what the app wears already isn't put on again`() {
        space = ProfileSpace(theme = ROSE)
        already = true
        page()
        now()
        assertSame(around, worn)
    }

    @Test fun `the phone's bars show on a pale page, and are yours again after it`() {
        page()
        now()
        assertEquals(false to false, lightBars)
        now { space = ProfileSpace(theme = PALE) }
        assertEquals(true to true, lightBars)
        // Something of yours changed meanwhile.
        now { yours = ROSE }
        assertEquals(true to true, lightBars)
        now { open = false }
        assertEquals(false to false, lightBars)
    }

    @Test fun `and on a dark one`() {
        look = Look("paper")
        space = ProfileSpace(theme = PageTheme(backdrop = "custom", backdropColor = "#1b2a1f"))
        page()
        now()
        assertFalse(lightBars.first)
        now { space = ProfileSpace() }
        assertTrue(lightBars.first)
    }
}
