package live.bookworms.app.shell

import android.graphics.Bitmap
import android.graphics.Color
import androidx.activity.ComponentActivity
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import androidx.compose.ui.graphics.asAndroidBitmap
import androidx.compose.ui.test.captureToImage
import androidx.compose.ui.test.junit4.v2.createAndroidComposeRule
import androidx.compose.ui.test.onRoot
import coil3.ImageLoader
import coil3.SingletonImageLoader
import coil3.annotation.DelicateCoilApi
import coil3.asImage
import coil3.test.FakeImageLoaderEngine
import coil3.test.default
import live.bookworms.app.data.FakeBackend
import live.bookworms.app.data.Look
import live.bookworms.app.data.ME
import live.bookworms.app.data.copiesHere
import live.bookworms.app.design.BookWormsTheme
import live.bookworms.app.library.row
import live.bookworms.rules.PageTheme
import org.junit.After
import org.junit.Assert.assertFalse
import org.junit.Before
import org.junit.Rule
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.RuntimeEnvironment
import org.robolectric.annotation.Config
import org.robolectric.annotation.GraphicsMode

/** The covers here are all red, so a page that's red at the top is lit by a book. */
@OptIn(DelicateCoilApi::class)
@RunWith(RobolectricTestRunner::class)
@Config(qualifiers = "w411dp-h891dp-mdpi")
@GraphicsMode(GraphicsMode.Mode.NATIVE)
class CurrentReadsTest {
    @get:Rule val page = createAndroidComposeRule<ComponentActivity>()

    private val service = FakeBackend().apply { books = listOf(row("Emma", cover = "https://covers.example/emma.jpg")) }
    private val copies = copiesHere()
    private val places = Places()
    private var look by mutableStateOf(Look())
    private var theme by mutableStateOf<PageTheme?>(null)

    @Before fun answers() {
        val red = Bitmap.createBitmap(20, 30, Bitmap.Config.ARGB_8888).apply { eraseColor(Color.RED) }.asImage()
        SingletonImageLoader.setUnsafe(ImageLoader.Builder(RuntimeEnvironment.getApplication()).components { add(FakeImageLoaderEngine.Builder().default(red).build()) }.build())
        page.setContent { BookWormsTheme(look, theme) { MainScreen(service, copies, Account(ME, "sam@example.com"), places) {} } }
    }

    @After fun reset() = SingletonImageLoader.reset()

    /** At the end of the top edge, where no words are and the app's own red doesn't reach. */
    private fun lit(): Boolean {
        page.waitForIdle()
        val drawn = page.onRoot().captureToImage().asAndroidBitmap()
        val color = drawn.getPixel(drawn.width * 4 / 5, 3)
        return Color.red(color) > 60 && Color.red(color) > 2 * Color.green(color)
    }
    private fun lights() = page.waitUntil(5_000) { lit() }

    @Test fun `Home and the Library are lit by the book you're reading, and nothing else is`() {
        lights()
        page.runOnIdle { places.select(Tab.Library) }
        lights()
        page.runOnIdle { places.select(Tab.You) }
        page.waitForIdle()
        assertFalse(lit())
        page.runOnIdle { places.select(Tab.Home) }
        lights()
        page.runOnIdle { places.open(StatsKey) }
        page.waitForIdle()
        assertFalse(lit())
    }

    @Test fun `a theme of yours lights them itself`() {
        lights()
        theme = PageTheme(backdrop = "rain", accent = "sky")
        page.waitForIdle()
        assertFalse(lit())
    }

    @Test fun `with the glow off nothing's lit`() {
        lights()
        look = Look(backdropStyle = "plain")
        page.waitForIdle()
        assertFalse(lit())
    }
}
