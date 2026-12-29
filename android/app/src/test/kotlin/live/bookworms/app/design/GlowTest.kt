package live.bookworms.app.design

import android.graphics.Bitmap
import android.graphics.Color
import androidx.activity.ComponentActivity
import androidx.compose.runtime.mutableStateOf
import androidx.compose.ui.test.junit4.v2.createAndroidComposeRule
import androidx.lifecycle.Lifecycle
import coil3.ImageLoader
import coil3.SingletonImageLoader
import coil3.annotation.DelicateCoilApi
import coil3.asImage
import coil3.test.FakeImageLoaderEngine
import coil3.test.default
import live.bookworms.app.data.GlowBook
import org.junit.After
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Before
import org.junit.Rule
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.RuntimeEnvironment

@OptIn(DelicateCoilApi::class)
@RunWith(RobolectricTestRunner::class)
class GlowTest {
    @get:Rule val page = createAndroidComposeRule<ComponentActivity>()

    private val red = Bitmap.createBitmap(20, 30, Bitmap.Config.ARGB_8888).apply { eraseColor(Color.RED) }.asImage()
    private val books = mutableStateOf(emptyList<GlowBook>())
    private var art: GlowArt? = null

    private fun answer(connected: Boolean) {
        val engine = FakeImageLoaderEngine.Builder().apply {
            if (connected) default(red) else default { throw IllegalStateException("no connection") }
        }.build()
        SingletonImageLoader.setUnsafe(ImageLoader.Builder(RuntimeEnvironment.getApplication()).components { add(engine) }.build())
    }

    @Before fun show() {
        answer(connected = true)
        page.setContent { art = rememberGlow(books.value) }
    }

    @After fun reset() = SingletonImageLoader.reset()

    /** The first book's color, once it's there. */
    private fun top(until: (Int) -> Boolean) = page.waitUntil(5000) {
        page.waitForIdle()
        art?.top?.let { until(it.getPixel(it.width / 2, 2)) } == true
    }

    private val isRed = { color: Int -> Color.red(color) > 200 && Color.green(color) < 50 }

    @Test fun `without books there is nothing to wait for`() {
        page.waitForIdle()
        assertNull(art)
    }

    @Test fun `a book lights the page with its cover`() {
        books.value = listOf(GlowBook("1", "Piranesi", "https://covers.example/1.jpg"))
        top(isRed)
        assertTrue(art!!.shelf.isNotEmpty())
    }

    @Test fun `a book without a cover keeps its place, in its own color`() {
        books.value = listOf(GlowBook("1", "Piranesi"), GlowBook("2", "Circe", "https://covers.example/2.jpg"))
        top { !isRed(it) }
    }

    @Test fun `a cover that didn't come is asked for again when you're back`() {
        answer(connected = false)
        books.value = listOf(GlowBook("1", "Piranesi", "https://covers.example/1.jpg"))
        top { !isRed(it) }
        answer(connected = true)
        page.activityRule.scenario.moveToState(Lifecycle.State.CREATED)
        page.activityRule.scenario.moveToState(Lifecycle.State.RESUMED)
        top(isRed)
    }
}
