package live.bookworms.app.design

import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.graphics.Color as Argb
import androidx.activity.ComponentActivity
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.size
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.asAndroidBitmap
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.test.captureToImage
import androidx.compose.ui.test.hasContentDescription
import androidx.compose.ui.test.junit4.v2.createAndroidComposeRule
import androidx.compose.ui.test.onNodeWithContentDescription
import androidx.compose.ui.test.onNodeWithTag
import androidx.compose.ui.unit.Density
import androidx.compose.ui.unit.dp
import kotlinx.coroutines.runBlocking
import live.bookworms.app.data.Look
import live.bookworms.rules.Bookplate
import live.bookworms.rules.PlateFrame
import live.bookworms.rules.PlateInk
import live.bookworms.rules.PlateMotif
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Rule
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.RuntimeEnvironment
import org.robolectric.annotation.GraphicsMode

private val PAPER = Argb.parseColor(Bookplate.PAPER)
private val NAVY = Argb.parseColor(PlateInk.Navy.color)

@RunWith(RobolectricTestRunner::class)
@GraphicsMode(GraphicsMode.Mode.NATIVE)
class BookplateViewTest {
    @get:Rule val page = createAndroidComposeRule<ComponentActivity>()

    private val plate = Bookplate(PlateFrame.Round, PlateInk.Navy, PlateMotif.Cat, "HH")
    private var on by mutableStateOf(plate)
    private var across by mutableStateOf(100)
    private var look by mutableStateOf(Look())
    private var shown = false

    /** Drawn [across] dp wide on magenta, three dots to one. */
    private fun drawn(plate: Bookplate = this.plate, across: Int = 100): Bitmap {
        on = plate
        this.across = across
        if (!shown) page.setContent {
            BookWormsTheme(look) {
                CompositionLocalProvider(LocalDensity provides Density(3f, 2f)) {
                    Box(Modifier.size(this.across.dp).background(Color.Magenta).testTag("plate")) { BookplateView(on, Modifier.size(this@BookplateViewTest.across.dp)) }
                }
            }
        }
        shown = true
        page.waitForIdle()
        return page.onNodeWithTag("plate").captureToImage().asAndroidBitmap().copy(Bitmap.Config.ARGB_8888, false)
    }

    /** At a place in the plate's own 100 by 100. */
    private fun Bitmap.at(x: Double, y: Double) = getPixel((x / 100 * width).toInt(), (y / 100 * height).toInt())
    private fun Bitmap.dots() = IntArray(width * height).also { getPixels(it, 0, width, 0, 0, width, height) }
    private fun same(one: Bitmap, other: Bitmap) = one.dots().contentEquals(other.dots())
    private fun file(plate: Bookplate): Bitmap = runBlocking { PictureFile.png(RuntimeEnvironment.getApplication(), plate) }.let { BitmapFactory.decodeByteArray(it, 0, it.size) }

    @Test fun `paper and ink are where each frame has them`() {
        val round = drawn(plate.copy(frame = PlateFrame.Round))
        assertEquals(listOf(Argb.MAGENTA, PAPER, NAVY, PAPER), listOf(round.at(3.0, 3.0), round.at(50.0, 3.0), round.at(50.0, 5.0), round.at(50.0, 14.0)))
        val seal = drawn(plate.copy(frame = PlateFrame.Seal))
        assertEquals(listOf(Argb.MAGENTA, NAVY, PAPER, NAVY), listOf(seal.at(3.0, 3.0), seal.at(50.0, 10.0), seal.at(50.0, 13.5), seal.at(50.0, 17.0)))
        val square = drawn(plate.copy(frame = PlateFrame.Plate))
        assertEquals(listOf(Argb.MAGENTA, PAPER, NAVY, PAPER), listOf(square.at(3.5, 3.5), square.at(50.0, 5.0), square.at(50.0, 7.0), square.at(50.0, 13.5)))
    }

    @Test fun `what's inside a seal is in paper, and in the others in ink`() {
        for (frame in PlateFrame.entries) {
            val inside = drawn(plate.copy(frame = frame, motif = null))
            val letters = (40 until 60).flatMap { y -> (25 until 75).map { x -> inside.at(x.toDouble(), y.toDouble()) } }.groupingBy { it }.eachCount()
            val (ink, ground) = if (frame == PlateFrame.Seal) PAPER to NAVY else NAVY to PAPER
            assertTrue("$frame has letters: $letters", letters.getOrDefault(ink, 0) in 100..700 && letters.getOrDefault(ground, 0) > 200)
        }
    }

