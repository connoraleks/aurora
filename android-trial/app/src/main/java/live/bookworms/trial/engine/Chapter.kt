package live.bookworms.trial.engine

data class ImageRef(val href: String, val alt: String?, val width: CssLength?, val height: CssLength?)

/** [start]/[length]: where the run sits in the chapter's canonical text. Generated text has length 0. */
data class Run(var text: String, var start: Int, var length: Int, val style: ComputedStyle, val link: String? = null, val isNoteRef: Boolean = false, val image: ImageRef? = null) {
    val isGenerated get() = length == 0 && text.isNotEmpty()
}

enum class Kind { PARAGRAPH, HEADING, LIST_ITEM, IMAGE, RULE, PREFORMATTED, TABLE_ROW }

data class Block(var kind: Kind, val level: Int, val marker: String, val style: ComputedStyle, val runs: List<Run>, val start: Int, val length: Int,
                 val breakBefore: Boolean, var breakAfter: Boolean, val id: String?)

/** Same contract as the iPhone's ChapterContent: canonical text depends only on the EPUB, never on the screen. */
class ChapterContent(val index: Int, val href: String, val canonicalText: String, val blocks: List<Block>, val footnotes: Map<String, List<Block>>, val anchors: Map<String, Int>, val title: String?)

class ChapterDom(val index: Int, val href: String, val root: XmlNode, val sheets: List<Stylesheet>) { val body get() = root.first { it.name == "body" } }

object ChapterParser {
    fun parse(dom: ChapterDom, resolver: StyleResolver = StyleResolver(dom.sheets)): ChapterContent {
        val b = Builder(dom, resolver); b.run()
        val heading = b.blocks.firstOrNull { it.kind == Kind.HEADING && it.level <= 3 }?.runs?.filter { !it.isGenerated }?.joinToString("") { it.text }?.trim()
        val title = heading ?: dom.root.first { it.name == "title" }?.textContent?.words()?.joinToString(" ")
        return ChapterContent(dom.index, dom.href, b.canonical.toString(), b.blocks, b.footnotes, b.anchors, title?.ifEmpty { null })
    }

    /** Cheap enough to run on every chapter. */
    fun canonicalLength(dom: ChapterDom): Int {
        var total = 0
        fun visit(n: XmlNode, pre: Boolean) {
            n.text?.let { total += piece(it, pre).length; return }
            if (n.name == "br" || isImage(n)) total++
            for (c in n.children) visit(c, pre || n.name == "pre")
        }
        dom.body?.let { visit(it, false) }
        return total
    }

    fun piece(text: String, pre: Boolean) = if (pre) text else collapse(text)
    fun collapse(text: String): String {
        val r = StringBuilder(text.length); var space = false
        for (c in text) if (c == ' ' || c == '\t' || c == '\n' || c == '\r' || c == '\u000C') { if (!space) r.append(' '); space = true } else { r.append(c); space = false }
        return r.toString()
    }
    fun isImage(n: XmlNode) = n.name == "img" || n.name == "image" && (n.attribute("xlink:href") ?: n.attribute("href")) != null
}

private class Builder(val dom: ChapterDom, val resolver: StyleResolver) {
    class Context(val style: ComputedStyle, val kind: Kind, val level: Int, val marker: String, val id: String?, val left: Double, val right: Double, val firstBlock: Int = 0) { var emitted = false }
    /** Margins collapse (the largest wins) until padding or a height separates them. */
    class Spacing { var margin = 0.0; var fixed = 0.0; val total get() = fixed + margin
        fun add(m: Double, padding: Double) { margin = maxOf(margin, m); if (padding > 0) { fixed += margin + padding; margin = 0.0 } } }
    class Basis(val points: Boolean, val v: Double) { fun scaled(f: Double) = Basis(points, v * f) }

    val canonical = StringBuilder()
    var blocks = ArrayList<Block>()
    val footnotes = HashMap<String, List<Block>>()
    val anchors = HashMap<String, Int>()
    private val contexts = ArrayList<Context>()
    private var runs = ArrayList<Run>()
    private var pendingBreak = false
    private var top = Spacing()
    private val widths = ArrayList<Basis>()
    private val noteTypes = setOf("footnote", "endnote", "rearnote", "doc-footnote", "doc-endnote", "doc-rearnote")

