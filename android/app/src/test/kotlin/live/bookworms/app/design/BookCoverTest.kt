package live.bookworms.app.design

import android.graphics.Bitmap
import android.graphics.Color as Argb
import androidx.activity.ComponentActivity
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.runtime.mutableStateOf
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.asAndroidBitmap
import androidx.compose.ui.test.assertContentDescriptionEquals
import androidx.compose.ui.test.captureToImage
import androidx.compose.ui.test.getUnclippedBoundsInRoot
import androidx.compose.ui.test.junit4.v2.createAndroidComposeRule
import androidx.compose.ui.test.onNodeWithContentDescription
import androidx.compose.ui.test.onNodeWithText
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.height
import androidx.compose.ui.unit.width
import coil3.ImageLoader
import coil3.SingletonImageLoader
import coil3.annotation.DelicateCoilApi
import coil3.asImage
import coil3.intercept.Interceptor
import coil3.memory.MemoryCache
import coil3.request.SuccessResult
import coil3.test.FakeImageLoaderEngine
import coil3.test.default
import kotlinx.coroutines.CompletableDeferred
import org.junit.After
import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Before
import org.junit.Rule
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.RuntimeEnvironment

@OptIn(DelicateCoilApi::class)
@RunWith(RobolectricTestRunner::class)
class BookCoverTest {
    @get:Rule val page = createAndroidComposeRule<ComponentActivity>()

    /** Three stripes, left to right, or top to bottom when [down]. */
    private fun stripes(width: Int, height: Int, down: Boolean = false) = Bitmap.createBitmap(width, height, Bitmap.Config.ARGB_8888).apply {
        val colors = listOf(Argb.RED, Argb.GREEN, Argb.BLUE)
        for (x in 0 until width) for (y in 0 until height) setPixel(x, y, colors[if (down) y * 3 / height else x * 3 / width])
    }

    @Before fun answers() {
        val engine = FakeImageLoaderEngine.Builder()
            .intercept("https://covers.example/tall.jpg", stripes(200, 300, down = true).asImage())
            .intercept("https://covers.example/wide.jpg", stripes(600, 300).asImage())
            .intercept("https://covers.example/square.jpg", stripes(300, 300).asImage())
            .intercept("https://covers.example/thin.jpg", stripes(100, 300, down = true).asImage())
            .default { throw IllegalStateException("no such picture") }
            .build()
        SingletonImageLoader.setUnsafe(ImageLoader.Builder(RuntimeEnvironment.getApplication()).components { add(engine) }.build())
    }

    @After fun reset() = SingletonImageLoader.reset()

    private fun show(url: String?, title: String = "Piranesi", author: String? = "Susanna Clarke", width: Dp = 120.dp) {
        page.setContent { BookWormsTheme { BookCover(title, author, url, Modifier.width(width)) } }
        page.waitForIdle()
    }

    /** The color at a share of the cover's width and height. */
    private fun at(x: Float, y: Float): Int {
        val picture = page.onNodeWithContentDescription("Piranesi by Susanna Clarke").captureToImage().asAndroidBitmap()
        return picture.getPixel((picture.width * x).toInt(), (picture.height * y).toInt())
    }

    @Test fun `every cover is two by three`() {
        show("https://covers.example/wide.jpg")
        val bounds = page.onNodeWithContentDescription("Piranesi by Susanna Clarke").getUnclippedBoundsInRoot()
        assertEquals(120f, bounds.width.value, 0.6f)
        assertEquals(180f, bounds.height.value, 0.6f)
    }

    @Test fun `a cover of its shape is shown whole`() {
        show("https://covers.example/tall.jpg")
        assertEquals(listOf(Argb.RED, Argb.GREEN, Argb.BLUE), listOf(at(0.5f, 0.1f), at(0.5f, 0.5f), at(0.5f, 0.9f)))
    }

    @Test fun `a scan of the whole jacket shows its right side, the front`() {
        show("https://covers.example/wide.jpg")
        assertEquals(listOf(Argb.BLUE, Argb.BLUE, Argb.BLUE), listOf(at(0.1f, 0.5f), at(0.5f, 0.5f), at(0.9f, 0.5f)))
    }

    @Test fun `square art is shown whole, over its own blur`() {
        show("https://covers.example/square.jpg")
        assertEquals(listOf(Argb.RED, Argb.GREEN, Argb.BLUE), listOf(at(0.1f, 0.5f), at(0.5f, 0.5f), at(0.9f, 0.5f)))
        val above = at(0.5f, 0.08f)
        assertTrue("green at the middle, softer", Argb.green(above) > Argb.red(above) && Argb.green(above) in 60..235)
    }

