package live.bookworms.app.design

import android.graphics.Bitmap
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
import androidx.compose.ui.graphics.toArgb
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.test.captureToImage
import androidx.compose.ui.test.junit4.v2.createAndroidComposeRule
import androidx.compose.ui.test.onNodeWithTag
import androidx.compose.ui.unit.Density
import androidx.compose.ui.unit.dp
import kotlin.math.cos
import kotlin.math.sin
import live.bookworms.app.R
import live.bookworms.app.data.Look
import live.bookworms.rules.Achievements
import live.bookworms.rules.StampTone
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotEquals
import org.junit.Rule
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.annotation.GraphicsMode

@RunWith(RobolectricTestRunner::class)
@GraphicsMode(GraphicsMode.Mode.NATIVE)
class StampFaceTest {
    @get:Rule val page = createAndroidComposeRule<ComponentActivity>()

    private var tone by mutableStateOf(StampTone.Gold)
    private var shown = false

    /** On magenta, three dots to one hundredth of it. */
    private fun drawn(tone: StampTone): Bitmap {
        this.tone = tone
        if (!shown) page.setContent {
            BookWormsTheme(Look()) {
                CompositionLocalProvider(LocalDensity provides Density(3f)) {
                    Box(Modifier.size(100.dp).background(Color.Magenta).testTag("stamp")) { StampFace("bookworm", this@StampFaceTest.tone, 100.dp) }
                }
            }
        }
        shown = true
        page.waitForIdle()
        return page.onNodeWithTag("stamp").captureToImage().asAndroidBitmap().copy(Bitmap.Config.ARGB_8888, false)
    }

    private fun Bitmap.at(degrees: Int, out: Double): Int {
        val turn = Math.toRadians(degrees.toDouble())
        return getPixel((150 + cos(turn) * out * 3).toInt(), (150 + sin(turn) * out * 3).toInt())
    }

    @Test fun `each achievement has a drawing of its own`() {
        val drawings = Achievements.keys.map(::stampIcon)
        assertEquals(drawings.size, drawings.toSet().size)
        assertFalse(R.drawable.stamp_any in drawings)
        assertEquals("one from a newer version", R.drawable.stamp_any, stampIcon("moon_reader"))
    }

    @Test fun `its rim is scalloped, and each metal is its own`() {
        val magenta = Color.Magenta.toArgb()
        val metals = StampTone.entries.drop(1).map { tone ->
            val stamp = drawn(tone)
            assertEquals("between two bumps", magenta, stamp.at(270, 48.5))
            assertNotEquals("on a bump", magenta, stamp.at(260, 48.5))
            stamp.at(200, 40.0)
        }
        assertEquals(4, metals.toSet().size)
    }

    @Test fun `one that's still to earn is only its outline`() {
        val stamp = drawn(StampTone.Locked)
        for (degrees in 0 until 360 step 15) assertEquals(Color.Magenta.toArgb(), stamp.at(degrees, 38.0))
        assertFalse("with its outline", (0 until 360).all { stamp.at(it, 44.0) == Color.Magenta.toArgb() })
    }
}
