package live.bookworms.reader

import android.graphics.Bitmap
import android.graphics.Canvas
import android.graphics.Color
import android.graphics.RectF
import live.bookworms.reader.page.Svg
import live.bookworms.reader.page.svgPath
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner

@RunWith(RobolectricTestRunner::class)
class SvgTest {
    private fun drawn(svg: String): Bitmap {
        val drawing = Svg.open(svg.toByteArray())!!
        return Bitmap.createBitmap(drawing.width.toInt(), drawing.height.toInt(), Bitmap.Config.ARGB_8888).also { drawing.draw(Canvas(it)) }
    }

    private fun box(d: String) = RectF().also { svgPath(d)!!.computeBounds(it, true) }

    @Test fun aDividerDrawsItsBar() {
        val bar = drawn("""<svg xmlns="http://www.w3.org/2000/svg" width="144" height="64"><path d="M0 30h144v3H0z" fill="#606060" fill-rule="evenodd"/></svg>""")
        assertEquals(144 to 64, bar.width to bar.height)
        assertEquals(0xFF606060.toInt(), bar.getPixel(72, 31))
        assertEquals(0, bar.getPixel(72, 10))
        assertEquals(0, bar.getPixel(72, 50))
    }

    @Test fun aViewBoxIsFittedIntoItsSize() {
        val half = drawn("""<svg viewBox="0 0 10 10" width="100" height="100"><rect x="5" y="0" width="5" height="10" fill="red"/></svg>""")
        assertEquals(Color.RED, half.getPixel(75, 50))
        assertEquals(0, half.getPixel(25, 50))
        val wide = Svg.open("""<svg viewBox="0 0 30 10" width="60"/>""".toByteArray())!!
        assertEquals(20f, wide.height, 0f)
    }

    @Test fun numbersRunTogetherAndArcs() {
        assertEquals(RectF(10f, 10f, 30f, 30f), box("M10 10h20v20H10z"))
        assertEquals(5.5f, box("M0,0l5-5.5.5.5").right, 0.001f)
        val arc = box("M0 0a5 5 0 0 0 10 0")
        assertEquals(10f, arc.width(), 0.01f)
        assertEquals(5f, arc.height(), 0.01f)
        assertEquals(10f, box("M0 0a5 5 0 1110 0").right, 0.01f) // flags and a number in one
        assertNull(svgPath("nonsense"))
    }

    @Test fun groupsTransformsAndOpacity() {
        val made = drawn(
            """<svg width="40" height="40"><g transform="translate(10 10) scale(2)" fill="blue" opacity="0.5"><rect width="5" height="5"/><circle cx="12" cy="2" r="2" style="fill: lime"/></g>
            <rect x="30" y="30" width="5" height="5" display="none"/><line x1="0" y1="35" x2="20" y2="35" stroke="black" stroke-width="4"/></svg>""",
        )
        assertEquals(Color.BLUE, made.getPixel(15, 15) or 0xFF000000.toInt())
        assertEquals(127.0, Color.alpha(made.getPixel(15, 15)).toDouble(), 2.0)
        assertEquals(Color.GREEN, made.getPixel(34, 14) or 0xFF000000.toInt())
        assertEquals(0, made.getPixel(32, 32))
        assertEquals(Color.BLACK, made.getPixel(10, 35))
    }

    @Test fun nothingIsDrawnByHalf() {
        for (inside in listOf("<text x='0' y='10'>Hi</text>", "<g><use href='#a'/></g>", "<rect width='5' height='5' fill='url(#g)'/>", "<rect width='5' height='5' style='fill: url(#g)'/>")) {
            assertNull(inside, Svg.open("<svg width='10' height='10'>$inside</svg>".toByteArray()))
        }
        assertNotNull(Svg.open("<svg width='10' height='10'><defs><text>x</text></defs></svg>".toByteArray()))
        assertNull(Svg.open("no drawing".toByteArray()))
    }
}
