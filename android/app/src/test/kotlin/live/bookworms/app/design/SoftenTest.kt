package live.bookworms.app.design

import android.graphics.Bitmap
import android.graphics.Color
import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner

@RunWith(RobolectricTestRunner::class)
class SoftenTest {
    private fun plain(width: Int, height: Int, color: Int) = Bitmap.createBitmap(width, height, Bitmap.Config.ARGB_8888).apply { eraseColor(color) }

    @Test fun `a picture of one color keeps it, and fades past its edges`() {
        val soft = soften(plain(40, 20, Color.RED), blur = 3f)
        assertEquals(255, Color.alpha(soft.getPixel(20, 10)), 2)
        assertEquals(255, Color.red(soft.getPixel(20, 10)), 2)
        // Half of what an edge spreads falls outside.
        assertEquals(140, Color.alpha(soft.getPixel(0, 10)), 25)
        // What's left at the edge is still red, not darker.
        assertTrue(Color.red(soft.getPixel(0, 10)) > 245)
    }

    @Test fun `two colors run into each other`() {
        val two = plain(40, 20, Color.RED).apply { for (x in 20 until 40) for (y in 0 until 20) setPixel(x, y, Color.BLUE) }
        val middle = soften(two, blur = 3f).getPixel(20, 10)
        assertEquals(Color.red(middle), Color.blue(middle), 45)
    }

    @Test fun `the glow at the top is the screen's width and three fifths of its height`() {
        val art = GlowArt.of(listOf(plain(20, 30, Color.RED)), widthDp = 400, heightDp = 1000)
        val top = checkNotNull(art.top)
        assertEquals(400f / 600, top.width / top.height.toFloat(), 0.02f)
        assertEquals(1, art.shelf.size)
    }

    @Test fun `phones glow with three books at the foot, wide screens with six`() {
        val books = List(7) { plain(20, 30, Color.RED) }
        assertEquals(3, GlowArt.of(books, 639, 900).shelf.size)
        assertEquals(6, GlowArt.of(books, 640, 900).shelf.size)
    }

    @Test fun `the first book lights the top, and the others the foot`() {
        val art = GlowArt.of(listOf(plain(20, 30, Color.RED), plain(20, 30, Color.BLUE)), 400, 900)
        assertEquals(1, art.shelf.size)
        assertTrue(Color.red(art.top!!.getPixel(20, 20)) > 200)
        assertTrue(Color.blue(art.shelf[0].getPixel(art.shelf[0].width / 2, art.shelf[0].height / 2)) > 200)
        assertEquals(null, GlowArt.of(emptyList(), 400, 900).top)
        // Nothing leads: all of them are along the foot.
        val next = GlowArt.of(listOf(plain(20, 30, Color.RED), plain(20, 30, Color.BLUE)), 400, 900, led = false)
        assertEquals(null, next.top)
        assertEquals(2, next.shelf.size)
    }

    private fun assertEquals(expected: Int, actual: Int, give: Int) = assertEquals(expected.toFloat(), actual.toFloat(), give.toFloat())
}
