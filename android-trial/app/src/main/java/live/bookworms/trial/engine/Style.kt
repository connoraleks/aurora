package live.bookworms.trial.engine

enum class Align { START, CENTER, END, JUSTIFY }
enum class Display { BLOCK, INLINE, LIST_ITEM, NONE, TABLE, TABLE_ROW, TABLE_CELL }
enum class ListStyle { NONE, DISC, CIRCLE, SQUARE, DECIMAL, LOWER_ALPHA, UPPER_ALPHA, LOWER_ROMAN, UPPER_ROMAN }
enum class Vertical { BASELINE, SUP, SUB }
enum class Transform { NONE, UPPER, LOWER, CAPITALIZE }

data class ComputedStyle(
    var fontFamilies: List<String> = listOf("serif"), var fontSize: Double = 16.0, var fontWeight: Int = 400, var italic: Boolean = false,
    var smallCaps: Boolean = false, var lineHeight: Double? = null, var textAlign: Align = Align.START, var textIndent: Double = 0.0,
    var marginTop: Double = 0.0, var marginBottom: Double = 0.0, var marginLeft: Double = 0.0, var marginRight: Double = 0.0,
    var paddingLeft: Double = 0.0, var paddingRight: Double = 0.0, var paddingTop: Double = 0.0, var paddingBottom: Double = 0.0,
    var minHeight: Double = 0.0, var letterSpacing: Double = 0.0, var transform: Transform = Transform.NONE,
    var underline: Boolean = false, var strikethrough: Boolean = false, var color: Rgba? = null, var display: Display = Display.BLOCK,
    var listStyle: ListStyle = ListStyle.NONE, var breakBefore: Boolean = false, var breakAfter: Boolean = false,
    var vertical: Vertical = Vertical.BASELINE, var width: CssLength? = null, var height: CssLength? = null, var preservesWhitespace: Boolean = false,
) {
    fun inherited() = copy(
        marginTop = 0.0, marginBottom = 0.0, marginLeft = 0.0, marginRight = 0.0, paddingLeft = 0.0, paddingRight = 0.0, paddingTop = 0.0, paddingBottom = 0.0,
        minHeight = 0.0, display = Display.INLINE, breakBefore = false, breakAfter = false, vertical = Vertical.BASELINE, width = null, height = null,
    )
}

class StyleResolver(sheets: List<Stylesheet>) {
    private val all = sheets.flatMap { it.rules }
    private val rules = all.filter { it.selector.pseudoElement == null }
    private val generated = all.filter { it.selector.pseudoElement == "before" || it.selector.pseudoElement == "after" }.groupBy { it.selector.pseudoElement }

    private class Weighted(val d: Declaration, val rank: Int, val specificity: Int, val order: Int)

    private fun cascade(w: List<Weighted>) = w.sortedWith(
        compareBy<Weighted> { it.d.important && it.rank > 0 }.thenBy { it.rank }.thenBy { it.specificity }.thenBy { it.order }).map { it.d }

    fun generatedContent(pseudo: String, node: XmlNode, style: ComputedStyle): Pair<String, ComputedStyle>? {
        val candidates = generated[pseudo] ?: return null
        val w = candidates.filter { it.selector.matches(node) }.flatMap { r -> r.declarations.map { Weighted(it, 1, r.selector.specificity, r.order) } }
        if (w.isEmpty()) return null
        val sorted = cascade(w)
        val text = contentText((sorted.lastOrNull { it.property == "content" } ?: return null).value, node)
        if (text.isNullOrEmpty()) return null
        val s = computed(sorted, style)
        return if (s.display == Display.NONE) null else text to s
    }

    fun style(node: XmlNode, parent: ComputedStyle): ComputedStyle {
        if (!node.isElement) return parent.inherited()
        val w = ArrayList<Weighted>()
        userAgent[node.name]?.forEachIndexed { i, d -> w.add(Weighted(d, 0, 0, i)) }
        for (r in rules) if (r.selector.matches(node)) for (d in r.declarations) w.add(Weighted(d, 1, r.selector.specificity, r.order))
        node.attribute("style")?.let { for (d in Stylesheet.declarations(it)) w.add(Weighted(d, 2, 0, 0)) }
        if (node.attribute("hidden") != null) w.add(Weighted(Declaration("display", "none"), 1, 0, -1))
        return computed(cascade(w), parent)
    }

    private fun computed(sorted: List<Declaration>, parent: ComputedStyle): ComputedStyle {
        val s = parent.inherited()
        sorted.lastOrNull { it.property == "font-size" }?.let { s.fontSize = fontSize(it.value, parent.fontSize) }
        for (d in sorted) if (d.property != "font-size") apply(d, s, parent)
        return s
    }

    private fun length(v: String, s: ComputedStyle, percentOf: Double? = null): Double? =
        if (v == "auto") 0.0 else CssLength.parse(v)?.points(s.fontSize, 16.0, percentOf)