    fun run() {
        val body = dom.body ?: return
        val html = body.parent?.let { resolver.style(it, ComputedStyle()) } ?: ComputedStyle()
        val s = resolver.style(body, html)
        contexts.add(Context(s, Kind.PARAGRAPH, 0, "", null, s.marginLeft + s.paddingLeft, s.marginRight + s.paddingRight))
        body.id?.let { anchors[it] = 0 }
        for (c in body.children) walk(c, s, false, s.display == Display.NONE, null, false)
        flush()
    }

    private fun walk(n: XmlNode, parent: ComputedStyle, pre: Boolean, hidden: Boolean, link: String?, note: Boolean) {
        n.text?.let { t ->
            val piece = ChapterParser.piece(t, pre); val start = canonical.length; canonical.append(piece)
            if (!hidden && piece.isNotEmpty()) addText(piece, start, parent, link, note, pre)
            return
        }
        val style = resolver.style(n, parent)
        n.id?.let { if (it !in anchors) anchors[it] = canonical.length }
        val hiddenHere = hidden || style.display == Display.NONE
        if (n.name == "br") {
            val at = canonical.length; canonical.append('\n')
            if (!hiddenHere) runs.add(Run("\u2028", at, 1, style, link, note))
            return
        }
        if (ChapterParser.isImage(n)) {
            val at = canonical.length; canonical.append('\uFFFC')
            val src = n.attribute("src") ?: n.attribute("xlink:href") ?: n.attribute("href")
            if (hiddenHere || src == null) return
            runs.add(Run("\uFFFC", at, 1, style, link, false, ImageRef(Paths.resolve(src, dom.href), n.attribute("alt"),
                resolved(style.width ?: n.attribute("width")?.let { CssLength.parse(it) }), style.height ?: n.attribute("height")?.let { CssLength.parse(it) })))
            return
        }
        if (n.name == "hr") {
            if (!hiddenHere) {
                flush(); val c = contexts.last(); top.add(style.marginTop, 0.0)
                val s = style.copy(marginLeft = c.left, marginRight = c.right, marginTop = top.total); top = Spacing()
                blocks.add(Block(Kind.RULE, 0, "", s, emptyList(), canonical.length, 0, takeBreak(style.breakBefore), style.breakAfter, n.id))
                if (style.breakAfter) pendingBreak = true
            }
            return
        }
        val sized = pushWidth(style)
        element(n, style, pre || n.name == "pre", hidden, hiddenHere, link, note)
        if (sized) widths.removeAt(widths.size - 1)
    }

