package live.bookworms.rules

import java.text.Normalizer
import java.util.Locale
import kotlin.math.abs
import kotlin.math.floor
import kotlin.math.max
import kotlin.math.min
import kotlinx.serialization.Serializable

/** The lettering of a spine, by its book's genre. [upper] is in capitals, a little spaced, and [scale] how big it's set against the others. */
enum class SpineStyle(val upper: Boolean, internal val scale: Double, internal val advances: IntArray) {
    Engraved(true, 0.9, SpineAdvances.engraved),
    Tech(true, 0.82, SpineAdvances.tech),
    Condensed(true, 1.0, SpineAdvances.condensed),
    Poster(true, 1.15, SpineAdvances.poster),
    Heavy(true, 1.0, SpineAdvances.heavy),
    Bookish(false, 0.85, SpineAdvances.bookish),
    Rounded(false, 0.95, SpineAdvances.rounded),
    Plain(false, 0.9, SpineAdvances.plain),
    ;

    internal companion object {
        private val suiting: Map<String, SpineStyle> = listOf(
            Engraved to listOf("fantasy", "historical-fiction", "religion"),
            Tech to listOf("science-fiction", "science"),
            Condensed to listOf("horror", "true-crime", "mystery"),
            Poster to listOf("thriller", "young-adult", "adventure", "business"),
            Heavy to listOf("dystopian"),
            Bookish to listOf("classics", "literary-fiction", "poetry", "history", "biography", "memoir", "philosophy", "short-stories", "politics", "plays"),
            Rounded to listOf("humor", "children", "cooking", "graphic-novels", "self-help"),
        ).flatMap { (style, genres) -> genres.map { it to style } }.toMap()

        fun of(genre: String?): SpineStyle = suiting[genre] ?: Plain
    }
}

/** One line, or two when that sets it bigger. */
data class SpineTitle(val box: SpineBox, val lines: List<String>, val size: Double)

/** The author's surname, down the spine in capitals or, between raised bands, level [across] it in the title's face. */
data class SpineAuthor(val box: SpineBox, val text: String, val size: Double, val across: Boolean)

/** How one spine is drawn. Every size is a share of the shelf's height, the tallest a spine can be. */
data class SpineLayout(
    val width: Double, val height: Double, val style: SpineStyle, val binding: SpineBinding, /** Painted in this order, under the lettering. */ val marks: List<SpineMark>,
    val title: SpineTitle, /** Null when it would crowd the title. */ val author: SpineAuthor?,
)

/** A cover's colors: the one covering most of it, its most distinct one, and one that reads on the first. Each "#rrggbb". */
@Serializable
data class SpinePalette(val base: String, val accent: String, val ink: String)

/** What a spine is painted with. Lettering on a block of the accent stands on [plate] in [plateInk], and on a pasted label on [paper] in [paperInk]. */
@Serializable
data class SpinePaint(val base: String, val accent: String, val ink: String, val plate: String, val plateInk: String, val paper: String, val paperInk: String)

/**
 * Book spines, each drawn from what's known about the book: as thick as its pages make it, a little
 * taller or shorter by its title, in its cover's colors, bound and lettered to suit its genre. The
 * same numbers as src/domain/spines.ts and ios/Shared/Spines.swift.
 */
object Spines {
    // Size

    private const val DEFAULT_PAGES = 320
    private const val MOST_PAGES = 5000
    private const val THINNEST = 0.11
    private const val THICKEST = 0.36

    /** How much thicker than life. */
    private const val THICKEN = 1.35
    private const val SHORTEST = 0.86

    /** Your copy's pages, else the book's, else a usual length. */
    fun pages(copy: Int?, book: Int?): Int = listOf(copy, book).firstNotNullOfOrNull { it?.takeIf { pages -> pages > 0 } }?.coerceAtMost(MOST_PAGES) ?: DEFAULT_PAGES

    private fun width(pages: Int): Double = round4(((pages / 444.0 + 0.06) / 8.25 * THICKEN).coerceIn(THINNEST, THICKEST))
    private fun height(of: String): Double = round4(SHORTEST + (1 - SHORTEST) * hash(of))

