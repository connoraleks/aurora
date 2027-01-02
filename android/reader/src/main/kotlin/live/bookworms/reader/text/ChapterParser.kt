package live.bookworms.reader.text

import java.text.BreakIterator
import kotlin.math.ceil
import live.bookworms.reader.book.ChapterDom
import live.bookworms.reader.book.Paths
import live.bookworms.reader.book.XmlNode
import live.bookworms.reader.book.collapsed
import live.bookworms.reader.book.isLinkedImage
import live.bookworms.reader.book.pictureHref
import live.bookworms.reader.book.trimmed
import live.bookworms.reader.css.ComputedStyle
import live.bookworms.reader.css.Display
import live.bookworms.reader.css.Length
import live.bookworms.reader.css.ListStyle
import live.bookworms.reader.css.StyleResolver

/** Stands for a picture, and for a line break within a paragraph. */
const val PICTURE = '\uFFFC'
const val LINE_BREAK = '\u2028'

object ChapterParser {
    fun parse(dom: ChapterDom, resolver: StyleResolver = StyleResolver(dom.sheets)): ChapterContent = ChapterBuilder(dom, resolver).build()

    /** How long its canonical text is, without the looks: quick enough to ask of every chapter. */
    fun canonicalLength(dom: ChapterDom): Int {
        var total = 0
        fun visit(node: XmlNode, inPre: Boolean) {
            val text = node.text
            if (text != null) {
                total += canonicalPiece(text, inPre).length
                return
            }
            if (node.name == "br" || node.isImage) total++
            for (child in node.children) visit(child, inPre || node.name == "pre")
        }
        dom.body?.let { visit(it, false) }
        return total
    }

    internal fun canonicalPiece(text: String, inPre: Boolean) = if (inPre) text else oneSpaceEach(text)

    /** Only what XML and CSS call white space: a no-break space stays. */
    internal fun oneSpaceEach(text: String): String = buildString(text.length) {
        var inSpace = false
        for (c in text) {
            val space = c == ' ' || c in '\t'..'\n' || c == '\r' || c == '\u000C'
            if (!space) append(c) else if (!inSpace) append(' ')
            inSpace = space
        }
    }
}

private val XmlNode.isImage get() = name == "img" || isLinkedImage

private class ChapterBuilder(private val dom: ChapterDom, private val resolver: StyleResolver) {
    /** An element whose words are being gathered. */
    private class Context(
        val style: ComputedStyle, val kind: BlockKind, val id: String?, val left: Double, val right: Double,
        /** How many blocks there were when it began: from here on they are its own. */
        val firstBlock: Int = 0,
    ) {
        var emitted = false
    }

    /** The room above the next block. Of margins that meet the widest counts, until padding or a height is between them. */
    private class Room {
        private var margin = 0.0
        private var fixed = 0.0
        val total get() = fixed + margin

        fun add(margin: Double = 0.0, padding: Double = 0.0) {
            this.margin = maxOf(this.margin, margin)
            if (padding > 0) {
                fixed += this.margin + padding
                this.margin = 0.0
            }
        }
    }

    /** What a share of the width is a share of inside an element with a width of its own: points, or a part of the column. */
    private class Width(val value: Double, val isShare: Boolean)

    /** One walked element's wishes for what is in it. */
    private class Around(val style: ComputedStyle, val inPre: Boolean, val hidden: Boolean, val link: String?, val isNoteRef: Boolean)

    private val path = dom.resource.href
    private val canonical = StringBuilder()
    private var blocks = ArrayList<Block>()
    private val footnotes = LinkedHashMap<String, List<Block>>()
    private val anchors = HashMap<String, Int>()
    private val contexts = ArrayList<Context>()
    private val runs = ArrayList<Run>()
    private var breakNext = false
    private var room = Room()
    private val widths = ArrayList<Width>()

    fun build(): ChapterContent {
        dom.body?.let(::body)
        val heading = blocks.firstOrNull { (it.kind as? BlockKind.Heading)?.let { kind -> kind.level <= 3 } == true }
        val title = heading?.runs?.filter { !it.isGenerated }?.joinToString("") { it.text }?.trimmed()
            ?: dom.root.first { it.name == "title" }?.textContent?.collapsed()
        return ChapterContent(dom.resource.index, path, canonical.toString(), blocks, footnotes, anchors, title?.ifEmpty { null })
    }