    @Test fun `a book without a cover, or whose picture doesn't come, has a color of its own`() {
        val (top, bottom) = coverTone("Piranesi")
        val url = mutableStateOf<String?>(null)
        page.setContent { BookWormsTheme { BookCover("Piranesi", "Susanna Clarke", url.value, Modifier.width(120.dp)) } }
        for (next in listOf(null, "https://covers.example/gone.jpg")) {
            url.value = next
            page.waitForIdle()
            assertTrue("$next", near(top, at(0.8f, 0.02f)) && near(bottom, at(0.8f, 0.98f)))
        }
    }

    @Test fun `while a cover is on its way, its small file stands in for it`() {
        val small = "https://bookworms.live/covers/ol/7-M.jpg"
        val large = CompletableDeferred<Unit>()
        SingletonImageLoader.setUnsafe(
            ImageLoader.Builder(RuntimeEnvironment.getApplication()).components {
                add(Interceptor {
                    large.await()
                    SuccessResult(stripes(200, 300).asImage(), it.request)
                })
            }.build().also { it.memoryCache!![MemoryCache.Key(small)] = MemoryCache.Value(stripes(200, 300, down = true).asImage()) },
        )
        show("https://covers.openlibrary.org/b/id/7-L.jpg")
        assertEquals(listOf(Argb.RED, Argb.GREEN, Argb.BLUE), listOf(at(0.5f, 0.1f), at(0.5f, 0.5f), at(0.5f, 0.9f)))
        large.complete(Unit)
        page.waitUntil(5_000) { at(0.1f, 0.5f) == Argb.RED }
        assertEquals("Then the large one", Argb.BLUE, at(0.9f, 0.5f))
    }

    private fun words(width: Dp) {
        page.setContent { BookWormsTheme { StandIn("Piranesi", "Susanna Clarke", Modifier.size(width, width * 1.5f)) } }
    }

    @Test fun `its title and author stand on it`() {
        words(120.dp)
        page.onNodeWithText("Piranesi").assertExists()
        page.onNodeWithText("SUSANNA CLARKE").assertExists()
    }

    @Test fun `a small one leaves the author out`() {
        words(60.dp)
        page.onNodeWithText("Piranesi").assertExists()
        page.onNodeWithText("SUSANNA CLARKE").assertDoesNotExist()
    }

    @Test fun `a tiny one is only its color`() {
        words(40.dp)
        page.onNodeWithText("Piranesi").assertDoesNotExist()
    }

    @Test fun `a book without an author is called by its title`() {
        show(null, author = null)
        page.onNodeWithContentDescription("Piranesi").assertContentDescriptionEquals("Piranesi")
    }

    @Test fun `a title's color is the iPhone's`() {
        // CoverArt.tone in BookCoverView.swift: 31 times what's there, plus each letter, in 16 bits.
        assertEquals(Color.hsv(PIRANESI, 0.35f, 0.45f) to Color.hsv(PIRANESI, 0.45f, 0.14f), coverTone("Piranesi"))
        assertEquals(Color.hsv(EMOJI, 0.35f, 0.45f), coverTone("🐛 Worms").first)
    }

    @Test fun `Open Library's covers come from our own copies`() {
        assertEquals("https://bookworms.live/covers/ol/123-L.jpg", coverAddress("https://covers.openlibrary.org/b/id/123-L.jpg"))
        assertEquals("https://covers.openlibrary.org/b/isbn/123-L.jpg", coverAddress("https://covers.openlibrary.org/b/isbn/123-L.jpg"))
        assertEquals("https://covers.example/1.jpg", coverAddress("https://covers.example/1.jpg"))
    }

    @Test fun `a small cover asks for the smaller file`() {
        assertEquals("https://bookworms.live/covers/ol/123-M.jpg", coverAddress("https://covers.openlibrary.org/b/id/123-L.jpg", small = true))
        assertEquals("https://bookworms.live/covers/ol/123-S.jpg", coverAddress("https://covers.openlibrary.org/b/id/123-S.jpg", small = true))
        assertEquals("https://covers.example/1-L.jpg", coverAddress("https://covers.example/1-L.jpg", small = true))
    }

    private fun near(expected: Color, actual: Int) = listOf(expected.red to Argb.red(actual), expected.green to Argb.green(actual), expected.blue to Argb.blue(actual))
        .all { (a, b) -> kotlin.math.abs(a * 255 - b) < 6 }

    private companion object {
        const val PIRANESI = 325f
        const val EMOJI = 11f
    }
}
