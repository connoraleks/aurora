package live.bookworms.trial

import android.graphics.*
import android.text.*
import android.text.style.*
import live.bookworms.trial.engine.*
import java.io.File
import java.util.Locale
import kotlin.math.*

/** The iPhone reader's three page colors. */
enum class Theme(val text: Rgba, val background: Rgba, val link: Rgba, val dark: Boolean) {
    PAPER(Rgba(0x1A1A1A), Rgba(0xFFFFFF), Rgba(0x1F5FBF), false),
    SEPIA(Rgba(0x5B4636), Rgba(0xFAF4E8), Rgba(0x7A4A1A), false),
    NIGHT(Rgba(0xE6E6E6), Rgba(0x000000), Rgba(0x8AB4F8), true);

    fun color(book: Rgba?, link: Boolean): Int {
        if (link) return this.link.argb
        if (book == null || book.a <= 0.1) return text.argb
        val chroma = maxOf(book.r, book.g, book.b) - minOf(book.r, book.g, book.b)
        if (chroma < 0.12 && (book.luminance < 0.25 || book.luminance > 0.85)) return text.argb
        return book.mixed(text, 0.3).argb
    }
}

/** Colors are looked up when drawing, so changing the theme doesn't lay the book out again. */
class Look { @Volatile var theme = Theme.PAPER }

class Fonts(private val book: Epub, private val cache: File) {
    private val faces = HashMap<FontFace, Typeface?>()
    fun typeface(families: List<String>, weight: Int, italic: Boolean, declared: List<FontFace>): Typeface {
        for (f in families) {
            val best = declared.filter { it.family.equals(f, true) }.minByOrNull { abs(it.weight - weight) + if (it.italic == italic) 0 else 1000 }
            if (best != null) load(best)?.let { return if (best.weight == weight && best.italic == italic) it else Typeface.create(it, weight, italic) }
            when (f.lowercase()) {
                "serif", "georgia", "times", "times new roman", "palatino" -> return Typeface.create(Typeface.SERIF, weight, italic)
                "sans-serif", "helvetica", "arial", "verdana" -> return Typeface.create(Typeface.SANS_SERIF, weight, italic)
                "monospace", "courier", "courier new" -> return Typeface.create(Typeface.MONOSPACE, weight, italic)
            }
        }
        return Typeface.create(Typeface.SERIF, weight, italic)
    }
    @Synchronized private fun load(f: FontFace): Typeface? = faces.getOrPut(f) {
        f.sources.firstNotNullOfOrNull { path ->
            try { val file = File(cache, path.hashCode().toString()); if (!file.exists()) file.writeBytes(book.data(path)!!); Typeface.Builder(file).build() } catch (_: Exception) { null }
        }
    }
}

private class RunSpan(val face: Typeface, val size: Float, val color: Rgba?, val link: Boolean, val s: ComputedStyle, val look: Look, val spacing: Float) : MetricAffectingSpan() {
    private fun set(p: TextPaint) {
        p.typeface = face; p.textSize = size; if (spacing != 0f) p.letterSpacing = spacing / size
        if (s.vertical == Vertical.SUP) p.baselineShift -= (size * 0.33f).toInt() else if (s.vertical == Vertical.SUB) p.baselineShift += (size * 0.2f).toInt()
    }
    override fun updateMeasureState(p: TextPaint) = set(p)
    override fun updateDrawState(p: TextPaint) { set(p); p.color = look.theme.color(color, link); p.isUnderlineText = s.underline; p.isStrikeThruText = s.strikethrough }
}

private class PictureSpan(val picture: Bitmap, val w: Int, val h: Int) : ReplacementSpan() {
    override fun getSize(p: Paint, t: CharSequence?, a: Int, b: Int, fm: Paint.FontMetricsInt?): Int { fm?.let { it.ascent = -h; it.top = -h; it.descent = 0; it.bottom = 0 }; return w }
    override fun draw(c: Canvas, t: CharSequence?, a: Int, b: Int, x: Float, top: Int, y: Int, bottom: Int, p: Paint) = c.drawBitmap(picture, null, RectF(x, (y - h).toFloat(), x + w, y.toFloat()), Paint(Paint.FILTER_BITMAP_FLAG))
}

