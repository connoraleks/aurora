package live.bookworms.reader.page

import android.text.Layout
import android.text.SpannableStringBuilder
import android.text.Spanned.SPAN_EXCLUSIVE_EXCLUSIVE
import android.text.StaticLayout
import android.text.TextDirectionHeuristics
import android.text.TextPaint
import android.text.style.LeadingMarginSpan
import android.text.style.TabStopSpan
import android.util.SizeF
import java.util.Locale
import kotlin.math.floor
import kotlin.math.min
import kotlin.math.roundToInt
import live.bookworms.reader.css.Align
import live.bookworms.reader.css.ComputedStyle
import live.bookworms.reader.css.LetterCase
import live.bookworms.reader.css.Vertical
import live.bookworms.reader.text.Block
import live.bookworms.reader.text.BlockKind
import live.bookworms.reader.text.ImageRef
import live.bookworms.reader.text.LINE_BREAK
import live.bookworms.reader.text.PICTURE

/** How a paragraph stands on its page, in points. */
data class Paragraph(
    val align: Align,
    /** Where its first line starts, and the others. */
    val first: Double, val head: Double,
    /** How far its lines end before the column does, below zero. */
    val tail: Double,
    val before: Double, val after: Double,
    /** Times its letters' natural height. */
    val line: Double,
    /** Room above it when it opens a page. Taken instead of [before]. */
    val top: Double = 0.0,
)

/** A block with its lines, ready for pages. Lengths are in pixels. */
class SetBlock internal constructor(
    /** Where it starts in what is shown. */
    val start: Int,
    /** What it says, letter for letter in the same places as shown. */
    val words: String,
    val paragraph: Paragraph,
    /** The size and rise of its first letters, in points. Null when it shows none. */
    internal val firstSize: Double?, internal val firstRise: Double,
    /** Null when it shows nothing. */
    internal val layout: StaticLayout?,
    internal val x: Float,
    internal val isHeading: Boolean,
    val opensPage: Boolean,
    internal val pictures: List<String?>,
) {
    internal val lines get() = layout?.lineCount ?: 0
}