    /** FNV-1a, as 0 to 1. */
    private fun hash(text: String): Double {
        var h = 2166136261u
        for (letter in text) h = (h xor letter.code.toUInt()) * 16777619u
        return h.toDouble() / 4294967295.0
    }

    // Lettering

    /** Spines thinner than this give the title the whole length. */
    private const val AUTHOR_FROM = 0.17

    /** What's added between capitals, and between the author's: shares of the type size. */
    const val CAPS_TRACKING = 0.04
    const val AUTHOR_TRACKING = 0.08
    const val LINE_HEIGHT = 1.12

    /** One line of a title takes at most this much of the room across. */
    private const val ONE_LINE = 0.62

    /** Two lines are used when they set the title at least this much bigger. */
    private const val TWO_LINE_GAIN = 1.12

    /** A title that would come out smaller than this is set without its subtitle. */
    private const val TITLE_SMALL = 0.042

    /** From this size a title reads comfortably, so it gives up room to the author only down to here. */
    private const val TITLE_GOOD = 0.05

    /** One too long even for this is cut short. */
    private const val TITLE_LEAST = 0.028
    private const val AUTHOR_SIZE = 0.047
    private const val AUTHOR_LONGEST = 0.25
    private const val AUTHOR_LEAST = 0.03

    /** The author goes on when the title keeps this much of the size it has alone. */
    private const val AUTHOR_COST = 0.68

    private val spaces = Regex("""[\s\p{Z}\uFEFF]+""")
    private val accent = Regex("""\p{M}""")

    /** Curly apostrophes don't sit right down a spine. */
    private fun text(words: String): String = words.replace('\u2018', '\'').replace('\u2019', '\'').replace(spaces, " ").trim()

    private fun surname(author: String?): String? = text(author.orEmpty().replace(".", ". ")).split(" ").lastOrNull { it.isNotEmpty() }

    /** Without a subtitle or a series' note. */
    private fun mainTitle(title: String): String = listOf(": ", " (", " [", " - ", " \u2013 ", " \u2014 ").fold(title) { short, mark -> short.substringBefore(mark) }.trim().ifEmpty { title.trim() }

    /** How long a line runs at type size 1. */
    private fun length(line: String, upper: Boolean, tracking: Double, advances: IntArray): Double {
        val letters = Normalizer.normalize(if (upper) line.uppercase(Locale.ROOT) else line, Normalizer.Form.NFD)
        var sum = 0.0
        letters.codePoints().forEach { code ->
            if (accent.matches(String(Character.toChars(code)))) return@forEach
            // Chinese, Japanese and Korean are square, others average.
            sum += (advances.getOrNull(code - 32) ?: if (code >= 0x2e80) 1050 else 640) / 1000.0 + tracking
        }
        return sum
    }

    private fun length(line: String, style: SpineStyle) = length(line, style.upper, if (style.upper) CAPS_TRACKING else 0.0, style.advances)

    /** As big as it goes in its box: on one line, or on two when that's clearly bigger. */
    private fun fit(title: String, style: SpineStyle, box: SpineBox, most: Double): SpineTitle {
        val fits = { line: String -> box.h / max(0.01, length(line, style)) }
        val one = minOf(most * style.scale, box.w * ONE_LINE * max(1.0, style.scale), fits(title))
        split(title)?.let { lines ->
            val two = minOf(most * style.scale * 0.86, box.w / (2 * LINE_HEIGHT), minOf(fits(lines[0]), fits(lines[1])))
            if (two > one * TWO_LINE_GAIN) return SpineTitle(box, lines, two)
        }
        return SpineTitle(box, listOf(title), one)
    }

    /** At the space nearest its middle. Null for one word. */
    private fun split(title: String): List<String>? {
        val at = title.indices.filter { title[it] == ' ' }.minByOrNull { abs(it - title.length / 2.0) } ?: return null
        return listOf(title.substring(0, at), title.substring(at + 1))
    }