    @Test fun `a small one shows its drawing alone, and without a drawing its initials`() {
        val alone = plate.copy(initials = "")
        assertTrue("too small for both", same(drawn(plate, 39), drawn(alone, 39)))
        assertFalse(same(drawn(plate, 40), drawn(alone, 40)))
        val letters = plate.copy(motif = null)
        assertFalse(same(drawn(letters, 24), drawn(letters.copy(initials = "AB"), 24)))
    }

    @Test fun `every drawing is there, and each its own`() {
        val none = drawn(plate.copy(motif = null, initials = "")).dots()
        val all = PlateMotif.entries.map { motif ->
            drawn(plate.copy(motif = motif, initials = "")).dots().also { dots -> assertTrue("$motif", dots.indices.count { dots[it] != none[it] } > 1000) }.contentHashCode()
        }
        assertEquals(30, all.toSet().size)
    }

    @Test fun `initials stand in the middle, whatever the phone's text size`() {
        for (letters in listOf("H", "HH", "HHH")) {
            val drawn = drawn(plate.copy(motif = null, initials = letters))
            val inked = (0 until 300).flatMap { x -> (0 until 300).filter { y -> drawn.getPixel(x, y) == NAVY && (x - 150) * (x - 150) + (y - 150) * (y - 150) < 112 * 112 }.map { y -> x to y } }
            val (left, right) = inked.minOf { it.first } to inked.maxOf { it.first }
            val (top, bottom) = inked.minOf { it.second } to inked.maxOf { it.second }
            assertEquals("$letters across", 299.0, (left + right).toDouble(), 4.0)
            assertEquals("$letters down", 153.0, (top + bottom) / 2.0, 9.0)
            // 40 of 100 for one, and capitals are about seven tenths of that.
            if (letters == "H") assertEquals(84.0, (bottom - top).toDouble(), 9.0)
        }
    }

    @Test fun `it's printed the same on every theme`() {
        val night = drawn()
        look = Look("paper")
        assertTrue(same(night, drawn()))
    }

    @Test fun `it says what it is and whose, unless a name beside it does`() {
        page.setContent {
            BookWormsTheme {
                BookplateView(plate, Modifier.size(80.dp), owner = "Ana")
                BookplateView(plate.copy(motif = PlateMotif.Dog), Modifier.size(80.dp), decorative = true)
            }
        }
        page.onNodeWithContentDescription("Ana's bookplate: cat, initials H H").assertExists()
        page.onNode(hasContentDescription("dog", substring = true)).assertDoesNotExist()
    }

    // As a picture

    @Test fun `the saved file is a square of 512 on its paper to the corners`() {
        for (frame in PlateFrame.entries) {
            val saved = file(plate.copy(frame = frame))
            assertEquals(512 to 512, saved.width to saved.height)
            assertTrue(saved.dots().all { Argb.alpha(it) == 255 })
            assertEquals(listOf(PAPER, PAPER, PAPER, PAPER), listOf(0 to 0, 511 to 0, 0 to 511, 511 to 511).map { (x, y) -> saved.getPixel(x, y) })
        }
        // A square one is smaller, so that its corners stay inside the circle.
        val square = file(plate.copy(frame = PlateFrame.Plate))
        assertEquals(PAPER, square.at(50.0, 7.0))
        assertEquals(NAVY, square.at(50.0, 10 + 7 * 0.8))
        assertEquals(NAVY, file(plate).at(50.0, 5.0))
    }

    @Test fun `it's mostly seen small, so the file has the drawing alone`() {
        assertTrue(same(file(plate), file(plate.copy(initials = ""))))
        assertFalse(same(file(plate.copy(motif = null)), file(plate.copy(motif = null, initials = "AB"))))
    }

    @Test fun `to choose it by, it's whole inside the circle`() {
        page.setContent { BookWormsTheme { PictureView(plate.copy(frame = PlateFrame.Plate), Modifier.size(100.dp).testTag("picture")) } }
        page.onNodeWithContentDescription("Bookplate: cat, initials H H").assertExists()
        val shown = page.onNodeWithTag("picture").captureToImage().asAndroidBitmap()
        assertEquals(PAPER, shown.at(50.0, 5.0))
        assertEquals(PAPER, shown.at(5.0, 50.0))
        assertFalse(shown.at(2.0, 2.0) == PAPER)
    }
}
