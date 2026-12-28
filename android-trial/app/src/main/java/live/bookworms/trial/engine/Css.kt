package live.bookworms.trial.engine

data class Rgba(val r: Double, val g: Double, val b: Double, val a: Double = 1.0) {
    constructor(hex: Int) : this(((hex shr 16) and 255) / 255.0, ((hex shr 8) and 255) / 255.0, (hex and 255) / 255.0)
    val luminance get() = 0.2126 * r + 0.7152 * g + 0.0722 * b
    fun mixed(o: Rgba, t: Double) = Rgba(r + (o.r - r) * t, g + (o.g - g) * t, b + (o.b - b) * t, a)
    val argb: Int get() = (Math.round(a * 255).toInt() shl 24) or (Math.round(r * 255).toInt() shl 16) or
        (Math.round(g * 255).toInt() shl 8) or Math.round(b * 255).toInt()
}

data class CssLength(val value: Double, val unit: Unit) {
    enum class Unit { POINT, EM, REM, PERCENT, ZERO }
    fun points(fontSize: Double, root: Double = 16.0, percentOf: Double? = null) = when (unit) {
        Unit.POINT -> value; Unit.EM -> value * fontSize; Unit.REM -> value * root
        Unit.PERCENT -> value / 100 * (percentOf ?: fontSize); Unit.ZERO -> 0.0
    }
    companion object {
        private val pattern = Regex("^([+-]?(?:[0-9]+\\.?[0-9]*|\\.[0-9]+))(px|pt|em|rem|%|ex|ch|pc|in|cm|mm)?$")
        fun parse(s: String): CssLength? {
            val m = pattern.find(s.trim().lowercase()) ?: return null
            val v = m.groupValues[1].toDoubleOrNull() ?: return null
            if (v == 0.0) return CssLength(0.0, Unit.ZERO)
            return when (m.groupValues[2]) {
                "px", "", "pt" -> CssLength(v, Unit.POINT)
                "em" -> CssLength(v, Unit.EM); "rem" -> CssLength(v, Unit.REM); "%" -> CssLength(v, Unit.PERCENT)
                "ex", "ch" -> CssLength(v / 2, Unit.EM); "pc" -> CssLength(v * 12, Unit.POINT); "in" -> CssLength(v * 72, Unit.POINT)
                "cm" -> CssLength(v * 72 / 2.54, Unit.POINT); else -> CssLength(v * 72 / 25.4, Unit.POINT)
            }
        }
    }
}

fun parseColor(string: String): Rgba? {
    val s = string.trim().lowercase()
    if (s == "transparent") return Rgba(0.0, 0.0, 0.0, 0.0)
    if (s.startsWith("#")) {
        val h = s.drop(1)
        if (!h.all { it in '0'..'9' || it in 'a'..'f' }) return null
        val full = when (h.length) { 3, 4 -> h.map { "$it$it" }.joinToString(""); 6, 8 -> h; else -> return null }
        val c = Rgba(full.take(6).toInt(16))
        return if (full.length == 8) c.copy(a = full.takeLast(2).toInt(16) / 255.0) else c
    }
    if (s.startsWith("rgb") && '(' in s && ')' in s) {
        val p = s.substringAfter('(').substringBeforeLast(')').split(',', '/', ' ').filter { it.isNotBlank() }
        if (p.size < 3) return null
        fun ch(x: String) = if (x.endsWith("%")) x.dropLast(1).toDoubleOrNull()?.div(100) else x.toDoubleOrNull()?.div(255)
        val a = p.getOrNull(3)?.let { if (it.endsWith("%")) it.dropLast(1).toDoubleOrNull()?.div(100) else it.toDoubleOrNull() } ?: 1.0
        return Rgba((ch(p[0]) ?: return null).coerceIn(0.0, 1.0), (ch(p[1]) ?: return null).coerceIn(0.0, 1.0), (ch(p[2]) ?: return null).coerceIn(0.0, 1.0), a.coerceIn(0.0, 1.0))
    }
    return namedColors[s]?.let { Rgba(it) }
}

data class Declaration(val property: String, val value: String, val important: Boolean = false)
class Rule(val selector: Selector, val declarations: List<Declaration>, val order: Int)
data class FontFace(val family: String, val sources: List<String>, val weight: Int, val italic: Boolean)

