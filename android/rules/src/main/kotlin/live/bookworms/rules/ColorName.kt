package live.bookworms.rules

/** What you'd call a color, for who can't see it: "Dark teal". */
fun colorName(hex: String): String {
    val c = ColorMath.rgb(hex)
    val (hue, saturation, light) = ColorMath.toHsl(c)
    val bright = ColorMath.toHsv(c).v
    if (bright < 0.12) return "Black"
    if (ColorMath.chroma(c) < 0.06) {
        return when {
            light > 0.94 -> "White"
            light > 0.68 -> "Light gray"
            light > 0.34 -> "Gray"
            else -> "Dark gray"
        }
    }
    val name = when {
        hue < 14 || hue >= 346 -> "red"
        hue < 42 -> if (light < 0.4) return if (light < 0.2) "Dark brown" else "Brown" else "orange"
        hue < 68 -> "yellow"
        hue < 165 -> "green"
        hue < 195 -> "teal"
        hue < 252 -> "blue"
        hue < 292 -> "purple"
        else -> "pink"
    }
    return when {
        light < 0.33 -> "Dark $name"
        saturation < 0.3 -> "Muted $name"
        light > 0.62 -> "Light $name"
        else -> name.replaceFirstChar { it.uppercaseChar() }
    }
}