    private fun fontSize(value: String, parent: Double): Double {
        val v = value.lowercase().trim()
        mapOf("xx-small" to 9.0, "x-small" to 10.0, "small" to 13.0, "medium" to 16.0, "large" to 18.0, "x-large" to 24.0, "xx-large" to 32.0, "xxx-large" to 48.0)[v]?.let { return it }
        if (v == "smaller") return parent * 0.83
        if (v == "larger") return parent * 1.2
        val l = CssLength.parse(v) ?: return parent
        return when (l.unit) { CssLength.Unit.EM -> l.value * parent; CssLength.Unit.PERCENT -> l.value / 100 * parent; else -> maxOf(1.0, l.points(parent)) }
    }

    private fun apply(d: Declaration, s: ComputedStyle, parent: ComputedStyle) {
        val v = d.value.trim(); val l = v.lowercase()
        if (l == "inherit") {
            when (d.property) {
                "font-family" -> s.fontFamilies = parent.fontFamilies; "font-weight" -> s.fontWeight = parent.fontWeight; "font-style" -> s.italic = parent.italic
                "color" -> s.color = parent.color; "line-height" -> s.lineHeight = parent.lineHeight; "text-align" -> s.textAlign = parent.textAlign
                "text-indent" -> s.textIndent = parent.textIndent; "margin-left" -> s.marginLeft = parent.marginLeft; "margin-right" -> s.marginRight = parent.marginRight
                "display" -> s.display = parent.display
            }
            return
        }
        val pages = setOf("always", "page", "left", "right", "recto", "verso")
        when (d.property) {
            "font-family" -> v.split(',').map { Stylesheet.unquote(it) }.filter { it.isNotEmpty() }.let { if (it.isNotEmpty()) s.fontFamilies = it }
            "font-weight" -> s.fontWeight = fontWeight(v, parent.fontWeight)
            "font-style" -> s.italic = l == "italic" || l == "oblique"
            "font-variant", "font-variant-caps" -> s.smallCaps = "small-caps" in l
            "line-height" -> if (l == "normal") s.lineHeight = null else l.toDoubleOrNull()?.let { s.lineHeight = it } ?: CssLength.parse(l)?.let {
                if (it.unit == CssLength.Unit.PERCENT) s.lineHeight = it.value / 100 else if (s.fontSize > 0) s.lineHeight = it.points(s.fontSize) / s.fontSize }
            "text-align" -> s.textAlign = when (l) { "center" -> Align.CENTER; "right", "end" -> Align.END; "justify" -> Align.JUSTIFY; else -> Align.START }
            "text-indent" -> length(l, s, W)?.let { s.textIndent = it }
            "margin-top" -> length(l, s, W)?.let { s.marginTop = it }
            "margin-bottom" -> length(l, s, W)?.let { s.marginBottom = it }
            "margin-left" -> length(l, s, W)?.let { s.marginLeft = it }
            "margin-right" -> length(l, s, W)?.let { s.marginRight = it }
            "padding-left" -> length(l, s, W)?.let { s.paddingLeft = it }
            "padding-right" -> length(l, s, W)?.let { s.paddingRight = it }
            "padding-top" -> length(l, s, W)?.let { s.paddingTop = it }
            "padding-bottom" -> length(l, s, W)?.let { s.paddingBottom = it }
            "min-height" -> if (!l.endsWith("%")) length(l, s)?.let { s.minHeight = maxOf(0.0, it) }
            "letter-spacing" -> s.letterSpacing = if (l == "normal") 0.0 else length(l, s) ?: s.letterSpacing
            "text-transform" -> s.transform = when (l) { "uppercase" -> Transform.UPPER; "lowercase" -> Transform.LOWER; "capitalize" -> Transform.CAPITALIZE; else -> Transform.NONE }
            "text-decoration" -> { if ("none" in l) { s.underline = false; s.strikethrough = false }; if ("underline" in l) s.underline = true; if ("line-through" in l) s.strikethrough = true }
            "color" -> parseColor(l)?.let { s.color = it }
            "display" -> when (l) {
                "none" -> s.display = Display.NONE; "block", "flex", "grid", "flow-root" -> s.display = Display.BLOCK; "list-item" -> s.display = Display.LIST_ITEM
                "table" -> s.display = Display.TABLE; "table-row" -> s.display = Display.TABLE_ROW; "table-cell" -> s.display = Display.TABLE_CELL
                "inline", "inline-block", "inline-flex", "contents" -> s.display = Display.INLINE
            }
            "list-style-type" -> when (l) {
                "none" -> s.listStyle = ListStyle.NONE; "disc" -> s.listStyle = ListStyle.DISC; "circle" -> s.listStyle = ListStyle.CIRCLE; "square" -> s.listStyle = ListStyle.SQUARE
                "decimal", "decimal-leading-zero" -> s.listStyle = ListStyle.DECIMAL; "lower-alpha", "lower-latin" -> s.listStyle = ListStyle.LOWER_ALPHA
                "upper-alpha", "upper-latin" -> s.listStyle = ListStyle.UPPER_ALPHA; "lower-roman" -> s.listStyle = ListStyle.LOWER_ROMAN; "upper-roman" -> s.listStyle = ListStyle.UPPER_ROMAN
            }
            "break-before" -> s.breakBefore = l in pages
            "break-after" -> s.breakAfter = l in pages
            "vertical-align" -> s.vertical = when (l) { "super" -> Vertical.SUP; "sub" -> Vertical.SUB; else -> Vertical.BASELINE }
            "width" -> s.width = CssLength.parse(l)
            "height" -> s.height = CssLength.parse(l)
            "white-space" -> s.preservesWhitespace = l.startsWith("pre")
        }
    }