class Stylesheet(val rules: List<Rule>, val fontFaces: List<FontFace>) {
    companion object {
        fun parse(text: String, basePath: String, firstOrder: Int = 0): Stylesheet {
            val rules = ArrayList<Rule>(); val faces = ArrayList<FontFace>(); var order = firstOrder
            fun collect(t: String) {
                for ((prelude, body) in statements(t)) {
                    val head = prelude.trim()
                    if (head.startsWith("@")) {
                        if (body == null) continue
                        when (head.drop(1).takeWhile { it.isLetter() || it == '-' }.lowercase()) {
                            "media" -> { val q = head.drop(6).lowercase().trim(); if (q.isEmpty() || "screen" in q || "all" in q) collect(body) }
                            "supports" -> collect(body)
                            "font-face" -> face(declarations(body), basePath)?.let { faces.add(it) }
                        }
                        continue
                    }
                    if (body == null || head.isEmpty()) continue
                    val d = declarations(body)
                    if (d.isEmpty()) continue
                    for (part in split(head, ',')) Selector.parse(part)?.let { rules.add(Rule(it, d, order)) }
                    order++
                }
            }
            collect(text.replace(Regex("/\\*[\\s\\S]*?\\*/"), " "))
            return Stylesheet(rules, faces)
        }

        private val importantEnd = Regex("!\\s*important\\s*$", RegexOption.IGNORE_CASE)
        fun declarations(block: String): List<Declaration> = split(block, ';').flatMap { item ->
            val colon = item.indexOf(':'); if (colon < 0) return@flatMap emptyList()
            val property = item.substring(0, colon).trim().lowercase()
            var value = item.substring(colon + 1).trim()
            val m = importantEnd.find(value)
            if (m != null) value = value.substring(0, m.range.first).trim()
            if (property.isEmpty() || value.isEmpty()) emptyList()
            else expand(property, value).map { Declaration(it.first, it.second, m != null) }
        }

        private val listKeywords = setOf("none", "disc", "circle", "square", "decimal", "lower-alpha", "upper-alpha", "lower-latin", "upper-latin", "lower-roman", "upper-roman")
        private fun expand(p: String, value: String): List<Pair<String, String>> = when (p) {
            "margin", "padding" -> {
                val v = value.words()
                if (v.size !in 1..4) emptyList() else {
                    val top = v[0]; val right = v.getOrElse(1) { top }; val bottom = v.getOrElse(2) { top }; val left = v.getOrElse(3) { right }
                    listOf("$p-top" to top, "$p-right" to right, "$p-bottom" to bottom, "$p-left" to left)
                }
            }
            "font" -> font(value)
            "background" -> value.words().firstOrNull { parseColor(it) != null }?.let { listOf("background-color" to it) } ?: emptyList()
            "list-style" -> value.lowercase().words().firstOrNull { it in listKeywords }?.let { listOf("list-style-type" to it) } ?: emptyList()
            "text-decoration-line" -> listOf("text-decoration" to value)
            "page-break-before" -> listOf("break-before" to value)
            "page-break-after" -> listOf("break-after" to value)
            else -> if (p.startsWith("border") || p.startsWith("-webkit-") || p.startsWith("-epub-") && p != "-epub-hyphens") emptyList() else listOf(p to value)
        }

        private val weights = setOf("bold", "bolder", "lighter", "100", "200", "300", "400", "500", "600", "700", "800", "900")
        private fun font(value: String): List<Pair<String, String>> {
            val out = ArrayList<Pair<String, String>>()
            for (m in Regex("\\S+").findAll(value)) {
                val t = m.value.lowercase()
                when {
                    t == "normal" -> {}
                    t == "italic" || t == "oblique" -> out.add("font-style" to t)
                    t == "small-caps" -> out.add("font-variant" to t)
                    t in weights -> out.add("font-weight" to t)
                    else -> {
                        val s = t.split("/", limit = 2)
                        out.add("font-size" to s[0]); if (s.size > 1) out.add("line-height" to s[1])
                        value.substring(m.range.last + 1).trim().takeIf { it.isNotEmpty() }?.let { out.add("font-family" to it) }
                        return out
                    }
                }
            }
            return emptyList()
        }

        private val url = Regex("url\\(\\s*(['\"]?)([^'\")]+)\\1\\s*\\)", RegexOption.IGNORE_CASE)
        private fun face(d: List<Declaration>, base: String): FontFace? {
            var family: String? = null; var sources = emptyList<String>(); var weight = 400; var italic = false
            for (x in d) when (x.property) {
                "font-family" -> family = unquote(x.value.substringBefore(','))
                "src" -> sources = url.findAll(x.value).map { it.groupValues[2].trim() }.filter { !it.startsWith("data:") }.map { Paths.resolve(it, base) }.toList()
                "font-weight" -> weight = StyleResolver.fontWeight(x.value, 400)
                "font-style" -> italic = x.value.lowercase() in setOf("italic", "oblique")
            }
            return if (family.isNullOrEmpty() || sources.isEmpty()) null else FontFace(family, sources, weight, italic)
        }

        fun unquote(s: String): String { val t = s.trim(); return if (t.length >= 2 && (t[0] == '"' || t[0] == '\'') && t.last() == t[0]) t.substring(1, t.length - 1) else t }

        private fun statements(text: String): List<Pair<String, String?>> {
            val out = ArrayList<Pair<String, String?>>(); var prelude = StringBuilder(); var i = 0; var quote: Char? = null
            while (i < text.length) {
                val c = text[i]
                if (quote != null) {
                    prelude.append(c)
                    if (c == '\\' && i + 1 < text.length) { prelude.append(text[i + 1]); i += 2; continue }
                    if (c == quote) quote = null
                    i++; continue
                }
                when (c) {
                    '"', '\'' -> { quote = c; prelude.append(c) }
                    ';' -> { out.add(prelude.toString() to null); prelude = StringBuilder() }
                    '{' -> {
                        var depth = 1; var j = i + 1; var q: Char? = null
                        while (j < text.length) {
                            val d = text[j]
                            if (q != null) { if (d == q) q = null } else if (d == '"' || d == '\'') q = d
                            else if (d == '{') depth++ else if (d == '}') { depth--; if (depth == 0) break }
                            j++
                        }
                        out.add(prelude.toString() to text.substring(i + 1, minOf(j, text.length))); prelude = StringBuilder(); i = j + 1; continue
                    }
                    '}' -> prelude = StringBuilder()
                    else -> prelude.append(c)
                }
                i++
            }
            return out
        }

        private fun split(text: String, separator: Char): List<String> {
            val parts = ArrayList<String>(); var current = StringBuilder(); var depth = 0; var quote: Char? = null
            for (c in text) {
                if (quote != null) { current.append(c); if (c == quote) quote = null; continue }
                when {
                    c == '"' || c == '\'' -> { quote = c; current.append(c) }
                    c == '(' -> { depth++; current.append(c) }
                    c == ')' -> { depth = maxOf(0, depth - 1); current.append(c) }
                    c == separator && depth == 0 -> { parts.add(current.toString()); current = StringBuilder() }
                    else -> current.append(c)
                }
            }
            parts.add(current.toString())
            return parts.map { it.trim() }.filter { it.isNotEmpty() }
        }
    }
}

