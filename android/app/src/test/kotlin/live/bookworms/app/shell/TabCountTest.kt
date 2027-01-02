package live.bookworms.app.shell

import androidx.activity.ComponentActivity
import androidx.compose.ui.graphics.asAndroidBitmap
import androidx.compose.ui.graphics.toArgb
import androidx.compose.ui.test.captureToImage
import androidx.compose.ui.test.junit4.createAndroidComposeRule
import androidx.compose.ui.test.onRoot
import kotlin.math.abs
import live.bookworms.app.design.BookWormsTheme
import live.bookworms.app.design.Theme
import org.junit.Assert.assertTrue
import org.junit.Rule
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.annotation.Config
import org.robolectric.annotation.GraphicsMode

/** The count on Social's tab is a whole pill, also past the tab's round end. */
@RunWith(RobolectricTestRunner::class)
@GraphicsMode(GraphicsMode.Mode.NATIVE)
@Config(qualifiers = "w320dp-h640dp-xhdpi")
class TabCountTest {
    @get:Rule val page = createAndroidComposeRule<ComponentActivity>()

    /** Each row of the count, from its first to its last dot of color: nothing else beside the open tab has that color. */
    private fun rows(count: Int): List<IntRange> {
        var color = 0
        page.setContent {
            BookWormsTheme {
                color = Theme.card.accent.toArgb()
                TabBar(Tab.Home, {}, count)
            }
        }
        page.waitForIdle()
        val picture = page.onRoot().captureToImage().asAndroidBitmap()
        return (0 until picture.height).mapNotNull { y ->
            val there = (picture.width / 4 until picture.width).filter { picture.getPixel(it, y) == color }
            if (there.isEmpty()) null else there.first()..there.last()
        }
    }

    private fun isWhole(count: Int) {
        val rows = rows(count)
        assertTrue("There's no count", rows.size > 10)
        val middle = rows[rows.size / 2].let { it.first + it.last }
        for ((i, row) in rows.withIndex()) {
            val other = rows[rows.size - 1 - i]
            assertTrue("Row $i is $row, the middle at ${middle / 2}", abs(row.first + row.last - middle) <= 4)
            assertTrue("Row $i is $row, its opposite $other", abs((row.last - row.first) - (other.last - other.first)) <= 4)
        }
    }

    @Test fun `one digit`() = isWhole(3)

    @Test fun `more than it says`() = isWhole(120)

    @Test
    @Config(fontScale = 2f)
    fun `with large text`() = isWhole(3)
}
