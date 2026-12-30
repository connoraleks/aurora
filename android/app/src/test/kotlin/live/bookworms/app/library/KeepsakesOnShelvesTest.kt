package live.bookworms.app.library

import androidx.compose.ui.unit.Density
import androidx.compose.ui.unit.dp
import live.bookworms.app.design.ShelfFace
import live.bookworms.rules.BookKind
import live.bookworms.rules.Keepsake
import live.bookworms.rules.KeepsakeSpot
import live.bookworms.rules.LibraryArrangement
import live.bookworms.rules.MissingBook
import live.bookworms.rules.ShelfAudience
import live.bookworms.rules.ShelfEdge
import live.bookworms.rules.ShelfLook
import live.bookworms.rules.ShelfOrder
import live.bookworms.rules.ShelfStyle
import live.bookworms.rules.Spines
import live.bookworms.rules.StackRef
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

/** What stands where among your books. */
class KeepsakesOnShelvesTest {
    private val stack = Placed.Stacked(StackView(StackRef.Own("t"), "Rainy", listOf(row("One"), row("Two")), null))
    private fun one(title: String) = Placed.One(Standing(row(title)))
    private fun shelf(key: String, vararg on: Placed, missing: List<MissingBook> = emptyList(), folded: Boolean = false) =
        SectionView(key, key, "", emptyList(), missing = missing, folded = folded, on = on.toList())
    private fun view(vararg sections: SectionView, layout: Layout = Layout.Covers) = LibraryView(
        sections.toList(), "", null, null, null, emptyList(), false, LibraryArrangement(), layout, folds = true, total = 9, shown = 9, books = 9,
    )
    private fun LibraryView.told() = sections.associate { it.key to it.stands.map { tile -> tile.key } }
    private val pages = arrayOf(shelf("reading", one("Dune"), one("Emma"), stack), shelf("want", one("Fog")))

    @Test fun `without any, books alone`() = assertEquals(mapOf("reading" to listOf("Dune", "Emma", "stack Own(id=t)"), "want" to listOf("Fog")), view(*pages).withKeepsakes(ShelfLook()).told())

    @Test fun `each stands on its shelf, before its book or after the last`() {
        val look = ShelfLook(keepsakes = listOf(Keepsake.Cat, Keepsake.Plant, Keepsake.Mug), spots = mapOf(Keepsake.Mug to KeepsakeSpot("reading", "two")))
        val now = view(*pages).withKeepsakes(look)
        assertEquals(mapOf("reading" to listOf("Dune", "Emma", "keepsake mug", "stack Own(id=t)", "keepsake cat"), "want" to listOf("Fog", "keepsake plant")), now.told())
        assertEquals("after the last book", listOf(false, true), now.sections[0].stands.filterIsInstance<Stands.Keep>().map { it.last })
    }

    @Test fun `shelves without anything on them get none, and those with only empty places do`() {
        val empty = shelf("finished")
        val look = ShelfLook(keepsakes = listOf(Keepsake.Cat, Keepsake.Plant))
        assertEquals(listOf(listOf("missing m", "keepsake cat"), emptyList(), listOf("Dune", "keepsake plant")), view(shelf("s", missing = listOf(MissingBook("m", "M", null, 1.0))), empty, shelf("want", one("Dune"))).withKeepsakes(look).told().values.toList())
        assertEquals("a folded one keeps its own, out of sight", listOf("Dune", "keepsake cat"), view(shelf("a", one("Dune"), folded = true), shelf("want", one("Emma"))).withKeepsakes(look).told()["a"])
    }

    @Test fun `they stand in your whole library, and not in a list`() {
        val look = ShelfLook(keepsakes = listOf(Keepsake.Cat))
        for (other in listOf(view(*pages).copy(query = "dune"), view(*pages).copy(kind = BookKind.Comics), view(*pages).copy(status = "reading"), view(*pages).copy(tag = "beach"), view(*pages, layout = Layout.List), view(*pages).copy(shelf = OpenShelf("s", "Cozy", null, ShelfOrder.Mine, ShelfAudience.Library)))) {
            assertEquals(view(*pages).told(), other.withKeepsakes(look).told())
        }
        assertEquals("also while you pick several", 1, view(*pages).copy(picked = emptySet()).withKeepsakes(look).sections[0].stands.count { it is Stands.Keep })
    }

