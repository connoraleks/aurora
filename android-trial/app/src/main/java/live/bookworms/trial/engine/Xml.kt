package live.bookworms.trial.engine

import org.xml.sax.Attributes
import org.xml.sax.InputSource
import org.xml.sax.ext.DefaultHandler2
import java.io.StringReader
import javax.xml.parsers.SAXParserFactory

/** Elements with lowercased local names and attributes, plus text nodes (named "#text"). */
class XmlNode(val name: String, val attributes: Map<String, String> = emptyMap(), var text: String? = null) {
    val children = ArrayList<XmlNode>()
    var parent: XmlNode? = null
    val isElement get() = text == null
    fun attribute(name: String): String? = attributes[name.lowercase()]
    fun first(where: (XmlNode) -> Boolean): XmlNode? {
        if (where(this)) return this
        for (c in children) c.first(where)?.let { return it }
        return null
    }
    fun descendants(): List<XmlNode> {
        val out = ArrayList<XmlNode>()
        fun visit(n: XmlNode) { for (c in n.children) { out.add(c); visit(c) } }
        visit(this)
        return out
    }
    val textContent: String get() = text ?: buildString { for (c in children) append(c.textContent) }
    val elementChildren get() = children.filter { it.isElement }
    val previousElementSibling: XmlNode? get() {
        val siblings = parent?.elementChildren ?: return null
        val at = siblings.indexOfFirst { it === this }
        return if (at > 0) siblings[at - 1] else null
    }
    val isLastElementChild get() = parent?.elementChildren?.let { it.lastOrNull() === this } ?: true
    val classes: Set<String> get() = attribute("class")?.words()?.toSet() ?: emptySet()
    val id: String? get() = attribute("id") ?: attribute("xml:id")
    val semanticTypes: Set<String> get() =
        listOfNotNull(attribute("epub:type"), attribute("role")).joinToString(" ").lowercase().words().toSet()
}

internal fun String.words(): List<String> = split(Regex("\\s+")).filter { it.isNotEmpty() }

object Xml {
    fun parseLenient(data: ByteArray): XmlNode {
        val text = String(data, Charsets.UTF_8).removePrefix("\uFEFF")
        return try { parse(declaringKnownPrefixes(numericEntities(text))) }
        catch (e: Exception) { parse(declaringKnownPrefixes(repair(text))) }
    }

    fun parse(string: String): XmlNode {
        val factory = SAXParserFactory.newInstance().apply { isNamespaceAware = false; isValidating = false }
        val builder = TreeBuilder()
        val reader = factory.newSAXParser().xmlReader
        reader.contentHandler = builder
        reader.errorHandler = builder
        // Never fetches a DTD or an entity.
        reader.entityResolver = builder
        reader.parse(InputSource(StringReader(string)))
        return builder.root ?: throw IllegalStateException("unreadable XML")
    }

    private class TreeBuilder : DefaultHandler2() {
        var root: XmlNode? = null
        private val stack = ArrayList<XmlNode>()
        override fun resolveEntity(name: String?, publicId: String?, baseURI: String?, systemId: String?) = InputSource(StringReader(""))
        override fun resolveEntity(publicId: String?, systemId: String?) = InputSource(StringReader(""))
        override fun fatalError(e: org.xml.sax.SAXParseException) { throw e }
        override fun startElement(uri: String?, localName: String?, qName: String, a: Attributes) {
            val attributes = HashMap<String, String>()
            for (i in 0 until a.length) attributes[a.getQName(i).lowercase()] = a.getValue(i)
            val node = XmlNode(qName.substringAfterLast(':').lowercase(), attributes)
            val parent = stack.lastOrNull()
            if (parent != null) { node.parent = parent; parent.children.add(node) } else if (root == null) root = node
            stack.add(node)
        }
        override fun endElement(uri: String?, localName: String?, qName: String?) { stack.removeAt(stack.size - 1) }
        override fun characters(ch: CharArray, start: Int, length: Int) {
            val parent = stack.lastOrNull() ?: return
            val last = parent.children.lastOrNull()
            val s = String(ch, start, length)
            if (last?.text != null) last.text += s
            else parent.children.add(XmlNode("#text", text = s).also { it.parent = parent })
        }
    }

    private fun declaringKnownPrefixes(text: String): String {
        var result = text
        for ((prefix, uri) in listOf("epub" to "http://www.idpf.org/2007/ops", "xlink" to "http://www.w3.org/1999/xlink")) {
            if (!result.contains("$prefix:") || result.contains("xmlns:$prefix")) continue
            val root = Regex("<[A-Za-z][^\\s>/]*").find(result) ?: continue
            result = result.substring(0, root.range.last + 1) + " xmlns:$prefix=\"$uri\"" + result.substring(root.range.last + 1)
        }
        return result
    }

    private val entity = Regex("&([A-Za-z][A-Za-z0-9]*);")
    fun numericEntities(html: String): String {
        if (!html.contains('&')) return html
        return entity.replace(html) { m ->
            val name = m.groupValues[1]
            when {
                name in setOf("amp", "lt", "gt", "quot", "apos") -> m.value
                htmlEntities[name] != null -> "&#${htmlEntities[name]};"
                else -> "&amp;$name;"
            }
        }
    }

    private const val VOID = "br|hr|img|meta|link|input|col|area|base|wbr|source"
    fun repair(html: String): String {
        var t = html.replace(Regex("[\\u0000-\\u0008\\u000B\\u000C\\u000E-\\u001F]"), "")
        t = t.replace(Regex("<!DOCTYPE[^>]*>", RegexOption.IGNORE_CASE), "")
        t = numericEntities(t)
        t = t.replace(Regex("&(?!(#[0-9]+|#[xX][0-9a-fA-F]+|[A-Za-z][A-Za-z0-9]*);)"), "&amp;")
        t = t.replace(Regex("</($VOID)\\s*>", RegexOption.IGNORE_CASE), "")
        return t.replace(Regex("<($VOID)((?:\\s[^>]*?)?)\\s*(?<!/)>", RegexOption.IGNORE_CASE), "<$1$2/>")
    }
}