/** Anything it doesn't know makes [parse] return null, so the rule is skipped rather than misapplied. */
class Selector private constructor(private val compounds: List<Compound>, private val combinators: List<Char>, val pseudoElement: String?) {
    val specificity = compounds.sumOf { it.specificity } + if (pseudoElement == null) 0 else 1

    private class Attribute(val name: String, val op: Char, val value: String) {
        fun matches(n: XmlNode): Boolean {
            val a = n.attribute(name) ?: return false
            return when (op) {
                '?' -> true; '=' -> a == value; '~' -> value in a.words(); '|' -> a == value || a.startsWith("$value-")
                '^' -> value.isNotEmpty() && a.startsWith(value); '$' -> value.isNotEmpty() && a.endsWith(value); else -> value.isNotEmpty() && value in a
            }
        }
    }

    private class Compound {
        var element: String? = null
        val ids = ArrayList<String>(); val classes = ArrayList<String>(); val attributes = ArrayList<Attribute>()
        val pseudo = ArrayList<String>(); val negations = ArrayList<Compound>()
        val specificity: Int get() = (listOf(this) + negations).sumOf { it.ids.size * 10000 + (it.classes.size + it.attributes.size + it.pseudo.size) * 100 + if (it.element == null) 0 else 1 }
        fun matches(n: XmlNode): Boolean {
            if (!n.isElement || element != null && element != n.name) return false
            if (!ids.all { it == n.id }) return false
            if (classes.isNotEmpty() && !n.classes.containsAll(classes)) return false
            if (!attributes.all { it.matches(n) }) return false
            for (p in pseudo) if (!when (p) {
                    "first-child" -> n.previousElementSibling == null
                    "last-child" -> n.isLastElementChild
                    "only-child" -> n.previousElementSibling == null && n.isLastElementChild
                    "first-of-type" -> n.parent?.elementChildren?.first { it.name == n.name }?.let { it === n } ?: true
                    "last-of-type" -> n.parent?.elementChildren?.last { it.name == n.name }?.let { it === n } ?: true
                    else -> n.parent == null
                }) return false
            return negations.none { it.matches(n) }
        }
    }

