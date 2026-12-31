package live.bookworms.rules

import kotlin.math.abs
import kotlin.math.floor
import kotlin.math.max
import kotlin.math.min
import kotlin.math.pow

/** Red, green and blue, 0 to 255. */
data class Rgb(val r: Double, val g: Double, val b: Double)

/** Hue in degrees, saturation and lightness 0 to 1. */
data class Hsl(val h: Double, val s: Double, val l: Double)

/** Hue in degrees, saturation and brightness 0 to 1, as a color picker has them. */
data class Hsv(val h: Double, val s: Double, val v: Double)

/** Color arithmetic, with the same numbers as src/domain/color.ts and ios/Shared/ColorMath.swift. */
object ColorMath {
    private val written = Regex("#([0-9a-fA-F]{6})")

    /** Halves round up, as they do in JavaScript. */
    private fun round(v: Double): Double = floor(v + 0.5)

    fun rounded(c: Rgb): Rgb = Rgb(round(c.r), round(c.g), round(c.b))

    /** Null for anything that isn't exactly "#rrggbb". */
    fun parseHex(hex: String): Rgb? {
        val n = written.matchEntire(hex)?.groupValues?.get(1)?.toInt(16) ?: return null
        return Rgb((n shr 16 and 255).toDouble(), (n shr 8 and 255).toDouble(), (n and 255).toDouble())
    }

    /** A color known to be written "#rrggbb"; black if it isn't. */
    fun rgb(hex: String): Rgb = parseHex(hex) ?: Rgb(0.0, 0.0, 0.0)

    fun toHex(c: Rgb): String =
        listOf(c.r, c.g, c.b).joinToString("", "#") { round(it.coerceIn(0.0, 255.0)).toInt().toString(16).padStart(2, '0') }

    /** [a] with [t] (0 to 1) of [b] in it. */
    fun mix(a: Rgb, b: Rgb, t: Double): Rgb = Rgb(a.r + (b.r - a.r) * t, a.g + (b.g - a.g) * t, a.b + (b.b - a.b) * t)

    /** How light a color looks, 0 (black) to 1 (white), as WCAG counts it. */
    fun luminance(c: Rgb): Double {
        fun channel(v: Double): Double {
            val s = v / 255
            return if (s <= 0.03928) s / 12.92 else ((s + 0.055) / 1.055).pow(2.4)
        }
        return 0.2126 * channel(c.r) + 0.7152 * channel(c.g) + 0.0722 * channel(c.b)
    }

    /** WCAG contrast: 1 (the same color) to 21 (black on white). */
    fun contrast(a: Rgb, b: Rgb): Double {
        val (x, y) = luminance(a) to luminance(b)
        return (max(x, y) + 0.05) / (min(x, y) + 0.05)
    }

    /** How colorful: 0 for grays, 1 for a pure hue. */
    fun chroma(c: Rgb): Double = (maxOf(c.r, c.g, c.b) - minOf(c.r, c.g, c.b)) / 255

    fun toHsl(c: Rgb): Hsl {
        val (r, g, b) = Rgb(c.r / 255, c.g / 255, c.b / 255)
        val most = maxOf(r, g, b)
        val least = minOf(r, g, b)
        val l = (most + least) / 2
        val d = most - least
        if (d == 0.0) return Hsl(0.0, 0.0, l)
        val h = when (most) {
            r -> ((g - b) / d + 6) % 6
            g -> (b - r) / d + 2
            else -> (r - g) / d + 4
        }
        return Hsl(h * 60, d / (1 - abs(2 * l - 1)), l)
    }

    fun fromHsl(h: Double, s: Double, l: Double): Rgb {
        val c = (1 - abs(2 * l - 1)) * s
        val x = c * (1 - abs((h / 60) % 2 - 1))
        val m = l - c / 2
        val (r, g, b) = when {
            h < 60 -> Rgb(c, x, 0.0)
            h < 120 -> Rgb(x, c, 0.0)
            h < 180 -> Rgb(0.0, c, x)
            h < 240 -> Rgb(0.0, x, c)
            h < 300 -> Rgb(x, 0.0, c)
            else -> Rgb(c, 0.0, x)
        }
        return Rgb(round((r + m) * 255), round((g + m) * 255), round((b + m) * 255))
    }

    fun toHsv(c: Rgb): Hsv {
        val most = maxOf(c.r, c.g, c.b)
        return Hsv(toHsl(c).h, if (most == 0.0) 0.0 else (most - minOf(c.r, c.g, c.b)) / most, most / 255)
    }

    fun fromHsv(c: Hsv): Rgb {
        val l = c.v * (1 - c.s / 2)
        return fromHsl(c.h % 360, if (l == 0.0 || l == 1.0) 0.0 else (c.v - l) / min(l, 1 - l), l)
    }
}
