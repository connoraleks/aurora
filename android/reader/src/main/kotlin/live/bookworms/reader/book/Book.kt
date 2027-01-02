package live.bookworms.reader.book

import java.io.IOException
import java.security.MessageDigest
import live.bookworms.reader.css.Stylesheet

/** Why a book can't be opened, in the words its reader sees. */
sealed class BookError(message: String) : Exception(message) {
    class NotABook : BookError("This file isn't an EPUB.")
    class MissingParts : BookError("This EPUB is missing parts it needs to open.")
    class Protected : BookError("This book is DRM-protected.")

    /** One chapter can't be read. The rest of the book can. */
    class Chapter(val href: String) : BookError("This chapter couldn't be displayed.")
}

/** One file of the reading order. */
class Resource(val index: Int, val href: String, val mediaType: String, val linear: Boolean)

/** A chapter as it is written, with the stylesheets it uses in their order. */
class ChapterDom(val resource: Resource, val root: XmlNode, val sheets: List<Stylesheet>) {
    val body: XmlNode? get() = root.first { it.name == "body" }
}

/** An opened EPUB. Any thread may ask it things. */
class Book private constructor(private val zip: Zip, private val parts: Package, private val encryption: Encryption, hashKey: () -> String) {
    val metadata: Metadata get() = parts.metadata

    val readingOrder: List<Resource> = ArrayList<Resource>().also { order ->
        for (item in parts.spine) {
            val file = parts.manifest[item.id]?.takeIf { it.href in zip } ?: continue
            order += Resource(order.size, file.href, file.mediaType, item.linear)
        }
    }

    val contents: List<ContentsEntry> = read(parts.nav, Nav::contents).ifEmpty { read(parts.ncx, Nav::ncx) }

    /** What the book says its parts are, EPUB 2's way and then EPUB 3's. */
    val landmarks: List<Landmark> = parts.guide + read(parts.nav, Nav::landmarks)

    /** What places and marks in this book are kept under: its own identifier, or else a sum of its file. */
    val key: String = metadata.identifier ?: hashKey()

    private fun <T> read(path: String?, parse: (ByteArray, String) -> List<T>): List<T> = try {
        if (path == null) emptyList() else parse(zip.words(path), path)
    } catch (_: IOException) {
        emptyList()
    } catch (_: XmlError) {
        emptyList()
    }

    /** A file's bytes, a font's unscrambled. Throws an [IOException] when it isn't there. */
    fun data(href: String): ByteArray {
        val data = zip.data(href)
        val lock = encryption.fonts[Paths.normalize(href)] ?: return data
        return lock.turn(data, lock.key(metadata.identifier ?: return data))
    }

    /** Its first bytes, which say what kind of picture it is and how big. */
    fun start(href: String): ByteArray = zip.start(href)

    /** The first, should one be listed twice. */
    private val indexes = readingOrder.asReversed().associateBy { it.href }
    fun indexOf(href: String): Int? = indexes[Paths.normalize(href)]?.index

    fun chapter(index: Int): ChapterDom {
        val resource = readingOrder[index]
        val root = try {
            Xml.parseLenient(zip.words(resource.href))
        } catch (_: XmlError) {
            throw BookError.Chapter(resource.href)
        } catch (_: ZipError) {
            throw BookError.Chapter(resource.href)
        }
        val sheets = ArrayList<Stylesheet>()
        var order = 0
        for (node in root.first { it.name == "head" }?.descendants().orEmpty()) {
            val (text, base) = when {
                node.name == "style" -> node.textContent to resource.href
                node.name == "link" && "stylesheet" in (node.attribute("rel") ?: "").lowercase().split(' ') -> {
                    val path = Paths.resolve(node.attribute("href") ?: continue, resource.href)
                    (try { String(zip.words(path)) } catch (_: ZipError) { continue }) to path
                }
                else -> continue
            }
            val sheet = Stylesheet.parse(text, base, order)
            order += sheet.rules.size + 1
            sheets += sheet
        }
        return ChapterDom(resource, root, sheets)
    }

    /** The picture on its cover: the one it names, or else the first in its first chapter. */
    fun cover(): ByteArray? {
        fun picture(path: String?) = try { path?.let(zip::data) } catch (_: ZipError) { null }
        picture(parts.cover)?.let { return it }
        parts.manifest["cover"]?.takeIf { it.mediaType.startsWith("image/") }?.let { picture(it.href) }?.let { return it }
        val first = try { if (readingOrder.isEmpty()) return null else chapter(0) } catch (_: BookError) { return null }
        val image = first.root.first { it.name == "img" && it.attribute("src") != null || it.isLinkedImage } ?: return null
        return picture(image.pictureHref?.let { Paths.resolve(it, first.resource.href) })
    }

    companion object {
        fun open(source: ByteSource): Book {
            val zip = try { Zip(source) } catch (_: ZipError) { throw BookError.NotABook() }
            fun part(path: String) = try { zip.words(path) } catch (_: ZipError) { null }
            val container = part("META-INF/container.xml") ?: throw BookError.MissingParts()
            val parts = try {
                val path = Package.path(container) ?: throw BookError.MissingParts()
                Package.parse(part(path) ?: throw BookError.MissingParts(), path)
            } catch (_: XmlError) {
                throw BookError.MissingParts()
            }
            val encryption = try { part("META-INF/encryption.xml")?.let(Encryption::parse) } catch (_: XmlError) { null } ?: Encryption.NONE
            if (encryption.isProtected) throw BookError.Protected()
            return Book(zip, parts, encryption) { sumOf(source) }
        }

        private fun sumOf(source: ByteSource): String {
            val sum = MessageDigest.getInstance("SHA-256")
            sum.update(source.read(0, minOf(source.size, 1L shl 20).toInt()))
            sum.update(source.size.toString().toByteArray())
            return "sha256:" + sum.digest().joinToString("") { "%02x".format(it) }
        }
    }
}

/** An `<image>` inside an SVG, which many covers are. */
internal val XmlNode.isLinkedImage get() = name == "image" && (attribute("xlink:href") ?: attribute("href")) != null
internal val XmlNode.pictureHref get() = attribute("src") ?: attribute("xlink:href") ?: attribute("href")