    private fun element(n: XmlNode, style: ComputedStyle, pre: Boolean, hidden: Boolean, hiddenHere: Boolean, link: String?, note: Boolean) {
        var childLink = link; var childNote = note
        if (n.name == "a") (n.attribute("href") ?: n.attribute("xlink:href"))?.let { childLink = resolveLink(it); val t = n.semanticTypes; childNote = "noteref" in t || "doc-noteref" in t }
        fun children(h: Boolean) { for (c in n.children) walk(c, style, pre, h, childLink, childNote) }

        val id = n.id
        if (id != null && n.name == "aside" && n.semanticTypes.any { it in noteTypes }) {
            flush()
            val savedBlocks = blocks; val savedBreak = pendingBreak; val savedTop = top
            top = Spacing(); blocks = ArrayList(); contexts.add(Context(style, Kind.PARAGRAPH, 0, "", null, 0.0, 0.0))
            children(hidden); flush(); contexts.removeAt(contexts.size - 1)
            footnotes[id] = blocks; blocks = savedBlocks; pendingBreak = savedBreak; top = savedTop
            return
        }
        when (style.display) {
            Display.BLOCK, Display.LIST_ITEM, Display.TABLE, Display.TABLE_ROW -> {
                if (hiddenHere) { children(true); return }
                flush(); if (style.breakBefore) pendingBreak = true
                val p = contexts.last()
                val level = if (n.name.length == 2 && n.name[0] == 'h' && n.name[1] in '1'..'6') n.name[1] - '0' else 0
                val kind = when { level > 0 -> Kind.HEADING; n.name == "pre" -> Kind.PREFORMATTED; style.display == Display.TABLE_ROW -> Kind.TABLE_ROW; style.display == Display.LIST_ITEM -> Kind.LIST_ITEM; else -> Kind.PARAGRAPH }
                val c = Context(style, kind, level, if (kind == Kind.LIST_ITEM) marker(n, style) else "", id, p.left + style.marginLeft + style.paddingLeft, p.right + style.marginRight + style.paddingRight, blocks.size)
                top.add(style.marginTop, style.paddingTop); contexts.add(c)
                generated("before", n, style, childLink); children(false); generated("after", n, style, childLink)
                flush(); contexts.removeAt(contexts.size - 1); close(c)
                if (style.breakAfter) { pendingBreak = true; blocks.lastOrNull()?.breakAfter = true }
            }
            Display.TABLE_CELL -> { if (!hiddenHere && runs.isNotEmpty()) runs.add(Run("\t", canonical.length, 0, style)); children(hiddenHere) }
            else -> { if (!hiddenHere) generated("before", n, style, childLink); children(hiddenHere); if (!hiddenHere) generated("after", n, style, childLink) }
        }
    }

    private fun generated(pseudo: String, n: XmlNode, style: ComputedStyle, link: String?) {
        val (text, s) = resolver.generatedContent(pseudo, n, style) ?: return
        val shown = if (s.preservesWhitespace) text else ChapterParser.collapse(text)
        if (shown.isNotEmpty()) runs.add(Run(shown, canonical.length, 0, s, link))
    }

    private fun close(c: Context) {
        val s = c.style
        if (blocks.size <= c.firstBlock) {
            var h = s.minHeight
            s.height?.let { if (it.unit != CssLength.Unit.PERCENT) h = maxOf(h, it.points(s.fontSize)) }
            top.add(0.0, s.paddingBottom + h); top.add(s.marginBottom, 0.0); return
        }
        var extra = 0.0
        if (s.minHeight > 0) extra = maxOf(0.0, s.minHeight - (s.paddingTop + estimated(blocks.subList(c.firstBlock, blocks.size)) + s.paddingBottom))
        val last = blocks.last().style
        last.marginBottom = if (s.paddingBottom > 0 || extra > 0) last.marginBottom + s.paddingBottom + extra + s.marginBottom else maxOf(last.marginBottom, s.marginBottom)
    }

    private fun estimated(blocks: List<Block>): Double {
        var total = 0.0
        blocks.forEachIndexed { i, b ->
            val size = b.runs.firstOrNull()?.style?.fontSize ?: b.style.fontSize
            val width = maxOf(100.0, StyleResolver.W - b.style.marginLeft - b.style.marginRight)
            val chars = b.runs.sumOf { it.text.codePointCount(0, it.text.length) }.toDouble()
            total += b.style.marginTop + maxOf(1.0, Math.ceil(chars * size * 0.5 / width)) * size * (b.style.lineHeight ?: 1.2)
            if (i < blocks.size - 1) total += b.style.marginBottom
        }
        return total
    }

    private fun pushWidth(s: ComputedStyle): Boolean {
        val w = s.width ?: return false
        when (w.unit) {
            CssLength.Unit.ZERO -> return false
            CssLength.Unit.PERCENT -> widths.add(widths.lastOrNull()?.scaled(w.value / 100) ?: Basis(false, w.value / 100))
            else -> widths.add(Basis(true, w.points(s.fontSize)))
        }
        return true
    }
    private fun resolved(w: CssLength?): CssLength? {
        if (w == null || w.unit != CssLength.Unit.PERCENT) return w
        val b = (widths.lastOrNull() ?: return w).scaled(w.value / 100)
        return if (b.points) CssLength(b.v, CssLength.Unit.POINT) else CssLength(b.v * 100, CssLength.Unit.PERCENT)
    }
    private fun takeBreak(own: Boolean): Boolean { val v = pendingBreak || own; pendingBreak = false; return v }