    fun matches(n: XmlNode) = match(compounds.size - 1, n)
    private fun match(i: Int, n: XmlNode): Boolean {
        if (!compounds[i].matches(n)) return false
        if (i == 0) return true
        when (combinators[i - 1]) {
            '>' -> return n.parent?.let { match(i - 1, it) } ?: false
            ' ' -> { var a = n.parent; while (a != null) { if (match(i - 1, a)) return true; a = a.parent }; return false }
            '+' -> return n.previousElementSibling?.let { match(i - 1, it) } ?: false
            else -> { var p = n.previousElementSibling; while (p != null) { if (match(i - 1, p)) return true; p = p.previousElementSibling }; return false }
        }
    }

    private class Scanner(val s: String) {
        var i = 0
        val end get() = i >= s.length
        fun space(): Boolean { val from = i; while (!end && s[i].isWhitespace()) i++; return i > from }
        fun ident(c: Char) = c.isLetterOrDigit() || c == '-' || c == '_' || c == '\\' || c.code > 127
        fun identifier(): String? {
            val r = StringBuilder()
            while (!end) { if (s[i] == '\\') { i++; if (end) break; r.append(s[i++]); continue }; if (!ident(s[i])) break; r.append(s[i++]) }
            return r.toString().ifEmpty { null }
        }
        fun qualified(): String? {
            val first = if (!end && s[i] == '*') { i++; "*" } else identifier() ?: return null
            if (!end && s[i] == '|' && i + 1 < s.length && s[i + 1] != '=') { i++; val l = identifier() ?: return null; return if (first == "*") l else "$first:$l" }
            return first
        }
        fun compound(): Pair<Compound, String?>? {
            val r = Compound(); var pe: String? = null; var any = false
            while (!end && pe == null) {
                val c = s[i]
                if (c == '*') { i++; if (!end && s[i] == '|') { i++; r.element = (identifier() ?: return null).lowercase() } }
                else if (ident(c) && !c.isDigit() && !any) r.element = (qualified() ?: return null).substringAfterLast(':').lowercase()
                else if (c == '.') { i++; r.classes.add(identifier() ?: return null) }
                else if (c == '#') { i++; r.ids.add(identifier() ?: return null) }
                else if (c == '[') { i++; r.attributes.add(attribute() ?: return null) }
                else if (c == ':') {
                    i++; val element = !end && s[i] == ':'; if (element) i++
                    val name = (identifier() ?: return null).lowercase()
                    if (name in setOf("first-letter", "first-line", "before", "after")) pe = name
                    else if (element) return null
                    else if (name in setOf("first-child", "last-child", "only-child", "first-of-type", "last-of-type", "root")) r.pseudo.add(name)
                    else if (name == "not") {
                        if (end || s[i] != '(') return null; i++; space()
                        val (inner, ip) = compound() ?: return null; if (ip != null) return null
                        space(); if (end || s[i] != ')') return null; i++; r.negations.add(inner)
                    } else return null
                } else break
                any = true
            }
            return if (any) r to pe else null
        }
        fun attribute(): Attribute? {
            space(); val name = (qualified() ?: return null).lowercase(); space(); if (end) return null
            if (s[i] == ']') { i++; return Attribute(name, '?', "") }
            val op = s[i]; if (op !in "=~|^$*") return null
            i += if (op == '=') 1 else 2; space(); if (end) return null
            val value: String
            if (s[i] == '"' || s[i] == '\'') { val q = s[i++]; val from = i; while (!end && s[i] != q) i++; if (end) return null; value = s.substring(from, i++) }
            else value = identifier() ?: return null
            space(); if (!end && (s[i] == 'i' || s[i] == 's')) { i++; space() }
            if (end || s[i] != ']') return null; i++
            return Attribute(name, op, value)
        }
    }

    companion object {
        fun parse(text: String): Selector? {
            val sc = Scanner(text.trim()); val compounds = ArrayList<Compound>(); val combinators = ArrayList<Char>(); var pe: String? = null; var pending: Char? = null
            while (!sc.end) {
                val space = sc.space(); if (sc.end) break
                val c = sc.s[sc.i]
                if (c == '>' || c == '+' || c == '~') { sc.i++; pending = c; continue }
                if (compounds.isNotEmpty()) { if (pending == null && space) pending = ' '; combinators.add(pending ?: return null) } else if (pending != null) return null
                pending = null
                if (pe != null) return null
                val (compound, p) = sc.compound() ?: return null
                compounds.add(compound); pe = p
            }
            return if (compounds.isEmpty() || pending != null) null else Selector(compounds, combinators, pe)
        }
    }
}
