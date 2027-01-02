package live.bookworms.reader

import android.graphics.Bitmap
import android.graphics.Color
import android.util.SizeF
import java.io.ByteArrayOutputStream
import live.bookworms.reader.page.BookPictures
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner

@RunWith(RobolectricTestRunner::class)
class PicturesTest {
    private fun picture(width: Int, height: Int, format: Bitmap.CompressFormat = Bitmap.CompressFormat.PNG, color: Int = Color.RED): ByteArray {
        val made = Bitmap.createBitmap(width, height, Bitmap.Config.RGB_565).apply { eraseColor(color) }
        return ByteArrayOutputStream().also { made.compress(format, 90, it) }.toByteArray()
    }

    private fun pictures(vararg files: Pair<String, ByteArray>) =
        BookPictures(FixtureBook.minimal("OEBPS/c.xhtml" to "<html><body/></html>", extra = mapOf(*files)).open())

    /** A photo's note that it was taken on its side, put in right behind its first two bytes. */
    private fun turned(jpeg: ByteArray): ByteArray {
        val exif = "Exif\u0000\u0000MM\u0000*\u0000\u0000\u0000\u0008\u0000\u0001\u0001\u0012\u0000\u0003\u0000\u0000\u0000\u0001\u0000\u0006\u0000\u0000\u0000\u0000\u0000\u0000".toByteArray(Charsets.ISO_8859_1)
        val length = exif.size + 2
        return jpeg.copyOf(2) + byteArrayOf(0xFF.toByte(), 0xE1.toByte(), (length shr 8).toByte(), length.toByte()) + exif + jpeg.copyOfRange(2, jpeg.size)
    }

    @Test fun aPixelIsAPoint() {
        val all = pictures("a.png" to picture(40, 30), "b.svg" to "<svg viewBox='0 0 20 10'><rect width='20' height='10'/></svg>".toByteArray(), "c.png" to "no".toByteArray())
        assertEquals(SizeF(40f, 30f), all.size("a.png"))
        assertEquals(SizeF(20f, 10f), all.size("b.svg"))
        assertNull(all.size("c.png"))
        assertNull(all.size("missing.png"))
        assertNull(all.bitmap("missing.png", 10, 10))
    }

    @Test fun aHugePictureIsNeverOpenedLargerThanItsPlace() {
        val all = pictures("map.png" to picture(8000, 12000))
        assertEquals(SizeF(8000f, 12000f), all.size("map.png"))
        val shown = all.bitmap("map.png", 400, 600)!!
        assertEquals(400 to 600, shown.width to shown.height)
        assertEquals(Color.RED, shown.getPixel(200, 300))
    }

    @Test fun aSmallOneStaysAsItIs() {
        val all = pictures("a.png" to picture(40, 30), "b.svg" to "<svg viewBox='0 0 20 10'><rect width='20' height='10'/></svg>".toByteArray())
        assertEquals(40, all.bitmap("a.png", 400, 300)!!.width)
        val drawing = all.bitmap("b.svg", 400, 200)!!
        assertEquals(400 to 200, drawing.width to drawing.height) // a drawing has no pixels of its own
        assertEquals(Color.BLACK, drawing.getPixel(399, 199))
    }

    @Test fun aPhotoTakenOnItsSideStandsUp() {
        val all = pictures("p.jpg" to turned(picture(60, 20, Bitmap.CompressFormat.JPEG)))
        assertEquals(SizeF(20f, 60f), all.size("p.jpg"))
        val shown = all.bitmap("p.jpg", 20, 60)!!
        assertEquals(20 to 60, shown.width to shown.height)
    }

    @Test fun whatIsLeftOfACutOffPictureIsShown() {
        val noise = Bitmap.createBitmap(IntArray(300 * 300) { it * 7919 or 0xFF000000.toInt() }, 300, 300, Bitmap.Config.ARGB_8888)
        val whole = ByteArrayOutputStream().also { noise.compress(Bitmap.CompressFormat.JPEG, 90, it) }.toByteArray()
        val all = pictures("cut.jpg" to whole.copyOf(whole.size / 2), "torn.png" to picture(300, 300).copyOf(40))
        assertNotNull(all.bitmap("cut.jpg", 300, 300))
        all.bitmap("torn.png", 300, 300) // whatever it is, no crash
    }
}
