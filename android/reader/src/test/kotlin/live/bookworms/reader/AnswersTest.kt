package live.bookworms.reader

import java.io.File
import java.security.MessageDigest
import java.util.Locale
import kotlinx.serialization.Serializable
import kotlinx.serialization.json.Json
import live.bookworms.reader.book.Book
import live.bookworms.reader.book.ChapterDom
import live.bookworms.reader.book.ContentsEntry
import live.bookworms.reader.book.FileBytes
import live.bookworms.reader.book.Resource
import live.bookworms.reader.book.Xml
import live.bookworms.reader.book.XmlError
import live.bookworms.reader.css.ComputedStyle
import live.bookworms.reader.css.Length
import live.bookworms.reader.css.Rgba
import live.bookworms.reader.css.Stylesheet
import live.bookworms.reader.text.Block
import live.bookworms.reader.text.BlockKind
import live.bookworms.reader.text.ChapterParser
import live.bookworms.reader.text.Stretch
import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Test

/**
 * This engine against the iPhone's: what it makes of small chapters and two free books must be, line by
 * line, what ReaderKit's AnswersTest wrote down. So a place in a book means the same words on both phones.
 */
class AnswersTest {
    private val folder = File(System.getProperty("reader.answers"))

    @Serializable private class SmallChapter(val name: String, val css: String = "", val body: String = "", val html: String? = null)

    @Test fun smallChapters() {
        val answers = Answers()
        for (chapter in Json.decodeFromString<List<SmallChapter>>(folder.resolve("chapters.json").readText())) {
            answers.lines += "# ${chapter.name}"
            val html = chapter.html ?: "<html xmlns:epub='http://www.idpf.org/2007/ops'><head><title>T</title></head><body>${chapter.body}</body></html>"
            val root = try {
                Xml.parseLenient(html.toByteArray())
            } catch (_: XmlError) {
                answers.lines += "unreadable"
                continue
            }
            val page = Resource(0, "OEBPS/c.xhtml", "application/xhtml+xml", true)
            answers.chapter(ChapterDom(page, root, listOf(Stylesheet.parse(chapter.css, page.href))), showsText = true)
        }
        check(answers, "chapters")
    }

    @Test fun alice() = book("alice")
    @Test fun mobyDick() = book("moby-dick")

    private fun book(name: String) = FileBytes(File(System.getProperty("reader.books"), "$name.epub")).use { file ->
        val book = Book.open(file)
        val answers = Answers()
        answers.book(book)
        for (resource in book.readingOrder) answers.chapter(book.chapter(resource.index), showsText = false)
        check(answers, name)
    }

    private fun check(answers: Answers, name: String) {
        val stored = folder.resolve("$name.txt").readLines().filter { !it.startsWith(" para ") }
        val wrong = ArrayList<String>()
        var chapter = ""
        for (i in 0 until maxOf(stored.size, answers.lines.size)) {
            val expected = stored.getOrElse(i) { "(nothing)" }
            val found = answers.lines.getOrElse(i) { "(nothing)" }
            if (expected.startsWith("#") || expected.startsWith("chapter")) chapter = expected.take(60)
            if (expected != found) wrong += "line ${i + 1}, $chapter\n  iPhone:  ${expected.take(400)}\n  Android: ${found.take(400)}"
        }
        assertTrue("$name: ${wrong.size} lines differ\n" + wrong.take(20).joinToString("\n"), wrong.isEmpty())
    }
}

/** Writes an engine's answers as lines, as ReaderKit's AnswersTest does. */
private class Answers {
    val lines = ArrayList<String>()
    private val styles = HashMap<ComputedStyle, Int>()

    fun book(book: Book) {
        val m = book.metadata
        lines += "book ${shown(book.key)}|${shown(m.title ?: "-")}|${m.authors.joinToString(";") { shown(it) }}|${m.language ?: "-"}|${book.cover()?.size ?: "-"}"
        for (mark in book.landmarks) lines += "mark ${mark.type} ${place(mark.href, mark.fragment)}"
        fun contents(entries: List<ContentsEntry>, depth: Int) {
            for (entry in entries) {
                lines += "toc $depth ${place(entry.href, entry.fragment)} ${shown(entry.title)}"
                contents(entry.children, depth + 1)
            }
        }
        contents(book.contents, 0)
    }

