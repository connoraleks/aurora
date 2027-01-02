package live.bookworms.reader.css

import live.bookworms.reader.book.XmlNode
import live.bookworms.reader.book.isSpace

/** What each element looks like: a browser's own rules, then the book's, then the element's `style`, and what is inherited. */
class StyleResolver(sheets: List<Stylesheet>, private val rootFontSize: Double = 16.0) {
    private val rules: List<Rule>
    private val generated: Map<String?, List<Rule>>

    init {
        val (plain, pseudo) = sheets.flatMap { it.rules }.partition { it.selector.pseudoElement == null }
        rules = plain
        generated = pseudo.groupBy { it.selector.pseudoElement }
    }

    /** The words and look of an element's `::before` or `::after`. Counters and pictures aren't made. */
    fun generated(pseudo: String, node: XmlNode, style: ComputedStyle): Pair<String, ComputedStyle>? {
        val said = (generated[pseudo] ?: return null).filter { it.selector.matches(node) }
            .flatMap { rule -> rule.declarations.map { Weighted(it, 1, rule.selector.specificity, rule.order) } }
        val sorted = cascade(said)
        val content = sorted.lastOrNull { it.property == "content" } ?: return null
        val text = contentText(content.value, node)?.ifEmpty { null } ?: return null
        val own = computed(sorted, style)
        return if (own.display == Display.NONE) null else text to own
    }

    fun style(node: XmlNode, parent: ComputedStyle): ComputedStyle {
        if (!node.isElement) return parent.inherited()
        val said = ArrayList<Weighted>()
        for ((i, d) in (browser[node.name] ?: emptyList()).withIndex()) said += Weighted(d, 0, 0, i)
        for (rule in rules) if (rule.selector.matches(node)) for (d in rule.declarations) said += Weighted(d, 1, rule.selector.specificity, rule.order)
        node.attribute("style")?.let { own -> for (d in Stylesheet.declarations(own)) said += Weighted(d, 2, 0, 0) }
        if (node.attribute("hidden") != null) said += Weighted(Declaration("display", "none"), 1, 0, -1)
        return computed(cascade(said), parent)
    }

    /** [rank]: 0 a browser's, 1 the book's, 2 the element's own. */
    private class Weighted(val declaration: Declaration, val rank: Int, val specificity: Int, val order: Int)

    /** In the order they count, the winner last. */
    private fun cascade(said: List<Weighted>): List<Declaration> = said.sortedWith(
        compareBy<Weighted> { it.declaration.important && it.rank > 0 }.thenBy { it.rank }.thenBy { it.specificity }.thenBy { it.order },
    ).map { it.declaration }

    private fun computed(sorted: List<Declaration>, parent: ComputedStyle): ComputedStyle {
        var style = parent.inherited()
        // The size first: what is in em depends on it.
        sorted.lastOrNull { it.property == "font-size" }?.let { style = style.copy(fontSize = fontSize(it.value, parent.fontSize)) }
        for (d in sorted) if (d.property != "font-size") style = applied(d, style, parent)
        return style
    }

    private val sizes = mapOf("xx-small" to 9, "x-small" to 10, "small" to 13, "medium" to 16, "large" to 18, "x-large" to 24, "xx-large" to 32, "xxx-large" to 48)

    private fun fontSize(value: String, parent: Double): Double = sizeSaid(value, parent).coerceIn(0.0, MOST_SIZE)

    private fun sizeSaid(value: String, parent: Double): Double {
        val v = value.lowercase().trim()
        sizes[v]?.let { return it * rootFontSize / 16 }
        if (v == "smaller") return parent * 0.83
        if (v == "larger") return parent * 1.2
        val length = Length.parse(v)?.takeIf { it.value >= 0 } ?: return parent
        return when (length.unit) {
            Length.Unit.EM -> length.value * parent
            Length.Unit.PERCENT -> length.value / 100 * parent
            else -> maxOf(1.0, length.points(parent, rootFontSize))
        }
    }

