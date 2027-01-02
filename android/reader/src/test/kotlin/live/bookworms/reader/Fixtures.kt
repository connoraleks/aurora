package live.bookworms.reader

import java.io.ByteArrayOutputStream
import java.util.zip.CRC32
import java.util.zip.ZipEntry
import java.util.zip.ZipOutputStream
import live.bookworms.reader.book.Book
import live.bookworms.reader.book.MemoryBytes

/** Small EPUBs, made in memory. */
class FixtureBook(val files: MutableMap<String, ByteArray>) {
    fun bytes(): ByteArray = zip(listOf("mimetype" to "application/epub+zip".toByteArray()) + files.toSortedMap().toList(), stored = setOf("mimetype"))
    fun open(): Book = Book.open(MemoryBytes(bytes()))
    fun change(path: String, from: String, to: String) { files[path] = String(files[path]!!).replace(from, to).toByteArray() }

    companion object {
        /** These chapters (paths under OEBPS/) in order, listed as "Chapter 1", "Chapter 2". */
        fun minimal(vararg chapters: Pair<String, String>, extra: Map<String, ByteArray> = emptyMap()): FixtureBook {
            fun near(path: String) = path.removePrefix("OEBPS/")
            val ids = chapters.indices.map { "c${it + 1}" }
            val manifest = ids.zip(chapters).joinToString("") { (id, c) -> """<item id="$id" href="${near(c.first)}" media-type="application/xhtml+xml"/>""" }
            val files = mutableMapOf(
                "META-INF/container.xml" to """<?xml version="1.0"?>
                    <container version="1.0" xmlns="urn:oasis:names:tc:opendocument:xmlns:container">
                    <rootfiles><rootfile full-path="OEBPS/content.opf" media-type="application/oebps-package+xml"/></rootfiles></container>""",
                "OEBPS/content.opf" to """<?xml version="1.0" encoding="UTF-8"?>
                    <package xmlns="http://www.idpf.org/2007/opf" version="3.0" unique-identifier="pub-id">
                    <metadata xmlns:dc="http://purl.org/dc/elements/1.1/"><dc:title>Fixture</dc:title><dc:creator>Test Author</dc:creator>
                    <dc:identifier id="pub-id">urn:uuid:fixture-1</dc:identifier><dc:language>en</dc:language></metadata>
                    <manifest><item id="nav" href="nav.xhtml" media-type="application/xhtml+xml" properties="nav"/>$manifest</manifest>
                    <spine>${ids.joinToString("") { """<itemref idref="$it"/>""" }}</spine></package>""",
                "OEBPS/nav.xhtml" to """<?xml version="1.0" encoding="UTF-8"?>
                    <html xmlns="http://www.w3.org/1999/xhtml" xmlns:epub="http://www.idpf.org/2007/ops"><head><title>Contents</title></head><body><nav epub:type="toc"><ol>${
                    chapters.withIndex().joinToString("") { (i, c) -> """<li><a href="${near(c.first)}">Chapter ${i + 1}</a></li>""" }
                }</ol></nav></body></html>""",
            ).mapValuesTo(LinkedHashMap()) { it.value.toByteArray() }
            for ((path, html) in chapters) files[path] = html.toByteArray()
            files += extra
            return FixtureBook(files)
        }
    }
}

fun zip(entries: List<Pair<String, ByteArray>>, stored: Set<String> = emptySet()): ByteArray {
    val out = ByteArrayOutputStream()
    ZipOutputStream(out).use { zip ->
        for ((path, data) in entries) {
            val entry = ZipEntry(path)
            if (path in stored) {
                entry.method = ZipEntry.STORED
                entry.size = data.size.toLong()
                entry.crc = CRC32().apply { update(data) }.value
            }
            zip.putNextEntry(entry)
            zip.write(data)
            zip.closeEntry()
        }
    }
    return out.toByteArray()
}
