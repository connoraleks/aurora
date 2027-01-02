package live.bookworms.reader.css

import live.bookworms.reader.book.Paths
import live.bookworms.reader.book.trimmed
import live.bookworms.reader.book.words

data class Declaration(val property: String, val value: String, val important: Boolean = false)

/** [order] is its place across the chapter's stylesheets: later wins among equals. */
class Rule(val selector: Selector, val declarations: List<Declaration>, val order: Int)

/** A typeface the book brings. [sources] are paths in the book, the best first. */
data class FontFace(val family: String, val sources: List<String>, val weight: Int, val italic: Boolean)

class Stylesheet(val rules: List<Rule>, val fontFaces: List<FontFace>) {
    companion object {
        private val comment = Regex("/\\*[\\s\\S]*?\\*/")
        private val important = Regex("!\\s*important\\s*$", RegexOption.IGNORE_CASE)
        private val url = Regex("url\\(\\s*(['\"]?)([^'\")]+)\\1\\s*\\)", RegexOption.IGNORE_CASE)

        /** [base] is the file it is in, which its addresses start from. */
        fun parse(text: String, base: String, firstOrder: Int = 0): Stylesheet {
            val rules = ArrayList<Rule>()
            val faces = ArrayList<FontFace>()
            var order = firstOrder
            fun collect(css: String, depth: Int) {
                if (depth > DEEPEST) return
                for ((prelude, body) in statements(css)) {
                    val head = prelude.trimmed()
                    if (body == null || head.isEmpty()) continue // @import, @charset, @namespace
                    if (head.startsWith("@")) {
                        when (head.drop(1).takeWhile { it.isLetter() || it == '-' }.lowercase()) {
                            "media" -> if (isForPages(head.substring("@media".length).lowercase())) collect(body, depth + 1)
                            "supports" -> collect(body, depth + 1)
                            "font-face" -> fontFace(declarations(body), base)?.let { faces += it }
                        }
                        continue
                    }
                    val declarations = declarations(body)
                    if (declarations.isEmpty()) continue
                    for (part in apart(head, ',')) Selector.parse(part)?.let { rules += Rule(it, declarations, order) }
                    order++
                }
            }
            collect(comment.replace(text, " "), 0)
            return Stylesheet(rules, faces)
        }

        private const val DEEPEST = 32
        private val screens = Regex("\\b(screen|all)\\b")
        private val sideways = Regex("orientation\\s*:\\s*landscape")

        /** A page is upright, also beside another. Widths aren't asked about: they are for browsers' windows. */
        private fun isForPages(media: String) = media.isBlank() ||
            media.split(',').any { screens.containsMatchIn(it) && !sideways.containsMatchIn(it) && !it.trimmed().startsWith("not ") }

        /** `a: b; c: d !important`, with the short forms written out. */
        fun declarations(block: String): List<Declaration> = apart(block, ';').flatMap { item ->
            val colon = item.indexOf(':')
            if (colon < 0) return@flatMap emptyList()
            val property = item.substring(0, colon).trimmed().lowercase()
            val whole = item.substring(colon + 1).trimmed()
            val mark = important.find(whole)
            val value = if (mark == null) whole else whole.substring(0, mark.range.first).trim()
            if (property.isEmpty() || value.isEmpty()) emptyList() else expanded(property, value).map { (name, v) -> Declaration(name, v, mark != null) }
        }

        private val listStyles = setOf("none", "disc", "circle", "square", "decimal", "lower-alpha", "upper-alpha", "lower-latin", "upper-latin", "lower-roman", "upper-roman")

        private fun expanded(property: String, value: String): List<Pair<String, String>> = when (property) {
            "margin", "padding" -> {
                val parts = value.words()
                if (parts.size !in 1..4) emptyList()
                else {
                    val top = parts[0]
                    val right = parts.getOrElse(1) { top }
                    listOf("$property-top" to top, "$property-right" to right, "$property-bottom" to parts.getOrElse(2) { top }, "$property-left" to parts.getOrElse(3) { right })
                }
            }
            "font" -> font(value)
            "background" -> listOfNotNull(value.words().firstOrNull { Rgba.parse(it) != null }?.let { "background-color" to it })
            "list-style" -> listOfNotNull(value.lowercase().words().firstOrNull { it in listStyles }?.let { "list-style-type" to it })
            "text-decoration-line" -> listOf("text-decoration" to value)
            "page-break-before" -> listOf("break-before" to value)
            "page-break-after" -> listOf("break-after" to value)
            else ->
                if (property.startsWith("border") || property.startsWith("-webkit-") || property.startsWith("-epub-") && property != "-epub-hyphens") emptyList()
                else listOf(property to value)
        }

        private val weights = setOf("bold", "bolder", "lighter") + (100..900 step 100).map { "$it" }

        private fun font(value: String): List<Pair<String, String>> {
            val found = ArrayList<Pair<String, String>>()
            var at = 0
            for (word in value.words()) {
                at = value.indexOf(word, at) + word.length
                when (val w = word.lowercase()) {
                    "normal" -> Unit
                    "italic", "oblique" -> found += "font-style" to w
                    "small-caps" -> found += "font-variant" to w
                    in weights -> found += "font-weight" to w
                    else -> {
                        // The size, perhaps with "/line-height". What is left is the family.
                        val sizes = w.split("/", limit = 2).filter { it.isNotEmpty() }
                        if (sizes.isEmpty()) return emptyList()
                        found += "font-size" to sizes[0]
                        sizes.getOrNull(1)?.let { found += "line-height" to it }
                        value.substring(at).trim().takeIf { it.isNotEmpty() }?.let { found += "font-family" to it }
                        return found
                    }
                }
            }
            return emptyList() // a system font's name and other forms
        }

        private fun fontFace(declarations: List<Declaration>, base: String): FontFace? {
            var family = ""
            var sources = emptyList<String>()
            var weight = 400
            var italic = false
            for (d in declarations) when (d.property) {
                "font-family" -> family = unquoted(d.value.split(",").firstOrNull { it.isNotEmpty() } ?: d.value)
                "src" -> sources = urls(d.value).map { Paths.resolve(it, base) }
                "font-weight" -> weight = StyleResolver.fontWeight(d.value, 400)
                "font-style" -> italic = d.value.lowercase() in setOf("italic", "oblique")
            }
            return if (family.isEmpty() || sources.isEmpty()) null else FontFace(family, sources, weight, italic)
        }

        internal fun urls(value: String): List<String> = url.findAll(value).map { it.groupValues[2].trim() }.filter { !it.startsWith("data:") }.toList()

        internal fun unquoted(text: String): String {
            val t = text.trimmed()
            return if (t.length >= 2 && t[0] in "\"'" && t.last() == t[0]) t.substring(1, t.length - 1) else t
        }

        /** What is before a `{ block }`, with the block; or up to a `;`, without one. */
        private fun statements(text: String): List<Pair<String, String?>> {
            val found = ArrayList<Pair<String, String?>>()
            val prelude = StringBuilder()
            var i = 0
            var quote: Char? = null
            while (i < text.length) {
                val c = text[i]
                if (quote != null) {
                    prelude.append(c)
                    if (c == '\\' && i + 1 < text.length) prelude.append(text[++i])
                    else if (c == quote) quote = null
                } else when (c) {
                    '"', '\'' -> { quote = c; prelude.append(c) }
                    ';' -> { found += prelude.toString() to null; prelude.clear() }
                    '{' -> {
                        val end = blockEnd(text, i + 1)
                        found += prelude.toString() to text.substring(i + 1, end)
                        prelude.clear()
                        i = end
                    }
                    '}' -> prelude.clear() // one too many
                    else -> prelude.append(c)
                }
                i++
            }
            return found
        }

        private fun blockEnd(text: String, from: Int): Int {
            var depth = 1
            var quote: Char? = null
            for (i in from until text.length) {
                val c = text[i]
                when {
                    quote != null -> if (c == quote) quote = null
                    c == '"' || c == '\'' -> quote = c
                    c == '{' -> depth++
                    c == '}' -> if (--depth == 0) return i
                }
            }
            return text.length
        }

        /** Split outside quotes and parentheses. */
        private fun apart(text: String, separator: Char): List<String> {
            val parts = ArrayList<String>()
            var from = 0
            var depth = 0
            var quote: Char? = null
            for ((i, c) in text.withIndex()) when {
                quote != null -> if (c == quote) quote = null
                c == '"' || c == '\'' -> quote = c
                c == '(' -> depth++
                c == ')' -> depth = maxOf(0, depth - 1)
                c == separator && depth == 0 -> { parts += text.substring(from, i); from = i + 1 }
            }
            parts += text.substring(from)
            return parts.map { it.trimmed() }.filter { it.isNotEmpty() }
        }
    }
}