    private fun applied(d: Declaration, s: ComputedStyle, parent: ComputedStyle): ComputedStyle {
        val value = d.value.trim()
        val lower = value.lowercase()
        if (lower == "inherit") return inherit(d.property, s, parent)
        fun points(percentOf: Double? = null): Double? = if (lower == "auto") 0.0 else Length.parse(lower)?.points(s.fontSize, rootFontSize, percentOf)
        fun across() = points(ASSUMED_WIDTH)
        return when (d.property) {
            "font-family" -> value.split(",").map { Stylesheet.unquoted(it) }.filter { it.isNotEmpty() }.let { if (it.isEmpty()) s else s.copy(fontFamilies = it) }
            "font-weight" -> s.copy(fontWeight = fontWeight(value, parent.fontWeight))
            "font-style" -> s.copy(italic = lower == "italic" || lower == "oblique")
            "font-variant", "font-variant-caps" -> s.copy(smallCaps = "small-caps" in lower)
            "line-height" -> {
                val number = lower.cssNumber()
                val length = Length.parse(lower)
                when {
                    lower == "normal" -> s.copy(lineHeight = null)
                    number != null -> s.copy(lineHeight = number)
                    length == null -> s
                    length.unit == Length.Unit.PERCENT -> s.copy(lineHeight = length.value / 100)
                    s.fontSize > 0 -> s.copy(lineHeight = length.points(s.fontSize, rootFontSize) / s.fontSize)
                    else -> s
                }
            }
            "text-align" -> s.copy(textAlign = when (lower) {
                "center" -> Align.CENTER
                "right", "end" -> Align.END
                "justify" -> Align.JUSTIFY
                else -> Align.START
            })
            "text-indent" -> across()?.let { s.copy(textIndent = it) } ?: s
            "margin-top" -> across()?.let { s.copy(marginTop = it) } ?: s
            "margin-bottom" -> across()?.let { s.copy(marginBottom = it) } ?: s
            "margin-left" -> across()?.let { s.copy(marginLeft = it) } ?: s
            "margin-right" -> across()?.let { s.copy(marginRight = it) } ?: s
            "padding-left" -> across()?.let { s.copy(paddingLeft = it) } ?: s
            "padding-right" -> across()?.let { s.copy(paddingRight = it) } ?: s
            "padding-top" -> across()?.let { s.copy(paddingTop = it) } ?: s
            "padding-bottom" -> across()?.let { s.copy(paddingBottom = it) } ?: s
            // A share of a page nobody knows the height of can't be kept.
            "min-height" -> if (lower.endsWith("%")) s else points()?.let { s.copy(minHeight = maxOf(0.0, it)) } ?: s
            "letter-spacing" -> s.copy(letterSpacing = if (lower == "normal") 0.0 else points() ?: s.letterSpacing)
            "text-transform" -> s.copy(letterCase = when (lower) {
                "uppercase" -> LetterCase.UPPERCASE
                "lowercase" -> LetterCase.LOWERCASE
                "capitalize" -> LetterCase.CAPITALIZE
                else -> LetterCase.NONE
            })
            "text-decoration" -> {
                val none = "none" in lower
                s.copy(underline = "underline" in lower || !none && s.underline, strikethrough = "line-through" in lower || !none && s.strikethrough)
            }
            "color" -> Rgba.parse(lower)?.let { s.copy(color = it) } ?: s
            "background-color" -> s.copy(backgroundColor = Rgba.parse(lower))
            "display" -> displays[lower]?.let { s.copy(display = it) } ?: s
            "list-style-type" -> listStyles[lower]?.let { s.copy(listStyle = it) } ?: s
            "break-before" -> s.copy(breakBefore = lower in breaks)
            "break-after" -> s.copy(breakAfter = lower in breaks)
            "vertical-align" -> s.copy(vertical = when (lower) { "super" -> Vertical.SUP; "sub" -> Vertical.SUB; else -> Vertical.BASELINE })
            "width" -> s.copy(width = Length.parse(lower))
            "height" -> s.copy(height = Length.parse(lower))
            "white-space" -> s.copy(preservesWhitespace = lower.startsWith("pre"))
            else -> s
        }
    }

    private fun inherit(property: String, s: ComputedStyle, parent: ComputedStyle): ComputedStyle = when (property) {
        "font-family" -> s.copy(fontFamilies = parent.fontFamilies)
        "font-weight" -> s.copy(fontWeight = parent.fontWeight)
        "font-style" -> s.copy(italic = parent.italic)
        "color" -> s.copy(color = parent.color)
        "line-height" -> s.copy(lineHeight = parent.lineHeight)
        "text-align" -> s.copy(textAlign = parent.textAlign)
        "text-indent" -> s.copy(textIndent = parent.textIndent)
        "margin-left" -> s.copy(marginLeft = parent.marginLeft)
        "margin-right" -> s.copy(marginRight = parent.marginRight)
        "display" -> s.copy(display = parent.display)
        else -> s
    }

