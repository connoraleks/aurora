package live.bookworms.reader.page

import android.graphics.Paint
import android.graphics.Typeface
import android.graphics.fonts.Font
import android.graphics.fonts.FontFamily
import android.graphics.fonts.FontStyle
import java.io.IOException
import java.nio.ByteBuffer
import kotlin.math.abs
import live.bookworms.reader.book.Book
import live.bookworms.reader.css.FontFace

/**
 * A typeface with what lines of it need: how far they reach [up] and [down] from where the letters
 * stand, as a share of the size. Together that is one line's natural height.
 */
class Face(val typeface: Typeface, val up: Float, val down: Float, val hasSmallCaps: Boolean) {
    val line: Float get() = up + down
}

/** Finds typefaces by CSS's list of names: the book's own first, then the phone's. Any thread may ask. */
class Fonts(private val book: Book?) {
    private val declared = HashMap<String, MutableList<FontFace>>()
    private val files = HashMap<FontFace, Loaded?>()
    private val faces = HashMap<Triple<List<String>, Int, Boolean>, Face>()

    private class Loaded(val family: FontFamily, val up: Float, val down: Float, val hasSmallCaps: Boolean)

    /** A chapter's `@font-face` rules. A file is opened when its name is first asked for. */
    @Synchronized fun register(rules: List<FontFace>) {
        for (rule in rules) {
            val known = declared.getOrPut(rule.family.lowercase()) { ArrayList() }
            if (rule in known) continue
            known += rule
            faces.clear()
        }
    }

    @Synchronized fun typeface(families: List<String>, weight: Int, italic: Boolean): Face = faces.getOrPut(Triple(families, weight, italic)) {
        families.firstNotNullOfOrNull { named(it.lowercase(), weight, italic) } ?: phones(Typeface.SERIF, weight, italic)
    }

    private fun named(name: String, weight: Int, italic: Boolean): Face? {
        val ours = declared[name].orEmpty().sortedBy { abs(it.weight - weight) + if (it.italic == italic) 0 else 1000 }
        ours.firstNotNullOfOrNull { rule -> files.getOrPut(rule) { load(rule) } }?.let { found ->
            val style = FontStyle(weight.coerceIn(1, 1000), if (italic) FontStyle.FONT_SLANT_ITALIC else FontStyle.FONT_SLANT_UPRIGHT)
            return Face(Typeface.CustomFallbackBuilder(found.family).setStyle(style).setSystemFallback("serif").build(), found.up, found.down, found.hasSmallCaps)
        }
        return when (name) {
            in SERIF -> phones(Typeface.SERIF, weight, italic)
            in SANS -> phones(Typeface.SANS_SERIF, weight, italic)
            in MONOSPACE -> phones(Typeface.MONOSPACE, weight, italic)
            else -> null
        }
    }

    /**
     * The phone's own. Theirs say they need far more room than they fill, and each phone's maker can
     * have put in others, so their lines are as high as the iPhone's: 1.2 times the size.
     */
    private fun phones(family: Typeface, weight: Int, italic: Boolean) = Face(Typeface.create(family, if (weight >= 600) 700 else 400, italic), 0.95f, 0.25f, false)

    /** The first of its files that opens. */
    private fun load(rule: FontFace): Loaded? = rule.sources.firstNotNullOfOrNull { source ->
        try {
            val data = Sfnt.plain(book?.data(source) ?: return null) ?: return@firstNotNullOfOrNull null
            val bytes = ByteBuffer.allocateDirect(data.size).put(data).apply { flip() }
            // What the book says of it counts, so what it lacks is made: a slant, a heavier stroke.
            val font = Font.Builder(bytes).setWeight(rule.weight.coerceIn(1, 1000))
                .setSlant(if (rule.italic) FontStyle.FONT_SLANT_ITALIC else FontStyle.FONT_SLANT_UPRIGHT).build()
            val family = FontFamily.Builder(font).build()
            val size = Paint().apply { typeface = Typeface.CustomFallbackBuilder(family).build(); textSize = 1000f }.fontMetrics
            val (up, down) = (size.leading - size.ascent) / 1000 to size.descent / 1000
            // A file that says it needs no room, or the room of ten lines, is wrong about it.
            val fits = up >= 0.3f && down >= 0 && up + down <= 4
            Loaded(family, if (fits) up else 0.95f, if (fits) down else 0.25f, Sfnt.hasSmallCaps(data))
        } catch (_: IOException) {
            null
        } catch (_: IllegalArgumentException) {
            null
        }
    }

    private companion object {
        val SERIF = setOf("serif", "cursive", "fantasy", "ui-serif", "georgia", "times", "times new roman", "palatino", "baskerville")
        val SANS = setOf("sans-serif", "system-ui", "-apple-system", "ui-sans-serif", "roboto", "helvetica", "helvetica neue", "arial", "verdana", "tahoma")
        val MONOSPACE = setOf("monospace", "ui-monospace", "courier", "courier new", "menlo", "monaco")
    }
}