/** Turns a chapter into paragraphs, the book's way or the reader's. [density] is how many pixels a point has. */
class Typesetter(
    private val style: TextStyle, internal val density: Float, private val fonts: Fonts, private val pictures: Pictures?, private val locale: Locale = Locale.ROOT,
) {
    private val isOwn = style.mode == TextStyle.Mode.OWN
    private val ownSize = style.baseSize * style.sizeScale
    internal val ink = Ink()

    /** What is shown, block by block, each a character apart from the next. */
    class Setting(val blocks: List<SetBlock>, val places: List<OffsetMap.Piece>) {
        val length: Int get() = blocks.lastOrNull()?.let { it.start + it.words.length } ?: 0
    }

    /** [width] and [height] are the column's, in points. */
    fun set(blocks: List<Block>, width: Double, height: Double): Setting {
        val done = ArrayList<SetBlock>()
        val places = ArrayList<OffsetMap.Piece>()
        var start = 0
        var previous: Block? = null
        var previousIsPage = false
        for (block in blocks) {
            val isPage = isPageOfItsOwn(block, width, height)
            val opens = start == 0 || block.breakBefore || previous?.breakAfter == true || isPage || previousIsPage
            var paragraph = paragraph(block, previous, isPage).let { it.copy(before = min(it.before, height / 4), after = min(it.after, height / 4)) }
            // What opens a page has its room above it there too.
            if (opens && paragraph.before > 0) paragraph = paragraph.copy(top = paragraph.before, before = 0.0)
            val made = Line(block, paragraph, width, height, isPage).made(start, opens, places)
            done += made
            start += made.words.length + 1
            previous = block
            previousIsPage = isPage
        }
        return Setting(done, places)
    }

    // Paragraphs

    private fun paragraph(block: Block, previous: Block?, isPage: Boolean): Paragraph {
        val s = block.style
        val above = maxOf(0.0, s.marginTop - (previous?.style?.marginBottom ?: 0.0)) * style.sizeScale
        val below = s.marginBottom * style.sizeScale
        if (block.kind == BlockKind.Image || block.kind == BlockKind.Rule) {
            val (before, after) = if (isPage) 0.0 to 0.0 else if (isOwn) 6.0 to 6.0 else above to below
            return Paragraph(Align.CENTER, s.marginLeft, s.marginLeft, -s.marginRight, before, after, 1.0)
        }
        val isHeading = block.kind is BlockKind.Heading
        val isItem = block.kind is BlockKind.ListItem
        val hanging = maxOf(0.0, s.marginLeft - (if (isOwn) ownSize else s.fontSize * style.sizeScale) * 1.5)
        if (!isOwn) {
            return Paragraph(
                align = if (style.justified && s.textAlign == Align.START) Align.JUSTIFY else s.textAlign,
                first = if (isItem) hanging else maxOf(0.0, s.marginLeft + s.textIndent),
                head = s.marginLeft, tail = -s.marginRight, before = above, after = below,
                line = s.lineHeight?.let { maxOf(0.8, it / 1.2) } ?: style.lineHeight,
            )
        }
        val isCentered = s.textAlign == Align.CENTER
        val goesOn = block.kind == BlockKind.Paragraph && previous?.kind == BlockKind.Paragraph && !block.breakBefore && !isCentered
        val (before, after) = when {
            isHeading -> 1.5 to 0.75
            isItem -> 0.25 to 0.0
            block.kind == BlockKind.Preformatted -> 0.5 to 0.5
            else -> 0.0 to 0.0
        }
        return Paragraph(
            align = if (isCentered || isHeading && s.textAlign != Align.START) Align.CENTER else if (style.justified && !isHeading) Align.JUSTIFY else Align.START,
            first = if (isItem) hanging else s.marginLeft + if (goesOn) ownSize * 1.5 else 0.0,
            head = s.marginLeft, tail = -s.marginRight, before = before * ownSize, after = after * ownSize, line = style.lineHeight,
        )
    }

    // Words

    /** One block's words with their looks, while they are put together. */
    private inner class Line(val block: Block, val paragraph: Paragraph, val width: Double, val height: Double, val isPage: Boolean) {
        private val shown = SpannableStringBuilder()
        private val words = StringBuilder()
        private val alts = ArrayList<String?>()
        private var firstSize: Double? = null
        private var firstRise = 0.0

        // However deep it is in, some of each line is on the page.
        private val first = min(paragraph.first, maxOf(0.0, width - NARROWEST))
        private val head = min(paragraph.head, maxOf(0.0, width - NARROWEST))

        fun made(start: Int, opens: Boolean, places: MutableList<OffsetMap.Piece>): SetBlock {
            val lead = block.runs.firstOrNull()?.style ?: block.style
            (block.kind as? BlockKind.ListItem)?.marker?.takeIf { it.isNotEmpty() }?.let { add("$it\t", lead) }
            if (block.kind == BlockKind.Rule) add("*\u2003*\u2003*", block.style) { it.text.mixed(it.background, 0.5).argb }
            for (run in block.runs) {
                val at = shown.length
                if (run.image != null) {
                    if (!addPicture(run.image)) continue
                } else {
                    val color = run.style.color
                    if (run.link == null) add(run.text, run.style) { it.words(if (isOwn) null else color).argb } else add(run.text, run.style) { it.link.argb }
                }
                if (run.link != null && shown.length > at) span(LinkSpan(run.link, if (run.isNoteRef) run.link.substringAfter('#', "").ifEmpty { null } else null), at)
                if (!run.isGenerated) places += OffsetMap.Piece(start + at, run.at.start, run.at.length)
            }
            val x = min(first, head)
            return SetBlock(
                start, words.toString(), paragraph, firstSize, firstRise,
                if (shown.isEmpty()) null else layout(lead, x), px(x), block.kind is BlockKind.Heading, opens, alts,
            )
        }

        private fun span(what: Any, from: Int, to: Int = shown.length) = shown.setSpan(what, from, to, SPAN_EXCLUSIVE_EXCLUSIVE)

        private fun add(text: String, look: ComputedStyle, color: (PageTheme) -> Int = { it.text.argb }) {
            val size = size(look)
            val rise = when (look.vertical) { Vertical.SUP -> size * 0.33; Vertical.SUB -> -size * 0.2; Vertical.BASELINE -> 0.0 }
            if (firstSize == null) {
                firstSize = size
                firstRise = rise
            }
            words.append(text)
            val face = face(look)
            fun piece(text: String, scale: Float) {
                val at = shown.length
                shown.append(text)
                val spacing = if (isOwn) 0f else px(look.letterSpacing * style.sizeScale)
                span(Letters(face, px(size) * scale, spacing, look.smallCaps && face.hasSmallCaps, px(rise), look.underline, look.strikethrough, ink, color), at)
            }
            val cased = cased(text, look.letterCase).replace(LINE_BREAK, '\n')
            if (!look.smallCaps || face.hasSmallCaps) return piece(cased, 1f)
            // Without small capitals in the typeface: capitals, smaller, as browsers do.
            var from = 0
            while (from < cased.length) {
                val small = cased[from].isSmall()
                var to = from + 1
                while (to < cased.length && cased[to].isSmall() == small) to++
                val part = cased.substring(from, to)
                if (small) piece(String(CharArray(part.length) { part[it].uppercaseChar() }), 0.7f) else piece(part, 1f)
                from = to
            }
        }

        private fun addPicture(image: ImageRef): Boolean {
            val natural = pictures?.size(image.href) ?: return false
            val (wide, high) = pictureSize(natural, image, block, width, height, isPage, paragraph.line)
            val at = shown.length
            shown.append(PICTURE)
            words.append(PICTURE)
            alts += image.alt
            span(PictureSpan(image.href, px(wide).roundToInt(), px(high).roundToInt(), pictures), at)
            return true
        }

        private fun layout(lead: ComputedStyle, x: Double): StaticLayout {
            val size = size(lead)
            val plain = Letters(face(lead), px(size))
            val paint = TextPaint(TextPaint.ANTI_ALIAS_FLAG or TextPaint.SUBPIXEL_TEXT_FLAG).apply { textLocale = locale; typeface = plain.face.typeface; textSize = plain.size }
            span(Lines(paragraph.line.toFloat(), plain.takeIf { block.kind != BlockKind.Image }), 0)
            // Only its very first line is its first: what follows a line break isn't.
            val end = shown.indexOf('\n').let { if (it < 0) shown.length else it + 1 }
            val (opening, others) = px(first - x).roundToInt() to px(head - x).roundToInt()
            if (opening != 0 || others != 0) {
                span(LeadingMarginSpan.Standard(opening, others), 0, end)
                if (end < shown.length) span(LeadingMarginSpan.Standard(others), end)
            }
            if ('\t' in shown) {
                val (stop, step) = if (block.kind is BlockKind.ListItem) head - x to size * 2 else CELL to CELL
                for (i in 0 until 12) span(TabStopSpan.Standard(px(stop + i * step).roundToInt()), 0)
            }
            val asIs = block.kind == BlockKind.Preformatted
            val hyphenates = style.hyphenate && !asIs && block.kind !is BlockKind.Heading
            return StaticLayout.Builder.obtain(shown, 0, shown.length, paint, px(maxOf(NARROWEST, width - x + paragraph.tail)).toInt())
                .setAlignment(
                    when (paragraph.align) {
                        Align.CENTER -> Layout.Alignment.ALIGN_CENTER
                        Align.END -> Layout.Alignment.ALIGN_OPPOSITE
                        else -> Layout.Alignment.ALIGN_NORMAL
                    },
                )
                .setJustificationMode(if (paragraph.align == Align.JUSTIFY && !asIs) Layout.JUSTIFICATION_MODE_INTER_WORD else Layout.JUSTIFICATION_MODE_NONE)
                .setBreakStrategy(if (asIs) Layout.BREAK_STRATEGY_SIMPLE else Layout.BREAK_STRATEGY_HIGH_QUALITY)
                .setHyphenationFrequency(if (hyphenates) Layout.HYPHENATION_FREQUENCY_NORMAL else Layout.HYPHENATION_FREQUENCY_NONE)
                .setTextDirection(TextDirectionHeuristics.FIRSTSTRONG_LTR)
                .setIncludePad(false)
                .setUseLineSpacingFromFallbacks(true)
                .build()
        }

        private fun size(look: ComputedStyle): Double {
            if (!isOwn) return look.fontSize * style.sizeScale
            val kind = block.kind
            return ownSize * (if (kind is BlockKind.Heading) HEADINGS.getOrElse(kind.level - 1) { 1.0 } else 1.0) *
                (if (kind == BlockKind.Preformatted) 0.9 else 1.0) * (if (look.vertical != Vertical.BASELINE) 0.75 else 1.0)
        }

        private fun face(look: ComputedStyle): Face {
            val weight = if (!isOwn) look.fontWeight else if (block.kind is BlockKind.Heading || look.fontWeight >= 600) 700 else 400
            val families = when {
                !isOwn -> look.fontFamilies
                look.fontFamilies.firstOrNull()?.lowercase() == "monospace" -> listOf("monospace")
                else -> listOf(style.fontFamily ?: "serif")
            }
            return fonts.typeface(families, if (style.bold) maxOf(weight, 700) else weight, look.italic)
        }
    }

    private fun px(points: Double) = (points * density).toFloat()

    /** In capitals or not, only where that keeps every letter in its place. */
    private fun cased(text: String, case: LetterCase): String {
        val made = when (case) {
            LetterCase.NONE -> return text
            LetterCase.UPPERCASE -> text.uppercase()
            LetterCase.LOWERCASE -> text.lowercase()
            LetterCase.CAPITALIZE -> String(CharArray(text.length) { i -> if (i == 0 || !text[i - 1].isLetterOrDigit() && text[i - 1] !in "'\u2019") text[i].titlecaseChar() else text[i] })
        }
        return if (made.length == text.length) made else text
    }

    private fun Char.isSmall() = isLowerCase() && uppercaseChar() != this

    // Pictures

    private fun room(block: Block, width: Double) = maxOf(NARROWEST, width - block.style.marginLeft - block.style.marginRight)

    /** A cover or a map is a page of its own. After a page break half a page is enough for that: less is an ornament. */
    private fun isPageOfItsOwn(block: Block, width: Double, height: Double): Boolean {
        if (block.kind != BlockKind.Image) return false
        val natural = block.runs.firstNotNullOfOrNull { it.image }?.let { pictures?.size(it.href) } ?: return false
        return natural.height * min(1.0, room(block, width) / natural.width) >= height * if (block.breakBefore) 0.5 else 0.7
    }

    private fun pictureSize(natural: SizeF, ref: ImageRef, block: Block, width: Double, height: Double, isPage: Boolean, line: Double): Pair<Double, Double> {
        val most = room(block, width)
        val size = block.style.fontSize
        val shape = natural.height.toDouble() / natural.width
        val tall = ref.height?.points(size, percentOf = height)
        val wide = ref.width?.points(size, percentOf = most) ?: tall?.let { it / shape } ?: natural.width.toDouble()
        val high = tall ?: (wide * shape)
        if (wide <= 0 || high <= 0) return 0.0 to 0.0
        // The whole line with it has to fit on a page.
        val smaller = minOf(1.0, most / wide, height * (if (isPage) 0.9 else 0.7) / maxOf(1.0, line) / high)
        return floor(wide * smaller) to floor(high * smaller)
    }

    private companion object {
        val HEADINGS = listOf(1.6, 1.35, 1.2, 1.1)

        /** The least room a line gets, in points. */
        const val NARROWEST = 40.0

        /** Where the cells of a table's row line up, in points. */
        const val CELL = 28.0
    }
}
