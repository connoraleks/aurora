package live.bookworms.reader.page

import android.graphics.Canvas
import android.graphics.RectF
import android.text.Spanned
import kotlin.math.hypot
import kotlin.math.min
import live.bookworms.reader.text.Block
import live.bookworms.reader.text.ChapterContent
import live.bookworms.reader.text.PICTURE

/** What is behind a link: a path in the book and its "#part", or a web address. A [note] is the footnote it asks for. */
data class PageLink(val target: String, val note: String?)

/**
 * A chapter on pages. Made on any thread, drawn on any thread. Lengths are in pixels from the top
 * left of the column of words; the margins around it are the page's own business.
 */
class ChapterPages private constructor(
    private val blocks: List<SetBlock>, private val map: OffsetMap, private val length: Int, private val pages: List<Page>, private val height: Int, private val ink: Ink, private val density: Float,
) {
    /** Lines [first] to [last] of a block, [y] from the page's top. */
    private class Piece(val block: SetBlock, val first: Int, val last: Int, val y: Int) {
        val layout = block.layout!!
        val top = layout.getLineTop(first)
        val bottom = y + layout.getLineBottom(last) - top
    }

    private class Page(val start: Int, val pieces: List<Piece>)

    val count: Int get() = pages.size

    /** What is shown on a page, by its place among all that is shown in the chapter. */
    fun range(page: Int): IntRange = pages[page].start until (pages.getOrNull(page + 1)?.start ?: length)

    /** The page this place of the book is on. */
    fun pageAt(canonical: Int): Int {
        val shown = map.shown(canonical)
        return pages.binarySearchBy(shown) { it.start }.let { if (it < 0) maxOf(0, -it - 2) else it }
    }

    /** The place in the book a page starts at. */
    fun canonicalStart(page: Int): Int = map.canonical(pages[page].start)

    /** How far down a page's words go. */
    fun bottom(page: Int): Int = pages[page].pieces.lastOrNull()?.bottom ?: 0

    /** What a page says, for reading it out. A picture is what the book calls it. */
    fun text(page: Int): String = buildString {
        val range = range(page)
        for (block in blocks) {
            if (block.start + block.words.length < range.first || block.start > range.last) continue
            if (isNotEmpty()) append('\n')
            var picture = 0
            for ((i, c) in block.words.withIndex()) {
                val isPicture = c == PICTURE
                if (block.start + i in range) { if (isPicture) append(block.pictures.getOrNull(picture).orEmpty()) else append(c) }
                if (isPicture) picture++
            }
        }
    }.trim()

    fun draw(canvas: Canvas, page: Int, theme: PageTheme): Unit = synchronized(ink) {
        ink.theme = theme
        val saved = canvas.save()
        if (bottom(page) > height) canvas.clipRect(-SLACK, -SLACK, SLACK, height)
        for (piece in pages[page].pieces) {
            canvas.save()
            canvas.translate(piece.block.x, (piece.y - piece.top).toFloat())
            // Lines of the same block on other pages are cut away. Its ends stay whole: letters can reach past their line.
            val above = if (piece.first == 0) piece.top - SLACK else piece.top
            val below = piece.layout.getLineBottom(piece.last) + if (piece.last == piece.layout.lineCount - 1) SLACK else 0
            canvas.clipRect(-SLACK, above, piece.layout.width + SLACK, below)
            piece.layout.draw(canvas)
            canvas.restore()
        }
        canvas.restoreToCount(saved)
    }

    /** The link here or a finger's width away: a footnote's number is small. */
    fun linkAt(page: Int, x: Float, y: Float): PageLink? {
        var nearest = 14 * density
        var found: LinkSpan? = null
        for (piece in pages[page].pieces) for (line in piece.first..piece.last) {
            val (start, end) = piece.layout.getLineStart(line) to piece.layout.getLineEnd(line)
            val text = piece.layout.text as Spanned
            for (link in text.getSpans(start, end, LinkSpan::class.java)) {
                val box = piece.box(line, maxOf(start, text.getSpanStart(link)), min(end, text.getSpanEnd(link)))
                val away = hypot(maxOf(box.left - x, x - box.right, 0f), maxOf(box.top - y, y - box.bottom, 0f))
                if (away < nearest || found == null && away == nearest) { nearest = away; found = link }
            }
        }
        return found?.let { PageLink(it.target, it.note) }
    }

    private fun Piece.box(line: Int, from: Int, to: Int): RectF {
        val a = layout.getPrimaryHorizontal(from)
        val b = if (to >= layout.getLineEnd(line)) (if (layout.getParagraphDirection(line) < 0) layout.getLineLeft(line) else layout.getLineRight(line)) else layout.getPrimaryHorizontal(to)
        val down = (y - top).toFloat()
        return RectF(block.x + min(a, b), down + layout.getLineTop(line), block.x + maxOf(a, b), down + layout.getLineBottom(line))
    }

    companion object {
        private const val SLACK = 10_000

        /** [width] and [height] are the column's, in points. */
        fun lay(content: ChapterContent, typesetter: Typesetter, width: Double, height: Double): ChapterPages =
            lay(content.blocks, content.canonicalText.length, typesetter, width, height, (height * typesetter.density).toInt())

        /** A footnote, all on one page however long. Null when the chapter has none of this name. */
        fun footnote(content: ChapterContent, id: String, typesetter: Typesetter, width: Double, height: Double): ChapterPages? =
            content.footnotes[id]?.let { lay(it.map { block -> block.copy(breakBefore = false, breakAfter = false) }, content.canonicalText.length, typesetter, width, height, Int.MAX_VALUE / 2) }

        private fun lay(blocks: List<Block>, canonicalLength: Int, typesetter: Typesetter, width: Double, height: Double, pageHeight: Int): ChapterPages {
            val setting = typesetter.set(blocks, width, height)
            val pages = paged(setting.blocks, pageHeight, typesetter.density)
            return ChapterPages(setting.blocks, OffsetMap(setting.places, setting.length, canonicalLength), setting.length, pages, pageHeight, typesetter.ink, typesetter.density)
        }

        private fun paged(blocks: List<SetBlock>, height: Int, density: Float): List<Page> {
            val pages = ArrayList<Page>()
            var pieces = ArrayList<Piece>()
            var y = 0.0
            fun turn() {
                if (pieces.isEmpty()) return
                val first = pieces[0]
                pages += Page(if (pages.isEmpty()) 0 else first.block.start + first.layout.getLineStart(first.first), pieces)
                pieces = ArrayList()
                y = 0.0
            }
            // Under a heading there must be room for a line of what it opens, or it opens nothing. Headings
            // in a row go together, unless they wouldn't fit on a page of their own.
            fun needs(i: Int): Double {
                val own = blocks[i].layout?.height ?: 0
                var (at, room) = i to 0.0
                while (blocks[at].isHeading) {
                    val next = blocks.getOrNull(at + 1)?.takeIf { !it.opensPage } ?: break
                    room += (blocks[at].paragraph.after + next.paragraph.before) * density
                    room += next.layout?.let { if (next.isHeading) it.height else it.getLineBottom(0) } ?: 0
                    if (own + room > height) return 0.0
                    at++
                }
                return room
            }
            for ((i, block) in blocks.withIndex()) {
                val layout = block.layout ?: continue
                if (block.opensPage) {
                    turn()
                    y = min(block.paragraph.top * density, height / 2.0)
                } else if (pieces.isNotEmpty()) {
                    y += block.paragraph.before * density
                }
                var line = 0
                // A listing often ends with a line break, which starts no line.
                val end = (layout.lineCount - 1).let { if (it > 0 && layout.getLineStart(it) == layout.text.length) it - 1 else it }
                while (line <= end) {
                    val top = layout.getLineTop(line)
                    fun reach(last: Int) = y.toInt() + layout.getLineBottom(last) - top
                    fun fits(last: Int) = reach(last) <= height
                    // A heading stays in one piece.
                    if (pieces.isNotEmpty() && if (block.isHeading) reach(end) + needs(i) > height else !fits(line)) { turn(); continue }
                    // The room above gives way to a line that needs it. One higher than the whole page is
                    // cut off at its foot, and what follows still shows.
                    if (!fits(line)) y = maxOf(0.0, y + height - reach(line))
                    var last = line
                    while (last < end && fits(last + 1)) last++
                    pieces += Piece(block, line, last, y.toInt())
                    y = pieces.last().bottom.toDouble()
                    line = last + 1
                    if (line <= end) turn()
                }
                y += block.paragraph.after * density
            }
            turn()
            return pages.ifEmpty { listOf(Page(0, emptyList())) }
        }
    }
}