    companion object {
        /** What a share of the width is a share of: how wide the column really is isn't known yet. */
        const val ASSUMED_WIDTH = 320.0
        /** A letter higher than any page. */
        private const val MOST_SIZE = 1000.0

        private val breaks = setOf("always", "page", "left", "right", "recto", "verso")
        private val displays = mapOf(
            "none" to Display.NONE, "block" to Display.BLOCK, "flex" to Display.BLOCK, "grid" to Display.BLOCK, "flow-root" to Display.BLOCK,
            "list-item" to Display.LIST_ITEM, "table" to Display.TABLE, "table-row" to Display.TABLE_ROW, "table-cell" to Display.TABLE_CELL,
            "inline" to Display.INLINE, "inline-block" to Display.INLINE, "inline-flex" to Display.INLINE, "contents" to Display.INLINE,
        )
        private val listStyles = mapOf(
            "none" to ListStyle.NONE, "disc" to ListStyle.DISC, "circle" to ListStyle.CIRCLE, "square" to ListStyle.SQUARE,
            "decimal" to ListStyle.DECIMAL, "decimal-leading-zero" to ListStyle.DECIMAL, "lower-alpha" to ListStyle.LOWER_ALPHA, "lower-latin" to ListStyle.LOWER_ALPHA,
            "upper-alpha" to ListStyle.UPPER_ALPHA, "upper-latin" to ListStyle.UPPER_ALPHA, "lower-roman" to ListStyle.LOWER_ROMAN, "upper-roman" to ListStyle.UPPER_ROMAN,
        )

        internal fun fontWeight(value: String, parent: Int): Int = when (val v = value.lowercase().trim()) {
            "normal" -> 400
            "bold" -> 700
            "bolder" -> if (parent < 600) 700 else 900
            "lighter" -> if (parent >= 600) 400 else 100
            else -> v.toIntOrNull()?.coerceIn(100, 900) ?: parent
        }

        /** What `content` says in words: strings, quotes and attributes. Null when it says there is nothing. */
        internal fun contentText(value: String, node: XmlNode): String? {
            val v = value.trim()
            if (v.lowercase() in setOf("none", "normal", "")) return null
            val found = StringBuilder()
            var i = 0
            while (i < v.length) {
                val c = v[i]
                if (c == '"' || c == '\'') {
                    i++
                    while (i < v.length && v[i] != c) {
                        if (v[i] != '\\' || i + 1 == v.length) { found.append(v[i++]); continue }
                        i++
                        val hex = v.substring(i).takeWhile { it in '0'..'9' || it.lowercaseChar() in 'a'..'f' }.take(6)
                        val code = hex.toIntOrNull(16)?.takeIf { it <= 0x10FFFF && it !in 0xD800..0xDFFF }
                        if (code != null) {
                            found.appendCodePoint(code)
                            i += hex.length
                            if (i < v.length && v[i] == ' ') i++
                        } else {
                            if (v[i] != '\n') found.append(v[i])
                            i++
                        }
                    }
                    i++
                } else if (c.isSpace()) {
                    i++
                } else {
                    val word = v.substring(i).takeWhile { !it.isSpace() && it != '"' && it != '\'' && it != '(' }
                    i += word.length
                    var argument = ""
                    if (i < v.length && v[i] == '(') {
                        val end = v.indexOf(')', i).let { if (it < 0) v.length else it }
                        argument = v.substring(i + 1, end).trim()
                        i = end + 1
                    }
                    when (word.lowercase()) {
                        "open-quote" -> found.append('\u201C')
                        "close-quote" -> found.append('\u201D')
                        "attr" -> found.append(node.attribute(argument) ?: "")
                    }
                }
            }
            return found.toString()
        }

        /** How a browser shows what no book says anything about. */
        private val browser: Map<String, List<Declaration>> = buildMap {
            fun rule(names: String, css: String) { for (name in names.split(" ")) put(name, Stylesheet.declarations(css)) }
            rule("html body div section article aside nav header footer main figcaption address dl dt hgroup details summary fieldset form caption thead tbody tfoot", "display: block")
            rule("p", "display: block; margin-top: 1em; margin-bottom: 1em")
            rule("dd", "display: block; margin-left: 40px")
            rule("blockquote", "display: block; margin-top: 1em; margin-bottom: 1em; margin-left: 40px; margin-right: 40px")
            rule("figure", "display: block; margin-top: 1em; margin-bottom: 1em")
            rule("center", "display: block; text-align: center")
            for ((name, size, margin) in listOf("h1 2em 0.67em", "h2 1.5em 0.83em", "h3 1.17em 1em", "h4 1em 1.33em", "h5 0.83em 1.67em", "h6 0.67em 2.33em").map { it.split(" ") }) {
                rule(name, "display: block; font-size: $size; font-weight: bold; margin-top: $margin; margin-bottom: $margin")
            }
            rule("ul", "display: block; padding-left: 40px; list-style-type: disc; margin-top: 1em; margin-bottom: 1em")
            rule("ol", "display: block; padding-left: 40px; list-style-type: decimal; margin-top: 1em; margin-bottom: 1em")
            rule("li", "display: list-item")
            rule("pre", "display: block; font-family: monospace; white-space: pre; margin-top: 1em; margin-bottom: 1em")
            rule("hr", "display: block; margin-top: 0.5em; margin-bottom: 0.5em")
            rule("b strong", "font-weight: bold")
            rule("i em cite var dfn", "font-style: italic")
            rule("u ins", "text-decoration: underline")
            rule("s del strike", "text-decoration: line-through")
            rule("tt code kbd samp", "font-family: monospace")
            rule("sup", "font-size: 0.83em; vertical-align: super")
            rule("sub", "font-size: 0.83em; vertical-align: sub")
            rule("small", "font-size: 0.83em")
            rule("big", "font-size: 1.17em")
            rule("head script style title meta link template noscript", "display: none")
            rule("table", "display: table; margin-top: 1em; margin-bottom: 1em")
            rule("tr", "display: table-row")
            rule("td", "display: table-cell")
            rule("th", "display: table-cell; font-weight: bold")
        }
    }
}