    /** With its [series]' key every book of it is bound alike and as tall. */
    fun layout(title: String, author: String?, pages: Int, genre: String?, series: String? = null): SpineLayout {
        val key = series?.ifEmpty { null } ?: title
        val width = width(pages)
        val height = height(key)
        val style = SpineStyle.of(genre)
        val binding = SpineBinding.of(genre, hash("$key|spine"))
        val full = text(title).ifEmpty { "Untitled" }

        fun set(long: Double): Pair<SpineFrame, SpineTitle> {
            val frame = SpineFrame.of(binding, width, height, long)
            val set = fit(full, style, frame.title, frame.titleMost)
            val short = if (set.size < TITLE_SMALL) fit(mainTitle(full), style, frame.title, frame.titleMost) else set
            return frame to if (short.size > set.size) short else set
        }

        var (frame, set) = set(0.0)
        var by: SpineAuthor? = null
        surname(author)?.takeIf { width >= AUTHOR_FROM }?.let { name ->
            val across = binding == SpineBinding.Bands
            val long = if (across) length(name, style) else length(name, true, AUTHOR_TRACKING, SpineAdvances.author)
            val (framed, titled) = set(if (across) 1.0 else min(AUTHOR_LONGEST, long * AUTHOR_SIZE + 0.01))
            val box = framed.author!!
            val size = minOf(AUTHOR_SIZE, if (across) box.h * 0.8 else width * 0.42, (if (across) box.w else box.h) / long)
            // A jacket is made to carry its author, so there the title gives up more.
            val least = if (binding == SpineBinding.Jacket) AUTHOR_COST * 0.75 else AUTHOR_COST
            if (size >= AUTHOR_LEAST && titled.size >= min(set.size * 0.95, max(TITLE_GOOD, set.size * least))) {
                frame = framed
                set = titled
                by = SpineAuthor(box.rounded(), name, round4(size), across)
            }
        }
        return SpineLayout(
            width, height, style, binding, frame.marks.map { it.copy(box = it.box.rounded()) },
            SpineTitle(frame.title.rounded(), set.lines, round4(max(set.size, TITLE_LEAST))), by,
        )
    }

    private fun SpineBox.rounded() = SpineBox(round4(x), round4(y), round4(w), round4(h))

    /** Halves round up, as they do in JavaScript. */
    private fun round4(v: Double): Double = floor(v * 10000 + 0.5) / 10000

    /** Which stand in each row: in order, as many as fit in its [room] with a [gap] between them. */
    fun rows(widths: List<Double>, room: Double, gap: Double): List<List<Int>> {
        val rows = mutableListOf<MutableList<Int>>()
        var used = 0.0
        widths.forEachIndexed { i, width ->
            if (rows.isEmpty() || used + gap + width > room) {
                rows += mutableListOf(i)
                used = width
            } else {
                rows.last() += i
                used += gap + width
            }
        }
        return rows
    }

    // Colors

    private const val READS = 4.5
    private val cream = ColorMath.rgb("#f4ebdd")
    private val ink = ColorMath.rgb("#1b1a1f")
    private val light = Rgb(250.0, 243.0, 230.0)
    private val dark = Rgb(20.0, 18.0, 22.0)
    private val white = Rgb(255.0, 255.0, 255.0)
    private val black = Rgb(0.0, 0.0, 0.0)
    private val label = ColorMath.rgb("#efe3c8")

    /** [color] mixed toward [target] a little at a time until it reads on [other]. */
    private fun untilReads(color: Rgb, other: Rgb, target: Rgb): Rgb {
        var c = color
        repeat(40) { if (ColorMath.contrast(c, other) < READS + 0.1) c = ColorMath.rounded(ColorMath.mix(c, target, 0.12)) }
        return c
    }

    private fun Rgb.lettering(): Rgb = if (ColorMath.contrast(ink, this) >= ColorMath.contrast(cream, this)) ink else cream