class LaidBlock(val layout: StaticLayout, val x: Float, val start: Int, val before: Float, val after: Float, val heading: Boolean, val newPage: Boolean) {
    fun height(from: Int, to: Int) = (layout.getLineBottom(to) - layout.getLineTop(from)).toFloat()
}
class Piece(val block: LaidBlock, val first: Int, var last: Int, val y: Float)
class Page(val pieces: List<Piece>, val start: Int)

class LaidChapter(val content: ChapterContent, val map: OffsetMap, val pages: List<Page>, val renderedLength: Int) {
    fun canonicalStart(page: Int) = map.canonical(pages[page].start)
    fun pageAt(canonical: Int): Int { val r = map.rendered(canonical); return max(0, pages.indexOfLast { it.start <= r }) }
}

/** [scale] is pixels per CSS point; [textScale] the reader's text size. Same rules as the iPhone's Typesetter in "Original". */
class Typesetter(private val book: Epub, private val fonts: Fonts, private val look: Look, private val width: Int, private val height: Int, private val scale: Float, private val textScale: Float) {
    private val pictures = HashMap<String, Bitmap?>()
    private fun picture(href: String) = pictures.getOrPut(href) { book.data(href)?.let { BitmapFactory.decodeByteArray(it, 0, it.size) } }
    private fun px(v: Double) = (v * scale).toFloat()
    private fun tx(v: Double) = (v * scale * textScale).toFloat()