    fun chapter(dom: ChapterDom, showsText: Boolean) {
        val c = ChapterParser.parse(dom)
        assertEquals(dom.resource.href, ChapterParser.canonicalLength(dom), c.canonicalText.length)
        val sum = MessageDigest.getInstance("SHA-256").digest(c.canonicalText.toByteArray()).joinToString("") { "%02x".format(it) }.take(16)
        lines += "chapter ${c.index} ${c.href} linear=${if (dom.resource.linear) 1 else 0} length=${c.canonicalText.length} sha=$sum title=${shown(c.title ?: "-")}"
        if (showsText) lines += " text \"${shown(c.canonicalText)}\""
        for ((id, offset) in c.anchors.entries.sortedWith(compareBy({ it.value }, { it.key }))) lines += " at ${shown(id)} $offset"
        write(c.blocks, showsText)
        for (id in c.footnotes.keys.sorted()) {
            lines += " foot ${shown(id)}"
            write(c.footnotes.getValue(id), showsText)
        }
    }

    private fun write(blocks: List<Block>, showsText: Boolean) {
        for (block in blocks) {
            val style = number(block.style)
            lines += " ${kind(block.kind)} ${range(block.at)} s$style" + (block.id?.let { " id=${shown(it)}" } ?: "") +
                (if (block.breakBefore) " break" else "") + (if (block.breakAfter) " end" else "")
            val only = block.runs.singleOrNull()
            if (!showsText && only != null && only.at == block.at && !only.isGenerated && only.link == null && !only.isNoteRef && only.image == null && only.style == block.style) continue
            for (run in block.runs) {
                val runStyle = number(run.style)
                lines += "  run ${range(run.at)} s$runStyle" + (if (showsText || run.isGenerated) " \"${shown(run.text)}\"" else "") +
                    (run.link?.let { " link=${shown(it)}" } ?: "") + (if (run.isNoteRef) " note" else "") +
                    (run.image?.let { " image=${shown(it.href)},${length(it.width)},${length(it.height)},${shown(it.alt ?: "-")}" } ?: "")
            }
        }
    }

    private fun number(s: ComputedStyle): Int = styles[s] ?: styles.size.also { n ->
        styles[s] = n
        fun yes(value: Boolean) = if (value) 1 else 0
        lines += listOf(
            " style $n", s.fontFamilies.joinToString(","), "size=${text(s.fontSize)}", "weight=${s.fontWeight}", "italic=${yes(s.italic)}", "caps=${yes(s.smallCaps)}",
            "line=${s.lineHeight?.let(::text) ?: "-"}", "align=${swift(s.textAlign)}", "indent=${text(s.textIndent)}",
            "margin=${listOf(s.marginTop, s.marginRight, s.marginBottom, s.marginLeft).joinToString(",", transform = ::text)}",
            "padding=${listOf(s.paddingTop, s.paddingRight, s.paddingBottom, s.paddingLeft).joinToString(",", transform = ::text)}",
            "min=${text(s.minHeight)}", "letter=${text(s.letterSpacing)}", "case=${swift(s.letterCase)}", "under=${yes(s.underline)}", "strike=${yes(s.strikethrough)}",
            "color=${color(s.color)}", "back=${color(s.backgroundColor)}", "display=${swift(s.display)}", "list=${swift(s.listStyle)}",
            "break=${yes(s.breakBefore)}${yes(s.breakAfter)}", "vertical=${swift(s.vertical)}", "width=${length(s.width)}", "height=${length(s.height)}",
            "pre=${yes(s.preservesWhitespace)}",
        ).joinToString(" ")
    }

    /** `LIST_ITEM` as the iPhone names it: `listItem`. */
    private fun swift(value: Enum<*>) = value.name.lowercase().split("_").reduce { all, next -> all + next.replaceFirstChar { it.uppercase() } }

    private fun kind(kind: BlockKind) = when (kind) {
        BlockKind.Paragraph -> "paragraph"
        is BlockKind.Heading -> "heading${kind.level}"
        is BlockKind.ListItem -> "item(${kind.marker})"
        BlockKind.Image -> "image"
        BlockKind.Rule -> "rule"
        BlockKind.Preformatted -> "pre"
        BlockKind.TableRow -> "row"
    }

    private fun place(href: String, fragment: String?) = shown(href) + (fragment?.let { "#" + shown(it) } ?: "")
    private fun range(at: Stretch) = "${at.start}+${at.length}"
    private fun length(length: Length?) = if (length == null) "-" else text(length.value) + length.unit.sign
    private fun color(color: Rgba?) = color?.let { listOf(it.r, it.g, it.b, it.a).joinToString(",", transform = ::text) } ?: "-"

    /** What can't be seen, and everything that isn't ASCII, by its number. */
    private fun shown(text: String) = buildString {
        for (c in text) when (c) {
            '\\' -> append("\\\\")
            '\n' -> append("\\n")
            in ' '..'~' -> append(c)
            else -> append("\\u%04x".format(c.code))
        }
    }

    companion object {
        fun text(value: Double): String = "%.3f".format(Locale.ROOT, value).trimEnd('0').trimEnd('.').let { if (it == "-0") "0" else it }
    }
}
