package live.bookworms.app.design

import android.content.Context
import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.graphics.Canvas
import android.graphics.Color
import android.graphics.Paint
import android.media.ExifInterface
import android.net.Uri
import java.io.File
import kotlinx.coroutines.runBlocking
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.RuntimeEnvironment
import org.robolectric.annotation.GraphicsMode

/** A photo to be your picture. */
@RunWith(RobolectricTestRunner::class)
@GraphicsMode(GraphicsMode.Mode.NATIVE)
class PhonePhotosTest {
    private val context: Context = RuntimeEnvironment.getApplication()
    private val file = File(context.cacheDir, "me.png")

    /** Red, green and blue from left to right. */
    private fun photo(width: Int, height: Int, format: Bitmap.CompressFormat = Bitmap.CompressFormat.PNG) {
        val image = Bitmap.createBitmap(width, height, Bitmap.Config.ARGB_8888)
        for ((i, color) in listOf(Color.RED, Color.GREEN, Color.BLUE).withIndex()) Canvas(image).drawRect(width * i / 3f, 0f, width * (i + 1) / 3f, height.toFloat(), Paint().apply { this.color = color })
        file.outputStream().use { image.compress(format, 95, it) }
    }

    private fun picked() = runBlocking { PhonePhotos.square(context).open(Uri.fromFile(file)) }
    private fun sent(): Bitmap = picked()!!.jpeg.let { BitmapFactory.decodeByteArray(it, 0, it.size) }
    private fun Bitmap.near(color: Int, x: Int, y: Int) = getPixel(x, y).let { dot -> listOf(Color::red, Color::green, Color::blue).all { Math.abs(it(dot) - it(color)) < 40 } }

    @Test fun `a photo is cut square from its middle`() {
        photo(3000, 1000)
        val sent = sent()
        assertEquals(512 to 512, sent.width to sent.height)
        assertTrue(sent.near(Color.GREEN, 20, 20) && sent.near(Color.GREEN, 490, 490))
        photo(1200, 2400)
        val tall = sent()
        assertEquals(512 to 512, tall.width to tall.height)
        assertTrue(tall.near(Color.RED, 20, 256) && tall.near(Color.BLUE, 490, 256))
        picked()!!.image.run { assertEquals("what's shown is what's sent", 512 to 512, width to height) }
    }

    @Test fun `a small one isn't made larger, and a strip still has a dot`() {
        photo(300, 200)
        assertEquals(200 to 200, sent().run { width to height })
        photo(1, 5000)
        assertEquals(1 to 1, sent().run { width to height })
        photo(5000, 600)
        assertEquals(512 to 512, sent().run { width to height })
    }

    @Test fun `one lying on its side stands up, and says nothing of where it was taken`() {
        photo(900, 600, Bitmap.CompressFormat.JPEG)
        ExifInterface(file.path).apply {
            setAttribute(ExifInterface.TAG_ORIENTATION, ExifInterface.ORIENTATION_ROTATE_90.toString())
            setAttribute(ExifInterface.TAG_GPS_LATITUDE, "52/1,30/1,0/1")
            setAttribute(ExifInterface.TAG_GPS_LATITUDE_REF, "N")
            setAttribute(ExifInterface.TAG_MODEL, "A phone")
            saveAttributes()
        }
        val sent = sent()
        assertTrue("What was left is on top", sent.near(Color.RED, 256, 10) && sent.near(Color.BLUE, 256, 500))
        val left = ExifInterface(File(context.cacheDir, "sent.jpg").apply { writeBytes(picked()!!.jpeg) }.path)
        assertNull(left.getAttribute(ExifInterface.TAG_GPS_LATITUDE))
        assertNull(left.getAttribute(ExifInterface.TAG_MODEL))
    }

    @Test fun `what's see-through is white`() {
        Bitmap.createBitmap(600, 600, Bitmap.Config.ARGB_8888).let { image -> file.outputStream().use { image.compress(Bitmap.CompressFormat.PNG, 100, it) } }
        assertTrue(sent().near(Color.WHITE, 256, 256))
    }

    @Test fun `what isn't a picture is none`() {
        file.writeText("not a picture")
        assertNull(picked())
    }
}
