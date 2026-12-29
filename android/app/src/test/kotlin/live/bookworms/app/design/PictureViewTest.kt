package live.bookworms.app.design

import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.graphics.Color as Argb
import androidx.activity.ComponentActivity
import androidx.compose.foundation.layout.size
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.asAndroidBitmap
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.test.assertContentDescriptionEquals
import androidx.compose.ui.test.captureToImage
import androidx.compose.ui.test.junit4.v2.createAndroidComposeRule
import androidx.compose.ui.test.onNodeWithContentDescription
import androidx.compose.ui.test.onNodeWithTag
import androidx.compose.ui.test.onNodeWithText
import androidx.compose.ui.unit.dp
import coil3.ImageLoader
import coil3.SingletonImageLoader
import coil3.annotation.DelicateCoilApi
import coil3.asImage
import coil3.test.FakeImageLoaderEngine
import coil3.test.default
import kotlinx.coroutines.runBlocking
import live.bookworms.rules.ReadyPicture
import live.bookworms.rules.StarterPicture
import org.junit.After
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Before
import org.junit.Rule
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.RuntimeEnvironment

private val TEAL = Argb.parseColor("#2c7a77")

@OptIn(DelicateCoilApi::class)
@RunWith(RobolectricTestRunner::class)
class PictureViewTest {
    @get:Rule val page = createAndroidComposeRule<ComponentActivity>()

    @Before fun answers() {
        val photo = Bitmap.createBitmap(300, 100, Bitmap.Config.ARGB_8888).apply { eraseColor(Argb.RED) }
        val engine = FakeImageLoaderEngine.Builder()
            .intercept("https://pictures.example/jane.png", photo.asImage())
            .default { throw IllegalStateException("no such picture") }
            .build()
        SingletonImageLoader.setUnsafe(ImageLoader.Builder(RuntimeEnvironment.getApplication()).components { add(engine) }.build())
    }

    @After fun reset() = SingletonImageLoader.reset()

    private fun file(picture: ReadyPicture) = runBlocking { PictureFile.png(RuntimeEnvironment.getApplication(), picture) }
    private fun Bitmap.colors() = (0 until width step 4).flatMap { x -> (0 until height step 4).map { y -> getPixel(x, y) } }.toSet()

    @Test fun `the saved file is a full square of 512, with nothing see-through`() {
        val bytes = file(ReadyPicture("cat", "teal"))
        assertEquals(listOf(0x89, 'P'.code, 'N'.code, 'G'.code), bytes.take(4).map { it.toInt() and 0xFF })
        val saved = BitmapFactory.decodeByteArray(bytes, 0, bytes.size)
        assertEquals(512 to 512, saved.width to saved.height)
        assertEquals(TEAL, saved.getPixel(0, 0))
        assertEquals(TEAL, saved.getPixel(511, 0))
        assertTrue(saved.colors().all { Argb.alpha(it) == 255 })
    }

    @Test fun `every drawing is there in every color`() {
        val backs = mutableSetOf<Int>()
        for (picture in StarterPicture.pictures) for (color in StarterPicture.colors) {
            val bytes = file(ReadyPicture(picture, color))
            val saved = BitmapFactory.decodeByteArray(bytes, 0, bytes.size)
            backs += saved.getPixel(256, 2)
            assertTrue("$picture on $color", saved.colors().size > 5)
        }
        assertEquals(StarterPicture.colors.size, backs.size)
    }

    @Test fun `it says what it is`() {
        page.setContent { BookWormsTheme { PictureView(ReadyPicture("lamp", "moss"), Modifier.size(80.dp)) } }
        page.onNodeWithContentDescription("Reading lamp on moss").assertContentDescriptionEquals("Reading lamp on moss")
    }

    @Test fun `it is round on the page`() {
        page.setContent { BookWormsTheme { PictureView(ReadyPicture("cat", "teal"), Modifier.size(80.dp)) } }
        val shown = page.onNodeWithContentDescription("Cat on teal").captureToImage().asAndroidBitmap()
        assertFalse(shown.getPixel(1, 1) == TEAL)
        assertEquals(TEAL, shown.getPixel(shown.width / 2, 4))
    }

    // Somebody's saved picture

    private fun avatar(url: String?, name: String): Bitmap {
        page.setContent { BookWormsTheme { Avatar(url, name, Modifier.size(80.dp).testTag("avatar")) } }
        page.waitForIdle()
        return page.onNodeWithTag("avatar").captureToImage().asAndroidBitmap()
    }

    @Test fun `a photo fills the circle, whatever its shape`() {
        val shown = avatar("https://pictures.example/jane.png", "Jane")
        for ((x, y) in listOf(0.5f to 0.1f, 0.1f to 0.5f, 0.5f to 0.5f)) assertEquals(Argb.RED, shown.getPixel((shown.width * x).toInt(), (shown.height * y).toInt()))
        assertFalse(shown.getPixel(1, 1) == Argb.RED)
    }

    @Test fun `without one, or when it can't load, the first letter stands in`() {
        avatar("https://pictures.example/gone.png", "jane doe")
        page.onNodeWithText("J", useUnmergedTree = true).assertExists()
    }

    @Test fun `no name yet is a question mark, and an emoji stays whole`() {
        assertEquals("?", initial("  "))
        assertEquals("🐛", initial("🐛 Worm"))
        assertEquals("É", initial("élise"))
    }
}
