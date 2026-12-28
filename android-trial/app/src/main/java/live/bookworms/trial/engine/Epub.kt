package live.bookworms.trial.engine

import java.io.File
import java.net.URLDecoder
import java.util.zip.ZipFile

object Paths {
    fun decode(s: String) = try { URLDecoder.decode(s.replace("+", "%2B"), "UTF-8") } catch (_: Exception) { s }
    fun normalize(path: String): String {
        val parts = ArrayList<String>()
        for (c in decode(path).split('/')) when (c) { "", "." -> {}; ".." -> if (parts.isNotEmpty()) parts.removeAt(parts.size - 1); else -> parts.add(c) }
        return parts.joinToString("/")
    }
    fun resolve(href: String, base: String): String {
        val t = href.takeWhile { it != '#' && it != '?' }
        if (t.startsWith("/")) return normalize(t)
        val dir = base.split('/').filter { it.isNotEmpty() }.dropLast(1).joinToString("/")
        return normalize(if (dir.isEmpty()) t else "$dir/$t")
    }
    fun fragment(href: String): String? = href.substringAfter('#', "").ifEmpty { null }?.let { decode(it) }
}

class Resource(val index: Int, val href: String, val linear: Boolean)
class TocEntry(val title: String, val href: String, val fragment: String?, val children: List<TocEntry>)

class Epub(file: File) {
    private val zip = ZipFile(file)
    private val entries = zip.entries().asSequence().filter { !it.isDirectory }.associateBy { Paths.normalize(it.name) }
    val title: String?
    val authors: List<String>
    val identifier: String?
    val readingOrder: List<Resource>
    val toc: List<TocEntry>

    /** ZipFile may be read from several threads at once. */
    fun data(path: String): ByteArray? = entries[Paths.normalize(path)]?.let { e -> zip.getInputStream(e).use { it.readBytes() } }

    init {
        val roots = Xml.parseLenient(data("META-INF/container.xml") ?: error("This EPUB is missing parts it needs to open.")).descendants().filter { it.name == "rootfile" }
        val packagePath = Paths.normalize((roots.firstOrNull { it.attribute("media-type") == "application/oebps-package+xml" } ?: roots.first()).attribute("full-path")!!)
        val root = Xml.parseLenient(data(packagePath)!!)
        val all = root.descendants().filter { it.isElement }
        val meta = all.firstOrNull { it.name == "metadata" }?.descendants()?.filter { it.isElement } ?: emptyList()
        fun clean(n: XmlNode?) = n?.textContent?.words()?.joinToString(" ")?.ifEmpty { null }
        title = clean(meta.firstOrNull { it.name == "title" }); authors = meta.filter { it.name == "creator" }.mapNotNull { clean(it) }
        val ids = meta.filter { it.name == "identifier" }; val uid = root.attribute("unique-identifier")
        identifier = clean(ids.firstOrNull { uid != null && it.id == uid } ?: ids.firstOrNull())
        val manifest = all.filter { it.name == "item" && it.id != null && it.attribute("href") != null }.associateBy { it.id!! }
        fun path(n: XmlNode) = Paths.resolve(n.attribute("href")!!, packagePath)
        val spine = all.first { it.name == "spine" }
        val order = ArrayList<Resource>()
        for (r in spine.elementChildren) if (r.name == "itemref") manifest[r.attribute("idref")]?.let { m -> if (path(m) in entries) order.add(Resource(order.size, path(m), r.attribute("linear")?.lowercase() != "no")) }
        readingOrder = order
        val nav = manifest.values.firstOrNull { "nav" in (it.attribute("properties") ?: "").words() }?.let { path(it) }
        val ncx = (spine.attribute("toc")?.let { manifest[it] } ?: manifest.values.firstOrNull { it.attribute("media-type") == "application/x-dtbncx+xml" })?.let { path(it) }
        toc = (nav?.let { p -> data(p)?.let { nav(it, p) } } ?: emptyList()).ifEmpty { ncx?.let { p -> data(p)?.let { ncx(it, p) } } ?: emptyList() }
    }

    private fun nav(data: ByteArray, path: String): List<TocEntry> {
        val navs = Xml.parseLenient(data).descendants().filter { it.name == "nav" }
        fun list(l: XmlNode): List<TocEntry> = l.elementChildren.filter { it.name == "li" }.flatMap { item ->
            val label = item.elementChildren.firstOrNull { it.name == "a" || it.name == "span" }
            val kids = item.elementChildren.firstOrNull { it.name == "ol" || it.name == "ul" }?.let { list(it) } ?: emptyList()
            val t = label?.textContent?.words()?.joinToString(" ") ?: ""; val h = label?.attribute("href")
            if (t.isEmpty() || h == null && kids.isEmpty()) kids else listOf(TocEntry(t, h?.let { Paths.resolve(it, path) } ?: kids.first().href, h?.let { Paths.fragment(it) }, kids))
        }
        val nav = navs.firstOrNull { "toc" in it.semanticTypes } ?: navs.firstOrNull() ?: return emptyList()
        return nav.first { it.name == "ol" || it.name == "ul" }?.let { list(it) } ?: emptyList()
    }

    private fun ncx(data: ByteArray, path: String): List<TocEntry> {
        fun points(n: XmlNode): List<TocEntry> = n.elementChildren.filter { it.name == "navpoint" }.flatMap { p ->
            val kids = points(p); val t = p.elementChildren.firstOrNull { it.name == "navlabel" }?.textContent?.words()?.joinToString(" ") ?: ""
            val src = p.elementChildren.firstOrNull { it.name == "content" }?.attribute("src")
            if (src == null || t.isEmpty()) kids else listOf(TocEntry(t, Paths.resolve(src, path), Paths.fragment(src), kids))
        }
        return Xml.parseLenient(data).first { it.name == "navmap" }?.let { points(it) } ?: emptyList()
    }

    fun chapter(index: Int): ChapterDom {
        val href = readingOrder[index].href
        val root = Xml.parseLenient(data(href)!!)
        val sheets = ArrayList<Stylesheet>(); var order = 0
        for (n in root.first { it.name == "head" }?.descendants() ?: emptyList()) {
            var base = href
            val text = when {
                n.name == "link" && "stylesheet" in (n.attribute("rel") ?: "").lowercase().words() && n.attribute("href") != null -> { base = Paths.resolve(n.attribute("href")!!, href); data(base)?.let { String(it, Charsets.UTF_8) } }
                n.name == "style" -> n.textContent
                else -> null
            } ?: continue
            val sheet = Stylesheet.parse(text, base, order); order += sheet.rules.size + 1; sheets.add(sheet)
        }
        return ChapterDom(index, href, root, sheets)
    }
}
