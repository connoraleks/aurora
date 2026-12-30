package live.bookworms.app.library

import androidx.activity.ComponentActivity
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.size
import androidx.compose.runtime.Composable
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.PixelMap
import androidx.compose.ui.graphics.toPixelMap
import androidx.compose.ui.platform.LocalLayoutDirection
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.test.captureToImage
import androidx.compose.ui.test.junit4.v2.createAndroidComposeRule
import androidx.compose.ui.test.onNodeWithTag
import androidx.compose.ui.unit.DpRect
import androidx.compose.ui.unit.DpSize
import androidx.compose.ui.unit.LayoutDirection
import androidx.compose.ui.unit.dp
import live.bookworms.app.design.BookWormsTheme
import live.bookworms.app.design.LocalShelfLook
import live.bookworms.app.design.ShelfShade
import live.bookworms.rules.MissingBook
import live.bookworms.rules.ShelfLook
import live.bookworms.rules.ShelfStyle
import live.bookworms.rules.Spines
import live.bookworms.rules.Stacks
import org.junit.Assert.assertEquals
import org.junit.Assert.assertSame
import org.junit.Assert.assertTrue
import org.junit.Rule
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.annotation.Config
import org.robolectric.annotation.GraphicsMode
import kotlin.math.abs

/** The soft shade behind what stands on a shelf. */
@RunWith(RobolectricTestRunner::class)
@GraphicsMode(GraphicsMode.Mode.NATIVE)
@Config(qualifiers = "w600dp-h600dp-mdpi")
class ShelfShadeTest {
    @get:Rule val page = createAndroidComposeRule<ComponentActivity>()

    /** The same shelf from left to right, and from right to left. */
    private fun bothWays(shelf: @Composable () -> Unit): Pair<PixelMap, PixelMap> {
        var direction by mutableStateOf(LayoutDirection.Ltr)
        page.setContent {
            BookWormsTheme {
                CompositionLocalProvider(LocalLayoutDirection provides direction, LocalShelfLook provides ShelfLook(ShelfStyle.Oak)) {
                    Box(Modifier.size(300.dp, 260.dp).background(Color.White).testTag("shelf")) { shelf() }
                }
            }
        }
        fun shown() = page.onNodeWithTag("shelf").captureToImage().toPixelMap()
        val one = shown()
        direction = LayoutDirection.Rtl
        page.waitForIdle()
        return one to shown()
    }

    private fun mirrored(both: Pair<PixelMap, PixelMap>, high: IntRange) {
        val (one, other) = both
        assertTrue("there is a shade", high.any { y -> (0 until one.width).any { x -> one[x, y].green < 0.9f } })
        for (y in high step 7) for (x in 0 until one.width step 5) {
            val (a, b) = one[x, y].green to other[one.width - 1 - x, y].green
            assertTrue("$x, $y: $a and $b", abs(a - b) < 0.03f)
        }
    }

    @Test fun `spines have theirs behind them from right to left too`() = mirrored(
        bothWays {
            val room = shelfRoom(300.dp, emptyMap())
            val shelf = SectionView("s", "S", "", emptyList(), missing = listOf(MissingBook("a", "Thin", null, 1.0), MissingBook("b", "The Other", null, 2.0)))
            val spine = Spines.layout("Thin", null, 300, null)
            val row = shelf.missing.mapIndexed { i, it -> Piece.Gap(it, it.id, (30 + 20 * i).dp, spine.copy(height = 0.6 + 0.3 * i)) }
            Box(Modifier.fillMaxWidth().height(220.dp).spinesBehind(listOf(row), 0, room))
        },
        30..150,
    )

    @Test fun `a stack has its narrower one where it leans`() = mirrored(
        bothWays {
            val room = shelfRoom(300.dp, emptyMap())
            Row { OnShelf(listOf(CoverRow(listOf(Thing(Stacks.OUTLINE_WIDE, Stacks.OUTLINE_TALL)), null, first = true, last = true)), 0, room, 0.dp) { Box(Modifier.size(room.coverWide, room.coverTall)) } }
        },
        20..140,
    )

    @Test fun `the same row is blurred once`() {
        val row = listOf(DpRect(4.dp, 10.dp, 40.dp, 150.dp), DpRect(42.dp, 0.dp, 60.dp, 150.dp))
        assertSame(ShelfShade.of(row, DpSize(300.dp, 150.dp)), ShelfShade.of(row.toList(), DpSize(300.dp, 150.dp)))
        assertEquals(2, listOf(ShelfShade.of(row, DpSize(300.dp, 150.dp)), ShelfShade.of(row.take(1), DpSize(300.dp, 150.dp))).distinct().size)
    }
}