    fun lay(content: ChapterContent, declared: List<FontFace>, locale: Locale): LaidChapter {
        val rs = ArrayList<Int>(); val cs = ArrayList<Int>(); val ls = ArrayList<Int>()
        val laid = ArrayList<LaidBlock>(); var at = 0; var previous: Block? = null; var previousFull = false
        for (b in content.blocks) {
            val full = isFullPage(b)
            val newPage = at == 0 || b.breakBefore || previous?.breakAfter == true || full || previousFull
            val text = SpannableStringBuilder(); val s = b.style
            val paint = TextPaint(Paint.ANTI_ALIAS_FLAG or Paint.SUBPIXEL_TEXT_FLAG)
            val lead = b.runs.firstOrNull()?.style ?: s
            paint.typeface = face(lead, declared); paint.textSize = tx(lead.fontSize)
            fun append(t: String, st: ComputedStyle, link: Boolean) {
                if (t.isEmpty()) return
                val f = face(st, declared); val size = tx(st.fontSize); val from = text.length
                if (!st.smallCaps) { text.append(t); text.setSpan(RunSpan(f, size, st.color, link, st, look, tx(st.letterSpacing)), from, text.length, 33); return }
                var i = 0
                while (i < t.length) { // small capitals, the length kept so places still line up
                    fun small(c: Char) = c.isLowerCase() && c.toString().uppercase().length == 1 && c.uppercaseChar() != c
                    val sm = small(t[i]); var j = i; while (j < t.length && small(t[j]) == sm) j++
                    val a = text.length; text.append(if (sm) t.substring(i, j).map { it.uppercaseChar() }.joinToString("") else t.substring(i, j))
                    text.setSpan(RunSpan(f, if (sm) size * 0.7f else size, st.color, link, st, look, tx(st.letterSpacing)), a, text.length, 33); i = j
                }
            }
            if (b.kind == Kind.LIST_ITEM && b.marker.isNotEmpty()) append(b.marker + "\t", lead, false)
            if (b.kind == Kind.RULE) append("*\u2003*\u2003*", s, false)
            for (r in b.runs) {
                val from = text.length
                if (r.image != null) {
                    val p = picture(r.image.href) ?: continue
                    val (w, h) = size(p, r.image, b, full); text.append("\uFFFC"); text.setSpan(PictureSpan(p, w, h), from, from + 1, 33)
                } else append(transformed(r.text.replace('\u2028', '\n'), r.style.transform), r.style, r.link != null)
                if (!r.isGenerated) { rs.add(at + from); cs.add(r.start); ls.add(r.length) }
            }
            val centered = b.kind == Kind.IMAGE || b.kind == Kind.RULE
            val left = px(s.marginLeft); val first = if (b.kind == Kind.LIST_ITEM) max(0f, left - tx(s.fontSize * 1.5)) else if (centered) left else max(0f, left + tx(s.textIndent))
            val x = min(left, first)
            if (text.isEmpty()) text.append(" ")
            val end = text.indexOf('\n').let { if (it < 0) text.length else it + 1 }
            text.setSpan(LeadingMarginSpan.Standard((first - x).toInt(), (left - x).toInt()), 0, end, 33)
            if (end < text.length) text.setSpan(LeadingMarginSpan.Standard((left - x).toInt()), end, text.length, 33)
            if (b.kind == Kind.LIST_ITEM) text.setSpan(TabStopSpan.Standard((left - x).toInt()), 0, text.length, 33)
            val multiple = if (centered) 1f else s.lineHeight?.let { max(0.8, it / 1.2).toFloat() } ?: 1.15f
            val justify = !centered && s.textAlign == Align.JUSTIFY
            val layout = StaticLayout.Builder.obtain(text, 0, text.length, paint, max(40, (width - x - px(s.marginRight)).toInt()))
                .setAlignment(if (centered || s.textAlign == Align.CENTER) Layout.Alignment.ALIGN_CENTER else if (s.textAlign == Align.END) Layout.Alignment.ALIGN_OPPOSITE else Layout.Alignment.ALIGN_NORMAL)
                .setLineSpacing(0f, multiple).setIncludePad(false).setUseLineSpacingFromFallbacks(true)
                .setBreakStrategy(if (b.kind == Kind.PREFORMATTED) Layout.BREAK_STRATEGY_SIMPLE else Layout.BREAK_STRATEGY_HIGH_QUALITY)
                .setHyphenationFrequency(if (b.kind == Kind.PREFORMATTED || b.kind == Kind.HEADING) Layout.HYPHENATION_FREQUENCY_NONE else Layout.HYPHENATION_FREQUENCY_NORMAL)
                .setJustificationMode(if (justify) Layout.JUSTIFICATION_MODE_INTER_WORD else Layout.JUSTIFICATION_MODE_NONE)
                .setTextDirection(TextDirectionHeuristics.FIRSTSTRONG_LTR).build()
            val cap = height * 0.25f; val n = layout.lineCount - 1
            // Android leaves the extra line spacing off the last line; the iPhone doesn't.
            val extra = (layout.getLineBottom(n) - layout.getLineTop(n)) * (multiple - 1)
            laid.add(LaidBlock(layout, x, at, if (full) 0f else min(cap, tx(max(0.0, s.marginTop - (previous?.style?.marginBottom ?: 0.0)))),
                (if (full) 0f else min(cap, tx(s.marginBottom))) + max(0f, extra), b.kind == Kind.HEADING, newPage))
            at += text.length + 1; previous = b; previousFull = full
        }
        val total = max(0, at - 1)
        return LaidChapter(content, OffsetMap(rs.toIntArray(), cs.toIntArray(), ls.toIntArray(), total, content.canonicalText.length), paginate(laid), total)
    }

