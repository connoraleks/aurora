package live.bookworms.reader.book

data class Metadata(val title: String?, val authors: List<String>, val identifier: String?, val language: String?, val publisher: String?)

/** A file the book says it has. [href] is its path in the book. */
class Item(val href: String, val mediaType: String, val properties: Set<String>)

/** One of the reading order. Not [linear]: notes and answers, which nobody pages through. */
class SpineItem(val id: String, val linear: Boolean)

/** A part the book names by what it is: "toc", "copyright-page", "bodymatter". */
data class Landmark(val type: String, val href: String, val fragment: String?)

/** The file every EPUB is described in. */
class Package(
    val metadata: Metadata, val manifest: Map<String, Item>, val spine: List<SpineItem>,
    val nav: String?, val ncx: String?, val cover: String?, val guide: List<Landmark>,
) {
    companion object {
        /** Where the package document is, by META-INF/container.xml. */
        fun path(container: ByteArray): String? {
            val files = Xml.parseLenient(container).descendants().filter { it.name == "rootfile" }
            val file = files.firstOrNull { it.attribute("media-type") == "application/oebps-package+xml" } ?: files.firstOrNull()
            return file?.attribute("full-path")?.takeIf { it.isNotEmpty() }?.let(Paths::normalize)
        }

        fun parse(data: ByteArray, path: String): Package {
            val root = Xml.parseLenient(data)
            val all = root.descendants().filter { it.isElement }
            fun part(name: String) = all.firstOrNull { it.name == name }
            fun clean(node: XmlNode) = node.textContent.collapsed().ifEmpty { null }

            val said = part("metadata")?.descendants()?.filter { it.isElement } ?: emptyList()
            fun first(name: String) = said.firstOrNull { it.name == name }?.let(::clean)
            val identifiers = said.filter { it.name == "identifier" }
            val unique = root.attribute("unique-identifier")
            val metadata = Metadata(
                title = first("title"),
                authors = said.filter { it.name == "creator" }.mapNotNull(::clean),
                identifier = (identifiers.firstOrNull { unique != null && it.id == unique } ?: identifiers.firstOrNull())?.let(::clean),
                language = first("language"),
                publisher = first("publisher"),
            )

            val manifest = LinkedHashMap<String, Item>()
            for (item in all) if (item.name == "item") {
                val id = item.attribute("id") ?: continue
                val href = item.attribute("href") ?: continue
                manifest[id] = Item(Paths.resolve(href, path), item.attribute("media-type") ?: "", (item.attribute("properties") ?: "").words().toSet())
            }

            val spine = part("spine")
            val coverId = said.firstOrNull { it.name == "meta" && it.attribute("name") == "cover" }?.attribute("content")
            return Package(
                metadata, manifest,
                spine = spine?.elementChildren.orEmpty().filter { it.name == "itemref" }
                    .mapNotNull { ref -> ref.attribute("idref")?.let { SpineItem(it, ref.attribute("linear")?.lowercase() != "no") } },
                nav = manifest.values.firstOrNull { "nav" in it.properties }?.href,
                ncx = spine?.attribute("toc")?.let { manifest[it]?.href }
                    ?: manifest.entries.sortedBy { it.key }.firstOrNull { it.value.mediaType == "application/x-dtbncx+xml" }?.value?.href,
                cover = manifest.values.firstOrNull { "cover-image" in it.properties }?.href ?: coverId?.let { manifest[it]?.href },
                guide = part("guide")?.elementChildren.orEmpty().filter { it.name == "reference" }.mapNotNull { ref ->
                    val type = ref.attribute("type")?.trim()?.lowercase()?.ifEmpty { null } ?: return@mapNotNull null
                    ref.attribute("href")?.let { Landmark(type, Paths.resolve(it, path), Paths.fragment(it)) }
                },
            )
        }
    }
}
