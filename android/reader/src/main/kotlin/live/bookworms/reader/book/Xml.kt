package live.bookworms.reader.book

import java.nio.charset.Charset

/** What can't be read as XML, and where. */
class XmlError(val line: Int) : Exception("line $line")

/** An element with lowercased local name and attributes ("epub:type" keeps its prefix), or a piece of text. */
class XmlNode internal constructor(val name: String, val attributes: Map<String, String> = emptyMap(), text: String? = null) {
    /** Only a piece of text has one. */
    var text: String? = text
        internal set
    var parent: XmlNode? = null
        internal set
    private val below = ArrayList<XmlNode>()
    private val elements = ArrayList<XmlNode>()
    val children: List<XmlNode> get() = below
    val elementChildren: List<XmlNode> get() = elements

    /** Its place among its parent's elements. */
    var index = 0
        private set

    val isElement get() = text == null

    internal fun add(child: XmlNode) {
        child.parent = this
        below += child
        if (child.isElement) {
            child.index = elements.size
            elements += child
        }
    }

    fun attribute(name: String): String? = attributes[name.lowercase()]

    /** This one or the first below it, top to bottom. */
    fun first(where: (XmlNode) -> Boolean): XmlNode? {
        if (where(this)) return this
        for (child in below) child.first(where)?.let { return it }
        return null
    }

    /** All below it, top to bottom. */
    fun descendants(): List<XmlNode> = ArrayList<XmlNode>().also { found ->
        fun visit(node: XmlNode) { for (child in node.below) { found += child; visit(child) } }
        visit(this)
    }

    val textContent: String get() = text ?: buildString {
        fun visit(node: XmlNode) { node.text?.let(::append) ?: node.below.forEach(::visit) }
        visit(this@XmlNode)
    }

    val previousElementSibling: XmlNode? get() = parent?.elements?.getOrNull(index - 1)
    val isLastElementChild: Boolean get() = parent?.let { it.elements.last() === this } ?: true
    val classes: Set<String> by lazy(LazyThreadSafetyMode.PUBLICATION) { attribute("class")?.words()?.toSet() ?: emptySet() }
    val id: String? get() = attribute("id") ?: attribute("xml:id")

    /** What `epub:type` and `role` say it is: "footnote", "doc-noteref". */
    val semanticTypes: Set<String> get() = listOfNotNull(attribute("epub:type"), attribute("role")).joinToString(" ").lowercase().words().toSet()
}

/**
 * Reads XML as strictly as the library the iPhone has (libxml2), because what is refused is
 * repaired, and repaired text can't be allowed to differ. The phone's own parser isn't used: it is
 * another one than the computer's, which these tests run on. Nothing outside the text is fetched.
 */
object Xml {
    /** As it is, or else with the habits of HTML put right. Named HTML entities are known. */
    fun parseLenient(data: ByteArray): XmlNode {
        val text = decode(data)
        return try {
            parse(XhtmlRepair.numericEntities(text))
        } catch (_: XmlError) {
            parse(XhtmlRepair.repair(text))
        }
    }

    fun parse(text: String): XmlNode = XmlReader(declaringKnownPrefixes(text).replace("\r\n", "\n").replace('\r', '\n')).read()

    private val namedEncoding = Regex("^<\\?xml[^>]*?encoding\\s*=\\s*[\"']([A-Za-z0-9._-]+)[\"']")

    /** EPUB wants UTF-8 or UTF-16. What is neither is read as the encoding it names, if it names one. */
    private fun decode(data: ByteArray): String {
        val marked = when {
            data.size >= 2 && data[0] == 0xFF.toByte() && data[1] == 0xFE.toByte() -> String(data, 2, data.size - 2, Charsets.UTF_16LE)
            data.size >= 2 && data[0] == 0xFE.toByte() && data[1] == 0xFF.toByte() -> String(data, 2, data.size - 2, Charsets.UTF_16BE)
            else -> null
        }
        if (marked != null) return marked
        val text = String(data, Charsets.UTF_8).removePrefix("\uFEFF")
        if ('\uFFFD' !in text) return text
        val other = namedEncoding.find(String(data, 0, minOf(data.size, 200), Charsets.ISO_8859_1))?.groupValues?.get(1) ?: return text
        val charset = try { Charset.forName(other) } catch (_: IllegalArgumentException) { return text }
        return if (charset == Charsets.UTF_8 || charset.name().startsWith("UTF-16")) text else String(data, charset)
    }