    private fun room(look: ShelfLook, wide: Int = 340) = ShelfRoom(wide.dp, emptyMap(), Density(2f), ShelfFace.of(look, 1f))

    @Test fun `a row of them alone is as tall as its tallest`() {
        val look = ShelfLook(ShelfStyle.Oak, keepsakes = listOf(Keepsake.Cat, Keepsake.Plant, Keepsake.Tome, Keepsake.Mug))
        val shelf = view(shelf("want", one("Dune"), one("Emma"))).withKeepsakes(look).sections.single()
        val rows = shelf.coverRows(3)
        assertEquals("two books and the cat, then the others", listOf(3, 3), rows.map { it.things.size })
        assertEquals(listOf(null, 1.02), rows.map { it.stand })
        assertEquals("the row over it knows", 1.02, rows[0].standUnder!!, 0.0)
        val labels = room(look)
        assertEquals(listOf(156.dp, 106.dp), rows.map(labels::tall))
        assertEquals(listOf(44.dp, 44.dp), rows.map { labels.under(it, 0.dp) })
        val thin = room(look.copy(edge = ShelfEdge.Thin))
        assertEquals("nothing is written under them on a thin one", listOf(13.dp + 8.dp + 18.dp, 13.dp), rows.map { thin.under(it, 18.dp) })
        assertEquals("without a board they keep off the next row", 22.dp, room(ShelfLook()).under(rows[1], 0.dp))
    }

    private fun spines(vararg out: Keepsake, wide: Int = 340, books: Int = 4, spots: Map<Keepsake, KeepsakeSpot> = emptyMap()): List<List<Piece>> {
        val on = List(books) { one("Volume $it") }
        val shelf = shelf("want", *on.toTypedArray()).copy(spines = on.associate { it.standing.row.id to Spines.layout(it.standing.row.book.title, null, 300, null, null) })
        return view(shelf, layout = Layout.Spines).withKeepsakes(ShelfLook(keepsakes = out.toList(), spots = spots)).sections.single().spineRows(room(ShelfLook(), wide))
    }

    private fun List<Piece>.keeps() = filterIsInstance<Piece.Keep>()

    @Test fun `among spines one between two books has a width of its own, and those at the end share what's left`() {
        val row = spines(Keepsake.Plant, Keepsake.Cat, spots = mapOf(Keepsake.Plant to KeepsakeSpot("want", "volume 1"))).single()
        assertEquals("0.4 and 0.5 of the shelf", listOf(60.dp, 75.dp), row.keeps().map { it.wide })
        assertEquals(listOf(Keepsake.Plant, Keepsake.Cat), row.keeps().map { it.keepsake })
        val used = spines(books = 4).single().sumOf { it.wide.value.toDouble() + 2 }
        val tight = spines(Keepsake.Cat, Keepsake.Mug, wide = (used + 8 + 70).toInt() + 1).single()
        assertTrue("${tight.keeps().map { it.wide }}", tight.keeps().all { it.wide in 30.dp..36.dp })
        assertEquals("both alike", tight.keeps()[0].wide, tight.keeps()[1].wide)
        assertEquals("a new row once there's no room for the least", 2, spines(Keepsake.Cat, Keepsake.Mug, wide = (used + 8 + 40).toInt()).size)
    }

    @Test fun `rows with keepsakes fit in the pixels the phone rounds them to`() {
        for (density in listOf(2.625f, 2.75f, 3.5f)) for (width in 320..430 step 5) with(Density(density)) {
            val shelf = view(shelf("want", one("Dune")), layout = Layout.Spines).withKeepsakes(ShelfLook(keepsakes = Keepsake.entries.take(7))).sections.single()
                .copy(spines = mapOf("Dune" to Spines.layout("Dune", null, 300, null, null)))
            for (row in shelf.spineRows(ShelfRoom(width.dp, emptyMap(), this))) {
                val used = row.sumOf { it.wide.roundToPx() } + (row.size - 1) * 2.dp.roundToPx()
                assertTrue("$used at $density, $width", used <= (width * density).toInt() - 2 * 4.dp.roundToPx())
            }
        }
    }

    @Test fun `a shelf's books don't know of keepsakes until they're set among them`() = assertNull(view(*pages).sections[0].stands.find { it is Stands.Keep })
}
