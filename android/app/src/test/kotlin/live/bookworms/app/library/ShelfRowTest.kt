package live.bookworms.app.library

import androidx.compose.ui.unit.Density
import androidx.compose.ui.unit.dp
import live.bookworms.app.design.BackPaint
import live.bookworms.app.design.ShelfFace
import live.bookworms.app.design.ShelfTones
import live.bookworms.app.design.dress
import live.bookworms.rules.MissingBook
import live.bookworms.rules.Mode
import live.bookworms.rules.SecondLine
import live.bookworms.rules.ShelfBack
import live.bookworms.rules.ShelfEdge
import live.bookworms.rules.ShelfLabel
import live.bookworms.rules.ShelfLook
import live.bookworms.rules.ShelfStyle
import live.bookworms.rules.StackRef
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

/** What a row of books stands on, in numbers. */
class ShelfRowTest {
    private val tones = dress(null, Mode.Night).shelf
    private fun face(style: ShelfStyle, edge: ShelfEdge = ShelfEdge.Labels, text: Float = 1f) = ShelfFace.of(ShelfLook(style, edge = edge), text)
    private fun room(look: ShelfLook, wide: Int = 340, text: Float = 1f) = ShelfRoom(wide.dp, emptyMap(), Density(2f, text), ShelfFace.of(look, text), BackPaint.of(look, tones))

    @Test fun `a board with labels grows with the text, up to where a cover holds no more of it`() {
        assertEquals(44.dp, face(ShelfStyle.Oak)!!.height)
        assertEquals(44.dp, face(ShelfStyle.Oak, text = 0.85f)!!.height)
        assertEquals(12 + 32 * 1.5f, face(ShelfStyle.Oak, text = 1.5f)!!.height.value, 0.01f)
        assertEquals(12 + 32 * 1.6f, face(ShelfStyle.Oak, text = 2f)!!.height.value, 0.01f)
        assertEquals("a thin one doesn't", 11.dp, face(ShelfStyle.Oak, ShelfEdge.Thin, 2f)!!.height)
        assertNull("without a style there are no boards", face(ShelfStyle.None))
    }

    @Test fun `only glass mirrors`() = assertEquals(listOf(ShelfStyle.Glass), ShelfStyle.entries.filter { face(it)?.mirrors == true })

    @Test fun `what's behind them`() {
        fun back(style: ShelfStyle, back: ShelfBack) = BackPaint.of(ShelfLook(style, back), tones)
        assertNull(back(ShelfStyle.None, ShelfBack.Blur))
        assertNull(back(ShelfStyle.Oak, ShelfBack.None))
        assertEquals(BackPaint.Kind.Haze, back(ShelfStyle.Oak, ShelfBack.Blur)!!.kind)
        assertEquals(18.dp, back(ShelfStyle.Oak, ShelfBack.Blur)!!.rise)
        assertEquals(12.dp, back(ShelfStyle.Oak, ShelfBack.Color)!!.rise)
        assertEquals(live.bookworms.app.design.color("#5a3c1b"), back(ShelfStyle.Oak, ShelfBack.Wood)!!.from)
        assertEquals(tones.color, back(ShelfStyle.Glass, ShelfBack.Color)!!.from)
        assertTrue(ShelfTones(tones.back, tones.color, tones.haze) == tones)
    }

    @Test fun `the room over a row of covers`() {
        fun over(look: ShelfLook) = room(look).let { listOf(it.over(first = true), it.over(first = false)) }
        assertEquals("nothing without a style", listOf(0.dp, 0.dp), over(ShelfLook()))
        assertEquals(listOf(18.dp, 18.dp), over(ShelfLook(ShelfStyle.Oak)))
        assertEquals(listOf(12.dp, 12.dp), over(ShelfLook(ShelfStyle.Oak, ShelfBack.Wood)))
        assertEquals(listOf(0.dp, 14.dp), over(ShelfLook(ShelfStyle.Oak, ShelfBack.None)))
        assertEquals("a back clears the stars over it", listOf(18.dp, 30.dp), over(ShelfLook(ShelfStyle.Oak, edge = ShelfEdge.Thin)))
        assertEquals(listOf(0.dp, 22.dp), over(ShelfLook(ShelfStyle.Oak, ShelfBack.None, ShelfEdge.Names)))
    }

    @Test fun `every tile of a row is as tall as the others`() {
        val shelf = SectionView("finished", "Read", "2 books", listOf(Standing(row("Dune")), Standing(row("Emma"))))
        val labels = room(ShelfLook(ShelfStyle.Oak))
        assertEquals("104 wide", 156.dp, labels.coverTall)
        assertEquals(18.dp + 156.dp + 44.dp, labels.rowTall(shelf, first = false))
        val thin = room(ShelfLook(ShelfStyle.Oak, edge = ShelfEdge.Thin))
        assertEquals("the cover, the board, and stars", 30.dp + 156.dp + 13.dp + 8.dp + 18.dp, thin.rowTall(shelf, first = false))
        val years = shelf.copy(on = listOf(Placed.One(Standing(row("Dune"), "#1", "2025")), Placed.One(Standing(row("Emma")))))
        assertEquals("and over them when it was read", 30.dp + 156.dp + 13.dp + 8.dp + 36.dp, thin.rowTall(years, first = false))
        val large = room(ShelfLook(ShelfStyle.Oak, edge = ShelfEdge.Names), text = 2f)
        assertEquals("a name takes two lines when text is large", 30 + 156 + 21 + 2 * 18 * 1.6f, large.rowTall(shelf, first = false).value, 0.1f)
    }

    @Test fun `what stands in each row, with the row under it`() {
        val stack = StackView(StackRef.Own("t1"), "Rainy", listOf(row("One"), row("Two")), null)
        val shelf = SectionView(
            "s", "S", "", emptyList(), missing = listOf(MissingBook("m", "Missing", null, 3.0)),
            on = listOf(Placed.One(Standing(row("Reading", percent = 20.0))), Placed.One(Standing(row("Read", "finished"))), Placed.Stacked(stack)),
        )
        val rows = shelf.coverRows(3)
        assertEquals(listOf(3, 1), rows.map { it.things.size })
        assertEquals(listOf("Reading", null, null), rows[0].things.map { it.glow?.title })
        assertEquals("a stack fills less of its place", listOf(1f, 1f, 0.95f), rows[0].things.map { it.wide })
        assertEquals(listOf(1f, 1f, 0.84f), rows[0].things.map { it.tall })
        assertEquals(rows[1].things, rows[0].under)
        assertNull(rows[1].under)
        assertEquals(listOf(true, false), rows.map { it.first })
        assertEquals(listOf(false, true), rows.map { it.last })
    }

    @Test fun `what the labels say`() {
        assertEquals(ShelfLabel("#2", "Dune", SecondLine.Stars(8), "2025"), Standing(row("Dune", "finished", rating = 8), "#2", "2025").label)
        assertEquals(ShelfLabel(null, "Dune", SecondLine.Progress(42.0), null), Standing(row("Dune", percent = 42.0)).label)
        assertEquals(ShelfLabel(null, "Rainy", SecondLine.Text("2 books"), "2024–25"), StackView(StackRef.Own("t"), "Rainy", listOf(row("One"), row("Two")), "2024–25").label)
    }
}