    private val rootStart = Regex("<[^?!\\s>/][^\\s>/]*")

    /** Books use `epub:` and `xlink:` without saying what they are, which strict XML refuses. */
    private fun declaringKnownPrefixes(text: String): String {
        var result = text
        for ((prefix, address) in listOf("epub" to "http://www.idpf.org/2007/ops", "xlink" to "http://www.w3.org/1999/xlink")) {
            if ("$prefix:" !in result || "xmlns:$prefix" in result) continue
            val at = rootNameEnd(result) ?: continue
            result = result.substring(0, at) + " xmlns:$prefix=\"$address\"" + result.substring(at)
        }
        return result
    }

    private fun rootNameEnd(text: String): Int? {
        var at = 0
        while (true) {
            val open = text.indexOf('<', at)
            if (open < 0 || open + 1 >= text.length) return null
            if (text[open + 1] != '?' && text[open + 1] != '!') return rootStart.matchAt(text, open)?.range?.last?.plus(1)
            val close = text.indexOf('>', open)
            if (close < 0) return null
            at = close + 1
        }
    }
}

/** One reading of one text. */
private class XmlReader(private val s: String) {
    private companion object {
        /** As far as libxml2 goes, and little enough to walk through on a small thread. */
        const val DEEPEST = 257
    }

    private var at = 0
    private val open = ArrayList<XmlNode>()
    private val openNames = ArrayList<String>()
    private val prefixes = ArrayList<Set<String>>()
    private val pending = StringBuilder()

    private fun fail(): Nothing = throw XmlError(1 + s.substring(0, minOf(at, s.length)).count { it == '\n' })
    private fun has(text: String) = s.startsWith(text, at)
    private fun peek(): Char = if (at < s.length) s[at] else fail()

    fun read(): XmlNode {
        if (has("<?xml") && s.getOrNull(at + 5)?.isXmlSpace() == true) past("?>")
        outside(doctypeAllowed = true)
        if (at >= s.length || s[at] != '<') fail()
        element()
        content()
        outside(doctypeAllowed = false)
        if (at < s.length) fail()
        return root!!
    }

    private var root: XmlNode? = null

    private fun Char.isXmlSpace() = this == ' ' || this == '\n' || this == '\t' || this == '\r'
    private fun spaces(): Boolean {
        val from = at
        while (at < s.length && s[at].isXmlSpace()) at++
        return at > from
    }
    private fun past(text: String) {
        val found = s.indexOf(text, at)
        if (found < 0) { at = s.length; fail() }
        at = found + text.length
    }

    /** Before and after the root: spaces, comments, instructions and the DOCTYPE. */
    private fun outside(doctypeAllowed: Boolean) {
        var doctype = doctypeAllowed
        while (true) {
            spaces()
            when {
                has("<!--") -> comment()
                has("<?") -> instruction()
                doctype && has("<!DOCTYPE") -> { doctype(); doctype = false }
                else -> return
            }
        }
    }

    private fun comment() {
        at += 4
        val end = s.indexOf("--", at)
        if (end < 0 || s.getOrNull(end + 2) != '>') fail()
        checkCharacters(at, end)
        at = end + 3
    }

    private fun instruction() {
        at += 2
        if (name().equals("xml", ignoreCase = true)) fail()
        past("?>")
    }

    private fun doctype() {
        at += 9
        var quote: Char? = null
        var inside = false
        while (true) {
            val c = peek()
            when {
                quote != null -> if (c == quote) quote = null
                has("<!--") -> { comment(); continue }
                c == '"' || c == '\'' -> quote = c
                c == '[' -> inside = true
                c == ']' -> inside = false
                c == '>' && !inside -> { at++; return }
            }
            at++
        }
    }

