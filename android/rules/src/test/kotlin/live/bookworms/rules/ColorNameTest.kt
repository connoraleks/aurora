package live.bookworms.rules

import org.junit.Assert.assertEquals
import org.junit.Test

class ColorNameTest {
    @Test fun `a color is called what you'd call it`() {
        val names = mapOf(
            "#000000" to "Black", "#0e0c0b" to "Black", "#ffffff" to "White", "#808080" to "Gray", "#d0d0d0" to "Light gray", "#404040" to "Dark gray",
            "#2f6f73" to "Dark teal", "#5b8def" to "Light blue", "#f2a65a" to "Light orange", "#e53935" to "Red", "#6b4a7a" to "Muted purple",
            "#7a4b26" to "Brown", "#3b2414" to "Dark brown", "#fdd835" to "Yellow", "#43a047" to "Green", "#d81b60" to "Pink", "#ff0010" to "Red", "#3b3a6b" to "Dark blue",
        )
        assertEquals(names, names.keys.associateWith(::colorName))
    }

    @Test fun `hue, saturation and brightness give the same color back`() {
        for (hex in listOf("#000000", "#ffffff", "#808080", "#2f6f73", "#5b8def", "#f2a65a", "#e53935", "#6b4a7a", "#00ff00", "#0000ff", "#ff00ff", "#010203", "#fefdfc")) {
            val c = ColorMath.toHsv(ColorMath.rgb(hex))
            assertEquals(hex, ColorMath.toHex(ColorMath.fromHsv(c)))
        }
    }

    @Test fun `the ends of the hues meet`() {
        assertEquals("#ff0000", ColorMath.toHex(ColorMath.fromHsv(Hsv(360.0, 1.0, 1.0))))
        assertEquals("#ff0000", ColorMath.toHex(ColorMath.fromHsv(Hsv(0.0, 1.0, 1.0))))
    }
}
