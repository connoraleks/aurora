package live.bookworms.rules

import kotlinx.serialization.Serializable
import org.junit.Test

class RingsTest {
    @Serializable
    private data class Ring(val value: Int, val target: Int, val closed: Boolean, val unit: String = "pages")

    @Test
    fun `what's left of today's goal`() = replay<Ring, String>("ring-to-go") { Rings.toGo(it.value, it.target, it.closed, it.unit) }
}