    private fun addText(piece: String, at: Int, style: ComputedStyle, link: String?, note: Boolean, preserve: Boolean) {
        var text = piece; var start = at
        if (!preserve && text.startsWith(' ')) {
            val p = runs.lastOrNull()?.text?.lastOrNull()
            if (p == null || p == ' ' || p == '\u2028' || p == '\t') { text = text.drop(1); start++ }
        }
        if (text.isNotEmpty()) runs.add(Run(text, start, text.length, style, link, note))
    }

    private fun marker(n: XmlNode, s: ComputedStyle): String {
        val at = n.parent?.elementChildren?.filter { it.name == "li" }?.indexOfFirst { it === n }?.coerceAtLeast(0) ?: 0
        val k = (n.parent?.attribute("start")?.toIntOrNull() ?: 1) + at
        return when (s.listStyle) {
            ListStyle.NONE -> ""; ListStyle.DISC -> "•"; ListStyle.CIRCLE -> "◦"; ListStyle.SQUARE -> "▪"; ListStyle.DECIMAL -> "$k."
            ListStyle.LOWER_ALPHA -> alpha(k).lowercase() + "."; ListStyle.UPPER_ALPHA -> alpha(k) + "."
            ListStyle.LOWER_ROMAN -> roman(k).lowercase() + "."; ListStyle.UPPER_ROMAN -> roman(k) + "."
        }
    }
    private fun alpha(v: Int): String { var n = maxOf(1, v); var r = ""; while (n > 0) { n--; r = ('A' + n % 26) + r; n /= 26 }; return r }
    private fun roman(v: Int): String {
        var n = v.coerceIn(1, 3999); val r = StringBuilder()
        for ((a, s) in listOf(1000 to "M", 900 to "CM", 500 to "D", 400 to "CD", 100 to "C", 90 to "XC", 50 to "L", 40 to "XL", 10 to "X", 9 to "IX", 5 to "V", 4 to "IV", 1 to "I")) while (n >= a) { r.append(s); n -= a }
        return r.toString()
    }

    private fun resolveLink(href: String): String {
        val l = href.lowercase(); if (l.startsWith("http:") || l.startsWith("https:") || l.startsWith("mailto:")) return href
        val path = if (href.startsWith("#")) dom.href else Paths.resolve(href, dom.href)
        return Paths.fragment(href)?.let { "$path#$it" } ?: path
    }

    fun flush() {
        while (runs.isNotEmpty()) {
            val l = runs.last(); if (l.isGenerated || l.image != null || !(l.text.endsWith(' ') || l.text.endsWith('\u2028'))) break
            l.text = l.text.dropLast(1); l.length--; if (l.text.isEmpty()) runs.removeAt(runs.size - 1)
        }
        while (runs.isNotEmpty() && runs[0].isGenerated && runs[0].text == "\t") runs.removeAt(0)
        val c = contexts.lastOrNull(); val taken = runs; runs = ArrayList()
        if (taken.isEmpty() || c == null) return
        val style = c.style.copy(marginLeft = c.left, marginRight = c.right, marginTop = top.total, marginBottom = 0.0); top = Spacing()
        var kind = if (c.emitted && c.kind == Kind.LIST_ITEM) Kind.PARAGRAPH else c.kind
        val visible = taken.filter { it.image != null || it.text.isNotBlank() }
        if (visible.isNotEmpty() && visible.all { it.image != null }) kind = Kind.IMAGE
        val real = taken.filter { !it.isGenerated }
        val start = real.firstOrNull()?.start ?: canonical.length; val end = real.lastOrNull()?.let { it.start + it.length } ?: start
        blocks.add(Block(kind, c.level, if (kind == Kind.LIST_ITEM) c.marker else "", style, taken, start, end - start, takeBreak(false), false, if (c.emitted) null else c.id))
        c.emitted = true
    }
}