    private fun paginate(blocks: List<LaidBlock>): List<Page> {
        val pages = ArrayList<Page>(); var pieces = ArrayList<Piece>(); var y = 0f
        fun turn() { if (pieces.isNotEmpty()) pages.add(Page(pieces, pieces[0].let { it.block.start + it.block.layout.getLineStart(it.first) })); pieces = ArrayList(); y = 0f }
        for (b in blocks) {
            val l = b.layout
            if (b.newPage) { turn(); y = min(b.before, height / 2f) } else if (pieces.isNotEmpty()) y += b.before
            var from = 0; val n = l.lineCount
            while (from < n) {
                var to = from
                fun fits(i: Int): Boolean {
                    // The extra under a line gives way at the foot of a page; a heading keeps the room below it.
                    val bottom = l.getLineBaseline(i) + l.getLineDescent(i) - l.getLineTop(from)
                    return y + bottom + (if (b.heading && i == n - 1) b.after else 0f) <= height
                }
                if (!fits(from) && (pieces.isNotEmpty())) { turn(); continue }
                while (to + 1 < n && fits(to + 1)) to++
                pieces.add(Piece(b, from, to, y)); y += b.height(from, to); from = to + 1
                if (from < n) turn()
            }
            y += b.after
        }
        turn()
        return pages.ifEmpty { listOf(Page(emptyList(), 0)) }
    }

    private fun face(s: ComputedStyle, declared: List<FontFace>) = fonts.typeface(s.fontFamilies, s.fontWeight, s.italic, declared)
    private fun transformed(t: String, m: Transform): String {
        val r = when (m) { Transform.NONE -> return t; Transform.UPPER -> t.uppercase(); Transform.LOWER -> t.lowercase(); Transform.CAPITALIZE -> t.split(" ").joinToString(" ") { w -> w.replaceFirstChar { it.uppercaseChar() } } }
        return if (r.length == t.length) r else t
    }
    private fun available(b: Block) = max(40f, width - px(b.style.marginLeft) - px(b.style.marginRight))
    private fun isFullPage(b: Block): Boolean {
        if (b.kind != Kind.IMAGE) return false
        val p = b.runs.firstOrNull { it.image != null }?.image?.let { picture(it.href) } ?: return false
        return p.height * scale * min(1f, available(b) / (p.width * scale)) >= height * (if (b.breakBefore) 0.5f else 0.7f)
    }
    private fun size(p: Bitmap, ref: ImageRef, b: Block, full: Boolean): Pair<Int, Int> {
        val maxW = available(b); val fs = b.style.fontSize
        var w = p.width * scale; var h = p.height * scale
        if (ref.width != null) { w = px(ref.width.points(fs, 16.0, (maxW / scale).toDouble())); h = ref.height?.let { px(it.points(fs, 16.0, (height / scale).toDouble())) } ?: (w * p.height / p.width) }
        else if (ref.height != null) { h = px(ref.height.points(fs, 16.0, (height / scale).toDouble())); w = h * p.width / p.height }
        val k = minOf(1f, maxW / w, height * (if (full) 0.9f else 0.7f) / h)
        return (w * k).toInt() to (h * k).toInt()
    }
}

class Frame(val width: Int, val height: Int, val side: Float, val top: Float, val bottom: Float, val density: Float) { val textWidth get() = (width - 2 * side).toInt(); val textHeight get() = (height - top - bottom).toInt() }

fun drawPage(into: Bitmap, chapter: LaidChapter, page: Int, frame: Frame, theme: Theme, header: String, footer: String) {
    val c = Canvas(into); c.drawColor(theme.background.argb)
    for (p in chapter.pages[page].pieces) {
        c.save(); val l = p.block.layout; val y = l.getLineTop(p.first)
        c.translate(frame.side + p.block.x, frame.top + p.y - y)
        c.clipRect(-frame.side - p.block.x, y.toFloat(), frame.width.toFloat(), l.getLineBottom(p.last).toFloat())
        l.draw(c); c.restore()
    }
    val small = Paint(Paint.ANTI_ALIAS_FLAG).apply { textSize = 12 * frame.density; color = theme.text.mixed(theme.background, 0.45).argb; textAlign = Paint.Align.CENTER; typeface = Typeface.SERIF }
    c.drawText(header, frame.width / 2f, frame.top * 0.68f, small); c.drawText(footer, frame.width / 2f, frame.height - frame.bottom * 0.62f, small)
}