    private fun isNameStart(c: Int) = c == ':'.code || c == '_'.code || c in 'a'.code..'z'.code || c in 'A'.code..'Z'.code ||
        c in 0xC0..0xD6 || c in 0xD8..0xF6 || c in 0xF8..0x2FF || c in 0x370..0x37D || c in 0x37F..0x1FFF || c in 0x200C..0x200D ||
        c in 0x2070..0x218F || c in 0x2C00..0x2FEF || c in 0x3001..0xD7FF || c in 0xF900..0xFDCF || c in 0xFDF0..0xFFFD || c in 0x10000..0xEFFFF
    private fun isNamePart(c: Int) = isNameStart(c) || c == '-'.code || c == '.'.code || c in '0'.code..'9'.code || c == 0xB7 || c in 0x300..0x36F || c in 0x203F..0x2040
    private fun isCharacter(c: Int) = c == 9 || c == 10 || c == 13 || c in 0x20..0xD7FF || c in 0xE000..0xFFFD || c in 0x10000..0x10FFFF

    private fun checkCharacters(from: Int, to: Int) {
        var i = from
        while (i < to) {
            val c = s.codePointAt(i)
            if (!isCharacter(c)) { at = i; fail() }
            i += Character.charCount(c)
        }
    }

    private fun name(): String {
        val from = at
        if (at >= s.length || !isNameStart(s.codePointAt(at))) fail()
        while (at < s.length) {
            val c = s.codePointAt(at)
            if (!isNamePart(c)) break
            at += Character.charCount(c)
        }
        return s.substring(from, at)
    }

    /** What `&…;` stands for. Only the five names of XML itself are known here. */
    private fun reference(into: StringBuilder) {
        val end = s.indexOf(';', at)
        if (end < 0 || end - at > 12) fail()
        val inner = s.substring(at + 1, end)
        when (inner) {
            "amp" -> into.append('&')
            "lt" -> into.append('<')
            "gt" -> into.append('>')
            "quot" -> into.append('"')
            "apos" -> into.append('\'')
            else -> {
                if (!inner.startsWith("#")) fail()
                val hex = inner.startsWith("#x")
                val digits = inner.substring(if (hex) 2 else 1)
                if (digits.isEmpty() || !digits.all { it in '0'..'9' || hex && (it in 'a'..'f' || it in 'A'..'F') }) fail()
                val code = digits.toIntOrNull(if (hex) 16 else 10) ?: fail()
                if (!isCharacter(code)) fail()
                into.appendCodePoint(code)
            }
        }
        at = end + 1
    }

    private fun attributes(): Map<String, String>? {
        if (peek() == '>' || peek() == '/') return null
        val found = LinkedHashMap<String, String>()
        val written = HashSet<String>()
        while (true) {
            val apart = spaces()
            if (peek() == '>' || peek() == '/') break
            if (!apart) fail()
            val name = name()
            if (!written.add(name)) fail()
            spaces()
            if (peek() != '=') fail()
            at++
            spaces()
            val quote = peek()
            if (quote != '"' && quote != '\'') fail()
            at++
            val value = StringBuilder()
            while (peek() != quote) {
                when (val c = s[at]) {
                    '<' -> fail()
                    '&' -> reference(value)
                    '\n', '\t' -> { value.append(' '); at++ }
                    else -> { checkCharacters(at, at + (if (c.isHighSurrogate()) 2 else 1).coerceAtMost(s.length - at)); value.append(c); at++; if (c.isHighSurrogate()) value.append(s[at++]) }
                }
            }
            at++
            found[name.lowercase()] = value.toString()
            if (name.startsWith("xmlns:")) declared = (declared ?: HashSet()).also { it += name.substring(6) }
            else prefix(name)?.let { used += it }
        }
        return found
    }