    companion object {
        const val W = 320.0
        fun fontWeight(v: String, parent: Int) = when (val l = v.lowercase().trim()) {
            "normal" -> 400; "bold" -> 700; "bolder" -> if (parent < 600) 700 else 900; "lighter" -> if (parent >= 600) 400 else 100
            else -> l.toIntOrNull()?.coerceIn(100, 900) ?: parent
        }

        fun contentText(value: String, node: XmlNode): String? {
            val v = value.trim(); if (v.lowercase() in setOf("none", "normal", "")) return null
            val r = StringBuilder(); var i = 0
            while (i < v.length) {
                val c = v[i]
                if (c == '"' || c == '\'') {
                    i++
                    while (i < v.length && v[i] != c) {
                        if (v[i] == '\\' && i + 1 < v.length) {
                            i++
                            val hex = v.substring(i).takeWhile { it in '0'..'9' || it.lowercaseChar() in 'a'..'f' }.take(6)
                            if (hex.isNotEmpty() && Character.isValidCodePoint(hex.toInt(16))) { r.appendCodePoint(hex.toInt(16)); i += hex.length; if (i < v.length && v[i] == ' ') i++ }
                            else { if (v[i] != '\n') r.append(v[i]); i++ }
                        } else r.append(v[i++])
                    }
                    i++
                } else if (c.isWhitespace()) i++
                else {
                    val word = v.substring(i).takeWhile { !it.isWhitespace() && it !in "\"'(" }; i += word.length
                    var arg = ""
                    if (i < v.length && v[i] == '(') { val inner = v.substring(i).takeWhile { it != ')' }; arg = inner.drop(1).trim(); i = minOf(v.length, i + inner.length + 1) }
                    else if (word.isEmpty()) i++
                    when (word.lowercase()) { "open-quote" -> r.append('\u201C'); "close-quote" -> r.append('\u201D'); "attr" -> r.append(node.attribute(arg) ?: "") }
                }
            }
            return r.toString()
        }

        private val userAgent: Map<String, List<Declaration>> = HashMap<String, List<Declaration>>().apply {
            fun put(tags: String, css: String) { for (t in tags.split(" ")) put(t, Stylesheet.declarations(css)) }
            put("html body div section article aside nav header footer main figcaption address dl dt hgroup details summary fieldset form caption", "display: block")
            put("p figure", "display: block; margin-top: 1em; margin-bottom: 1em")
            put("dd", "display: block; margin-left: 40px")
            put("blockquote", "display: block; margin-top: 1em; margin-bottom: 1em; margin-left: 40px; margin-right: 40px")
            put("center", "display: block; text-align: center")
            for ((t, size, m) in listOf(Triple("h1", "2em", "0.67em"), Triple("h2", "1.5em", "0.83em"), Triple("h3", "1.17em", "1em"), Triple("h4", "1em", "1.33em"), Triple("h5", "0.83em", "1.67em"), Triple("h6", "0.67em", "2.33em")))
                put(t, "display: block; font-size: $size; font-weight: bold; margin-top: $m; margin-bottom: $m")
            put("ul", "display: block; padding-left: 40px; list-style-type: disc; margin-top: 1em; margin-bottom: 1em")
            put("ol", "display: block; padding-left: 40px; list-style-type: decimal; margin-top: 1em; margin-bottom: 1em")
            put("li", "display: list-item")
            put("pre", "display: block; font-family: monospace; white-space: pre; margin-top: 1em; margin-bottom: 1em")
            put("hr", "display: block; margin-top: 0.5em; margin-bottom: 0.5em")
            put("b strong", "font-weight: bold"); put("i em cite var dfn", "font-style: italic"); put("u ins", "text-decoration: underline")
            put("s del strike", "text-decoration: line-through"); put("tt code kbd samp", "font-family: monospace")
            put("sup", "font-size: 0.83em; vertical-align: super"); put("sub", "font-size: 0.83em; vertical-align: sub")
            put("small", "font-size: 0.83em"); put("big", "font-size: 1.17em")
            put("head script style title meta link template noscript", "display: none")
            put("table", "display: table; margin-top: 1em; margin-bottom: 1em"); put("tr", "display: table-row"); put("td", "display: table-cell")
            put("th", "display: table-cell; font-weight: bold"); put("thead tbody tfoot", "display: block")
        }
    }
}
