package live.bookworms.reader.book

/** A line of the book's contents. [href] is a path in the book. */
data class ContentsEntry(val title: String, val href: String, val fragment: String?, val children: List<ContentsEntry>)

/** The files a book's contents are in. */
object Nav {
    /** EPUB 3's: the list in `<nav epub:type="toc">`, else in the first `<nav>`. */
    fun contents(data: ByteArray, path: String): List<ContentsEntry> {
        val navs = Xml.parseLenient(data).descendants().filter { it.name == "nav" }
        val nav = navs.firstOrNull { "toc" in it.semanticTypes } ?: navs.firstOrNull()
        return nav?.first { it.isList }?.let { entries(it, path) } ?: emptyList()
    }

    /** What EPUB 3 names, one for each thing a link says it is. */
    fun landmarks(data: ByteArray, path: String): List<Landmark> {
        val nav = Xml.parseLenient(data).descendants().firstOrNull { it.name == "nav" && "landmarks" in it.semanticTypes } ?: return emptyList()
        return nav.descendants().filter { it.name == "a" }.flatMap { link ->
            val href = link.attribute("href") ?: return@flatMap emptyList()
            link.semanticTypes.sorted().map { Landmark(it, Paths.resolve(href, path), Paths.fragment(href)) }
        }
    }

    private val XmlNode.isList get() = name == "ol" || name == "ul"

    private fun entries(list: XmlNode, path: String): List<ContentsEntry> = list.elementChildren.filter { it.name == "li" }.flatMap { item ->
        val label = item.elementChildren.firstOrNull { it.name == "a" || it.name == "span" }
        val children = item.elementChildren.firstOrNull { it.isList }?.let { entries(it, path) } ?: emptyList()
        val title = label?.textContent?.collapsed() ?: ""
        val href = label?.attribute("href")
        if (title.isEmpty() || href == null && children.isEmpty()) children
        else listOf(ContentsEntry(title, href?.let { Paths.resolve(it, path) } ?: children.first().href, href?.let(Paths::fragment), children))
    }

    /** EPUB 2's toc.ncx. */
    fun ncx(data: ByteArray, path: String): List<ContentsEntry> =
        Xml.parseLenient(data).first { it.name == "navmap" }?.let { points(it, path) } ?: emptyList()

    private fun points(node: XmlNode, path: String): List<ContentsEntry> = node.elementChildren.filter { it.name == "navpoint" }.flatMap { point ->
        val children = points(point, path)
        val label = point.elementChildren.firstOrNull { it.name == "navlabel" }
        val title = (label?.first { it.name == "text" } ?: label)?.textContent?.collapsed() ?: ""
        val href = point.elementChildren.firstOrNull { it.name == "content" }?.attribute("src")
        if (href == null || title.isEmpty()) children else listOf(ContentsEntry(title, Paths.resolve(href, path), Paths.fragment(href), children))
    }
}