    private fun body(body: XmlNode) {
        val style = resolver.style(body, body.parent?.let { resolver.style(it, ComputedStyle.ROOT) } ?: ComputedStyle.ROOT)
        contexts += Context(style, BlockKind.Paragraph, null, style.marginLeft + style.paddingLeft, style.marginRight + style.paddingRight)
        body.id?.let { anchors[it] = 0 }
        val around = Around(style, inPre = false, hidden = style.display == Display.NONE, link = null, isNoteRef = false)
        for (child in body.children) walk(child, around)
        flush()
    }

    private fun count(piece: String) = Stretch(canonical.length, piece.length).also { canonical.append(piece) }
    private fun nowhere() = Stretch(canonical.length, 0)

    private fun walk(node: XmlNode, around: Around) {
        val text = node.text
        if (text != null) {
            val piece = ChapterParser.canonicalPiece(text, around.inPre)
            val at = count(piece)
            if (!around.hidden && piece.isNotEmpty()) addText(piece, at, around)
            return
        }

        val style = resolver.style(node, around.style)
        node.id?.let { anchors.putIfAbsent(it, canonical.length) }
        val hidden = around.hidden || style.display == Display.NONE

        if (node.name == "br") {
            val at = count("\n")
            // A new line in the same paragraph.
            if (!hidden) runs += Run(LINE_BREAK.toString(), at, style, around.link, around.isNoteRef)
            return
        }
        if (node.isImage) {
            val at = count(PICTURE.toString())
            if (!hidden) picture(node, style)?.let { runs += Run(PICTURE.toString(), at, style, around.link, image = it) }
            return
        }
        if (node.name == "hr") {
            if (!hidden) rule(node, style)
            return
        }

        val setsWidth = pushWidth(style)
        val href = if (node.name == "a") node.attribute("href") ?: node.attribute("xlink:href") else null
        val types = node.semanticTypes
        val inside = Around(
            style, around.inPre || node.name == "pre", hidden,
            link = if (href != null) target(href) else around.link,
            isNoteRef = if (href != null) "noteref" in types || "doc-noteref" in types else around.isNoteRef,
        )
        val id = node.id
        when {
            // A footnote beside the text is kept to be shown where it is asked for. Endnotes in a list
            // or a section stay: they are a chapter that readers page through.
            id != null && node.name == "aside" && types.any { it in NOTES } -> footnote(id, node, inside, around.hidden)
            hidden -> for (child in node.children) walk(child, inside)
            style.display == Display.TABLE_CELL -> {
                if (runs.isNotEmpty()) runs += Run("\t", nowhere(), style)
                for (child in node.children) walk(child, inside)
            }
            style.display == Display.INLINE -> around(node, inside)
            else -> block(node, inside)
        }
        if (setsWidth) widths.removeAt(widths.lastIndex)
    }

    private fun block(node: XmlNode, inside: Around) {
        val style = inside.style
        flush()
        if (style.breakBefore) breakNext = true
        val outer = contexts.last()
        val context = Context(
            style, kind(node, style), node.id,
            outer.left + style.marginLeft + style.paddingLeft, outer.right + style.marginRight + style.paddingRight, blocks.size,
        )
        room.add(style.marginTop, style.paddingTop)
        contexts += context
        around(node, inside)
        flush()
        contexts.removeAt(contexts.lastIndex)
        close(context)
        if (style.breakAfter) {
            breakNext = true
            if (blocks.isNotEmpty()) blocks[blocks.lastIndex] = blocks.last().copy(breakAfter = true)
        }
    }

    private fun footnote(id: String, node: XmlNode, inside: Around, hidden: Boolean) {
        flush()
        val (savedBlocks, savedBreak, savedRoom) = Triple(blocks, breakNext, room)
        room = Room()
        blocks = ArrayList()
        contexts += Context(inside.style, BlockKind.Paragraph, null, 0.0, 0.0)
        // Books hide them where they stand. They are still shown when asked for.
        val shown = Around(inside.style, inside.inPre, hidden, inside.link, inside.isNoteRef)
        for (child in node.children) walk(child, shown)
        flush()
        contexts.removeAt(contexts.lastIndex)
        footnotes[id] = blocks
        blocks = savedBlocks
        breakNext = savedBreak
        room = savedRoom
    }

    private fun picture(node: XmlNode, style: ComputedStyle): ImageRef? = node.pictureHref?.let { href ->
        ImageRef(
            Paths.resolve(href, path), node.attribute("alt"),
            width = onColumn(style.width ?: node.attribute("width")?.let(Length::parse)),
            height = style.height ?: node.attribute("height")?.let(Length::parse),
        )
    }