    private var declared: HashSet<String>? = null
    private val used = ArrayList<String>()
    private fun prefix(name: String) = name.substringBefore(':', "").takeIf { it.isNotEmpty() && it != "xml" && it != "xmlns" }

    private fun element() {
        at++
        declared = null
        used.clear()
        val name = name()
        prefix(name)?.let { used += it }
        val attributes = attributes() ?: emptyMap()
        val known = (prefixes.lastOrNull() ?: emptySet()).let { above -> declared?.let { above + it } ?: above }
        if (!known.containsAll(used)) fail()
        val node = XmlNode(name.substringAfterLast(':').lowercase(), attributes)
        text()
        open.lastOrNull()?.add(node)
        if (root == null) root = node
        if (peek() == '/') {
            at++
            if (peek() != '>') fail()
            at++
            return
        }
        at++
        if (open.size >= DEEPEST) fail()
        open += node
        openNames += name
        prefixes += known
    }

    /** The words gathered so far become one piece of text. */
    private fun text() {
        if (pending.isEmpty()) return
        open.last().add(XmlNode("#text", text = pending.toString()))
        pending.clear()
    }

    private fun content() {
        while (open.isNotEmpty()) {
            val next = s.indexOfAny(charArrayOf('<', '&'), at).let { if (it < 0) s.length else it }
            if (next > at) {
                checkCharacters(at, next)
                // Looked for only in here: it can't go on past a "<" or "&".
                for (i in at..next - 3) if (s[i] == ']' && s[i + 1] == ']' && s[i + 2] == '>') fail()
                pending.append(s, at, next)
                at = next
            }
            if (at >= s.length) fail()
            when {
                s[at] == '&' -> reference(pending)
                has("</") -> close()
                has("<!--") -> comment()
                has("<![CDATA[") -> {
                    at += 9
                    val from = at
                    past("]]>")
                    checkCharacters(from, at - 3)
                    pending.append(s, from, at - 3)
                }
                has("<?") -> instruction()
                else -> element()
            }
        }
    }

    private fun close() {
        at += 2
        if (!has(openNames.last())) fail()
        at += openNames.last().length
        spaces()
        if (peek() != '>') fail()
        at++
        text()
        open.removeAt(open.lastIndex)
        openNames.removeAt(openNames.lastIndex)
        prefixes.removeAt(prefixes.lastIndex)
    }
}

/** Puts right what HTML allows and XML doesn't. */
object XhtmlRepair {
    private const val EMPTY = "br|hr|img|meta|link|input|col|area|base|wbr|source"
    private val control = Regex("[\\u0000-\\u0008\\u000B\\u000C\\u000E-\\u001F]")
    private val doctype = Regex("<!DOCTYPE[^>]*>", RegexOption.IGNORE_CASE)
    private val bareAmpersand = Regex("&(?!(#[0-9]+|#[xX][0-9a-fA-F]+|[A-Za-z][A-Za-z0-9]*);)")
    private val emptyClosed = Regex("</($EMPTY)\\s*>", RegexOption.IGNORE_CASE)
    private val emptyOpened = Regex("<($EMPTY)((?:\\s[^>]*?)?)\\s*(?<!/)>", RegexOption.IGNORE_CASE)
    private val named = Regex("&([A-Za-z][A-Za-z0-9]*);")
    private val xmlsOwn = setOf("amp", "lt", "gt", "quot", "apos")

    fun repair(html: String): String {
        var text = doctype.replace(control.replace(html, ""), "")
        text = bareAmpersand.replace(numericEntities(text), "&amp;")
        return emptyOpened.replace(emptyClosed.replace(text, "")) { "<${it.groupValues[1]}${it.groupValues[2]}/>" }
    }

    /** `&eacute;` by its number; a name nobody knows as the words it is. */
    fun numericEntities(html: String): String {
        if ('&' !in html) return html
        return named.replace(html) { found ->
            val name = found.groupValues[1]
            when {
                name in xmlsOwn -> found.value
                name in Entities.codes -> "&#${Entities.codes[name]};"
                else -> "&amp;$name;"
            }
        }
    }
}
