package live.bookworms.rules

import kotlinx.serialization.Serializable
import org.junit.Assert.assertEquals
import org.junit.Test

class DraggingTest {
    @Serializable
    data class Point(val x: Double, val y: Double, val inList: Boolean, val canStack: Boolean)

    @Test fun `where a book lands on another`() = replay<Point, String>("drag-landings") { Dragging.landing(it.x, it.y, it.inList, it.canStack).name.lowercase() }

    @Test fun `which sections take a book`() = replay<String, Boolean>("drag-takes") { Stacks.standOn(it) }

    @Serializable
    data class Carried(val section: String, val status: String, val finishedOn: String?, val today: String)

    @Serializable
    data class Move(val kind: String, val status: String? = null, val suggested: String? = null)

    @Test fun `what a section does with a book`() = replay<Carried, Move?>("drag-moves") { q ->
        when (val move = Dragging.move(q.section, q.status, q.finishedOn, q.today)) {
            null -> null
            is SectionMove.Status -> Move("status", status = move.status)
            SectionMove.Undated -> Move("undated")
            is SectionMove.AskDay -> Move("pick_date", suggested = move.suggested)
        }
    }

    private val order = listOf("a", "b", "c", "d")

    @Test fun `it goes just before or after another`() {
        assertEquals(listOf("d", "a", "b", "c"), Dragging.beside(order, "d", "a", after = false))
        assertEquals(listOf("b", "c", "a", "d"), Dragging.beside(order, "a", "c", after = true))
        assertEquals(listOf("b", "c", "d", "a"), Dragging.beside(order, "a", "d", after = true))
        assertEquals("beside its neighbor nothing changes", order, Dragging.beside(order, "b", "a", after = true))
        assertEquals(order, Dragging.beside(order, "b", "c", after = false))
    }

    @Test fun `an order without the one or the other stays`() {
        assertEquals(order, Dragging.beside(order, "x", "a", after = false))
        assertEquals(order, Dragging.beside(order, "a", "x", after = false))
        assertEquals(order, Dragging.beside(order, "a", "a", after = true))
    }
}