    private fun rule(node: XmlNode, style: ComputedStyle) {
        flush()
        room.add(margin = style.marginTop)
        val own = style.copy(marginLeft = contexts.last().left, marginRight = contexts.last().right, marginTop = room.total)
        room = Room()
        blocks += Block(BlockKind.Rule, own, emptyList(), nowhere(), takeBreak() || style.breakBefore, style.breakAfter, node.id)
        if (style.breakAfter) breakNext = true
    }

    /** What is in an element, between its `::before` and `::after`. Those are shown and never counted. */
    private fun around(node: XmlNode, inside: Around) {
        fun generated(pseudo: String) {
            val (text, style) = resolver.generated(pseudo, node, inside.style) ?: return
            val shown = if (style.preservesWhitespace) text else ChapterParser.oneSpaceEach(text)
            if (shown.isNotEmpty()) runs += Run(shown, nowhere(), style, inside.link)
        }
        generated("before")
        for (child in node.children) walk(child, inside)
        generated("after")
    }

    /** The room below an element goes under its last block, or above the next when it showed nothing. */
    private fun close(context: Context) {
        val style = context.style
        if (blocks.size <= context.firstBlock) {
            val height = style.height?.takeIf { it.unit != Length.Unit.PERCENT }?.points(style.fontSize) ?: 0.0
            room.add(padding = style.paddingBottom + maxOf(style.minHeight, height))
            room.add(margin = style.marginBottom)
            return
        }
        val extra = if (style.minHeight > 0) {
            maxOf(0.0, style.minHeight - (style.paddingTop + guessedHeight(blocks.subList(context.firstBlock, blocks.size)) + style.paddingBottom))
        } else {
            0.0
        }
        val last = blocks.last()
        val below = last.style.marginBottom
        blocks[blocks.lastIndex] = last.copy(
            style = last.style.copy(
                marginBottom = if (style.paddingBottom > 0 || extra > 0) below + (style.paddingBottom + extra + style.marginBottom) else maxOf(below, style.marginBottom),
            ),
        )
    }

    /** About how high blocks are, with letters half as wide as high: a minimum height needs no more. */
    private fun guessedHeight(blocks: List<Block>): Double {
        var total = 0.0
        for ((i, block) in blocks.withIndex()) {
            val size = block.runs.firstOrNull()?.style?.fontSize ?: block.style.fontSize
            val width = maxOf(100.0, StyleResolver.ASSUMED_WIDTH - block.style.marginLeft - block.style.marginRight)
            val lines = maxOf(1.0, ceil(block.runs.sumOf { letters(it.text) } * size * 0.5 / width))
            total += block.style.marginTop + lines * (size * (block.style.lineHeight ?: 1.2))
            if (i < blocks.lastIndex) total += block.style.marginBottom
        }
        return total
    }

    private fun letters(text: String): Int {
        val each = BreakIterator.getCharacterInstance().apply { setText(text) }
        var count = 0
        while (each.next() != BreakIterator.DONE) count++
        return count
    }

    private fun pushWidth(style: ComputedStyle): Boolean {
        val width = style.width ?: return false
        widths += when (width.unit) {
            Length.Unit.ZERO -> return false
            Length.Unit.PERCENT -> shareOf(widths.lastOrNull(), width.value / 100)
            else -> Width(width.points(style.fontSize), isShare = false)
        }
        return true
    }

    private fun shareOf(outer: Width?, share: Double) = if (outer == null) Width(share, isShare = true) else Width(outer.value * share, outer.isShare)

    /** A picture's share of the width, as a share of the column or in points when something around it has a width. */
    private fun onColumn(width: Length?): Length? {
        if (width == null || width.unit != Length.Unit.PERCENT || widths.isEmpty()) return width
        val real = shareOf(widths.last(), width.value / 100)
        return if (real.isShare) Length(real.value * 100, Length.Unit.PERCENT) else Length(real.value, Length.Unit.PX)
    }

    private fun takeBreak(): Boolean = breakNext.also { breakNext = false }

    private fun addText(piece: String, at: Stretch, around: Around) {
        var skip = 0
        if (!around.inPre && piece.startsWith(" ")) {
            // No space where a line starts or after another one.
            val before = runs.lastOrNull()?.text?.last()
            if (before == null || before == ' ' || before == LINE_BREAK || before == '\t') skip = 1
        }
        if (skip == piece.length) return
        runs += Run(piece.substring(skip), Stretch(at.start + skip, at.length - skip), around.style, around.link, around.isNoteRef)
    }