    /**
     * A palette as it would come off a press: no pure black cloth, no colors only a screen can show.
     * The lettering reads at 4.5:1 on whatever it stands on.
     */
    fun paint(palette: SpinePalette): SpinePaint {
        val cover = ColorMath.rgb(palette.base)
        val vivid = ColorMath.rgb(palette.accent)
        var (h, s, l) = ColorMath.toHsl(cover)
        if (l < 0.13) {
            if (ColorMath.chroma(cover) < 0.06 && ColorMath.chroma(vivid) > 0.2) {
                h = ColorMath.toHsl(vivid).h
                s = 0.1
            }
            s = min(s, 0.26)
            l = 0.085 + l * 0.5
        } else {
            s = min(s, if (l > 0.3 && l < 0.7) 0.62 else 0.7)
            if (l > 0.93) l = 0.91
            if (ColorMath.chroma(cover) > 0.7) {
                l = min(l, 0.36)
                s = min(s, 0.56)
            }
        }
        var base = ColorMath.fromHsl(h, s, l)
        val isDark = ColorMath.contrast(light, base) >= ColorMath.contrast(dark, base)
        var accent = if (ColorMath.chroma(vivid) <= 0.55) vivid else ColorMath.toHsl(vivid).let { ColorMath.fromHsl(it.h, min(it.s, 0.66), it.l.coerceIn(0.5, 0.68)) }
        val title = untilReads(if (palette.ink == palette.accent) accent else ColorMath.rgb(palette.ink), base, if (isDark) light else dark)
        // A cloth in between light and dark carries neither, so it gives way.
        repeat(20) { if (ColorMath.contrast(title, base) < READS) base = ColorMath.rounded(ColorMath.mix(base, if (isDark) black else white, 0.06)) }
        if (ColorMath.contrast(accent, base) < 1.9) accent = ColorMath.rounded(ColorMath.mix(accent, if (isDark) light else dark, 0.35))

        val plateInk = accent.lettering()
        val plate = untilReads(accent, plateInk, if (plateInk == ink) white else black)
        val paper = ColorMath.rounded(if (ColorMath.luminance(base) > 0.3) ColorMath.mix(base, black, 0.72) else ColorMath.mix(label, accent, 0.1))
        val (a, b, c, d) = listOf(base, accent, title, plate).map(ColorMath::toHex)
        return SpinePaint(a, b, c, d, ColorMath.toHex(plateInk), ColorMath.toHex(paper), ColorMath.toHex(paper.lettering()))
    }

    private val cloths = listOf(
        SpinePalette("#2f3e5c", "#c9a45c", "#f4ebdd"), // navy, gold
        SpinePalette("#6b2630", "#e2c08d", "#f4ebdd"), // oxblood
        SpinePalette("#2e4a3a", "#d8c49a", "#f4ebdd"), // bottle green
        SpinePalette("#d9cdb4", "#7a3b2e", "#1b1a1f"), // linen
        SpinePalette("#3a3340", "#b9a2d0", "#f4ebdd"), // plum
        SpinePalette("#8a5a2b", "#f0d9a8", "#f4ebdd"), // tan leather
        SpinePalette("#c4d3d6", "#2f5560", "#1b1a1f"), // duck egg
        SpinePalette("#1f2429", "#d06a4e", "#f4ebdd"), // charcoal, coral
    )

    /** For a book whose cover nobody read yet, or without one: always the same for a title. */
    fun cloth(title: String): SpinePalette = cloths[floor(hash(title) * cloths.size).toInt() % cloths.size]

    /** Null for what isn't three colors, or can't be read. */
    fun checked(base: String?, accent: String?, ink: String?): SpinePalette? {
        val (b, i) = (base?.let(ColorMath::parseHex) ?: return null) to (ink?.let(ColorMath::parseHex) ?: return null)
        if (accent?.let(ColorMath::parseHex) == null || ColorMath.contrast(b, i) < READS - 0.01) return null
        return SpinePalette(base.lowercase(), accent.lowercase(), ink.lowercase())
    }
}
