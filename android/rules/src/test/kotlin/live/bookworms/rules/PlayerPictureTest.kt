package live.bookworms.rules

import org.junit.Assert.assertEquals
import org.junit.Test

class PlayerPictureTest {
    private fun color(dot: String) = 0xFF shl 24 or dot.removePrefix("#").toInt(16)

    @Test
    fun `clears a picture up like the website`() = replay<List<String>, List<Int>>("player-picture") { dots ->
        val pixels = IntArray(dots.size) { color(dots[it]) }
        PlayerPicture.clear(pixels)
        pixels.map { pixel ->
            assertEquals("gray, and nothing shows through", 0xFF shl 24 or ((pixel and 0xFF) * 0x010101), pixel)
            pixel and 0xFF
        }
    }

    @Test
    fun `a picture without dots is left alone`() = PlayerPicture.clear(IntArray(0))
}