    private fun kind(node: XmlNode, style: ComputedStyle): BlockKind = when {
        node.name.length == 2 && node.name[0] == 'h' && node.name[1] in '1'..'6' -> BlockKind.Heading(node.name[1] - '0')
        node.name == "pre" -> BlockKind.Preformatted
        style.display == Display.TABLE_ROW -> BlockKind.TableRow
        style.display == Display.LIST_ITEM -> BlockKind.ListItem(marker(node, style.listStyle))
        else -> BlockKind.Paragraph
    }

    private fun marker(node: XmlNode, style: ListStyle): String {
        val n by lazy {
            val before = node.parent?.elementChildren?.filter { it.name == "li" }?.indexOfFirst { it === node } ?: 0
            (node.parent?.attribute("start")?.toLongOrNull() ?: 1) + maxOf(0, before)
        }
        return when (style) {
            ListStyle.NONE -> ""
            ListStyle.DISC -> "•"
            ListStyle.CIRCLE -> "◦"
            ListStyle.SQUARE -> "▪"
            ListStyle.DECIMAL -> "$n."
            ListStyle.LOWER_ALPHA -> letters(n).lowercase() + "."
            ListStyle.UPPER_ALPHA -> letters(n) + "."
            ListStyle.LOWER_ROMAN -> roman(n).lowercase() + "."
            ListStyle.UPPER_ROMAN -> roman(n) + "."
        }
    }

    /** A to Z, then AA. */
    private fun letters(n: Long): String {
        var left = maxOf(1, n)
        val found = StringBuilder()
        while (left > 0) {
            left--
            found.insert(0, 'A' + (left % 26).toInt())
            left /= 26
        }
        return found.toString()
    }

    private fun roman(n: Long): String = buildString {
        var left = n.coerceIn(1, 3999).toInt()
        for ((value, sign) in ROMAN) while (left >= value) { append(sign); left -= value }
    }

    private fun target(href: String): String {
        if (WEB.any { href.startsWith(it, ignoreCase = true) }) return href
        val file = if (href.startsWith("#")) path else Paths.resolve(href, path)
        return Paths.fragment(href)?.let { "$file#$it" } ?: file
    }

    /** Ends a block: what was gathered becomes one. */
    private fun flush() {
        while (true) {
            val last = runs.lastOrNull() ?: break
            if (last.isGenerated || last.image != null || last.text.last() != ' ' && last.text.last() != LINE_BREAK) break
            runs.removeAt(runs.lastIndex)
            if (last.text.length > 1) runs += last.copy(text = last.text.dropLast(1), at = last.at.copy(length = last.at.length - 1))
        }
        while (runs.firstOrNull()?.let { it.isGenerated && it.text == "\t" } == true) runs.removeAt(0)
        val context = contexts.lastOrNull()
        if (runs.isEmpty() || context == null) return

        // Its own top margin is in `room` with those around it. Its bottom margin comes when it closes.
        val style = context.style.copy(marginLeft = context.left, marginRight = context.right, marginTop = room.total, marginBottom = 0.0)
        room = Room()
        val seen = runs.filter { it.image != null || it.text.any { c -> c != '\t' && c.category != CharCategory.SPACE_SEPARATOR } }
        val kind = when {
            seen.isNotEmpty() && seen.all { it.image != null } -> BlockKind.Image
            context.emitted && context.kind is BlockKind.ListItem -> BlockKind.Paragraph
            else -> context.kind
        }
        val real = runs.filter { !it.isGenerated }
        val start = real.firstOrNull()?.at?.start ?: canonical.length
        val end = real.lastOrNull()?.at?.end ?: start
        blocks += Block(kind, style, runs.toList(), Stretch(start, end - start), takeBreak(), false, if (context.emitted) null else context.id)
        context.emitted = true
        runs.clear()
    }

    private companion object {
        val NOTES = setOf("footnote", "endnote", "rearnote", "doc-footnote", "doc-endnote", "doc-rearnote")
        val WEB = listOf("http:", "https:", "mailto:")
        val ROMAN = listOf(1000 to "M", 900 to "CM", 500 to "D", 400 to "CD", 100 to "C", 90 to "XC", 50 to "L", 40 to "XL", 10 to "X", 9 to "IX", 5 to "V", 4 to "IV", 1 to "I")
    }
}
