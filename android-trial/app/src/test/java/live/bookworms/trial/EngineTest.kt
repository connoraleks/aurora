package live.bookworms.trial
import live.bookworms.trial.engine.*
import org.junit.Assert.*
import org.junit.Test
import java.io.File

/** The iPhone engine's own chapter and position tests, plus a dump of real books to compare with the iPhone engine. */
class EngineTest {
    private fun content(body: String, css: String = ""): ChapterContent {
        val root = Xml.parse("<html xmlns:epub='http://www.idpf.org/2007/ops'><head><title>T</title></head><body>$body</body></html>")
        return ChapterParser.parse(ChapterDom(0, "OEBPS/c.xhtml", root, listOf(Stylesheet.parse(css, "OEBPS/c.xhtml"))))
    }
    private val ChapterContent.texts get() = blocks.map { b -> b.runs.joinToString("") { it.text } }

    @Test fun canonicalTextCountsHiddenText() {
        val c = content("<h1 id='h'>Title</h1>\n  <p>Hello,\n   <b>world</b>!</p><p class='hide'>secret</p><p>A<br/>B<img src='i.png' alt='pic'/></p>", ".hide { display: none }")
        assertEquals("Title Hello, world!secretA\nB\uFFFC", c.canonicalText); assertEquals(3, c.blocks.size); assertEquals("Hello, world!", c.texts[1]); assertEquals(0, c.anchors["h"]); assertEquals("Title", c.title)
    }
    @Test fun blocksRunsAnchorsFootnotes() {
        val c = content("<h2 id='h'>Head</h2><p>See<a epub:type='noteref' href='#n1'>1</a> here</p><aside epub:type='footnote' id='n1'><p>Note text</p></aside><ul><li>One</li><li>Two</li></ul><div style='page-break-before: always'><p>New page</p></div>")
        assertEquals("Head", c.title); assertEquals(listOf(Kind.HEADING, Kind.PARAGRAPH, Kind.LIST_ITEM, Kind.LIST_ITEM, Kind.PARAGRAPH), c.blocks.map { it.kind })
        assertEquals(listOf("See", "1", " here"), c.blocks[1].runs.map { it.text }); assertTrue(c.blocks[1].runs[1].isNoteRef); assertEquals("OEBPS/c.xhtml#n1", c.blocks[1].runs[1].link)
        assertEquals("Note text", c.footnotes["n1"]!![0].runs[0].text); assertTrue(c.blocks[4].breakBefore); assertEquals(0 to 4, c.blocks[0].start to c.blocks[0].length); assertEquals(40.0, c.blocks[2].style.marginLeft, 0.0)
        assertEquals("•", c.blocks[2].marker)
    }
    @Test fun renderedMatchesCanonical() {
        val c = content("<p>  One  <em> two </em> three </p><ol start='3'><li>x</li></ol>")
        for (b in c.blocks) for (r in b.runs) if (!r.isGenerated) assertEquals(c.canonicalText.substring(r.start, r.start + r.length), r.text.replace('\u2028', '\n'))
        assertEquals("One two three", c.texts[0]); assertEquals("3.", c.blocks[1].marker)
    }
    @Test fun endnotesStayAsidesLeave() {
        val c = content("<p>Text<a epub:type='noteref' href='#n1'>1</a></p><aside epub:type='footnote' id='n1'><p>Side</p></aside><ol><li epub:type='endnote' id='e1'><p>End text</p></li></ol>")
        val flow = c.texts.joinToString(""); assertTrue("End text" in flow); assertFalse("Side" in flow); assertNotNull(c.footnotes["n1"]); assertNotNull(c.anchors["e1"])
    }
    @Test fun beforeAndAfter() {
        val c = content("<h1 class='title open close'>48</h1><p>Text</p>", ".open:before { content: \"[ \" } .close::after { content: ' ]' }")
        assertEquals("48Text", c.canonicalText); assertEquals(listOf("[ ", "48", " ]"), c.blocks[0].runs.map { it.text }); assertTrue(c.blocks[0].runs[0].isGenerated); assertEquals(0 to 2, c.blocks[0].start to c.blocks[0].length); assertEquals("48", c.title)
        val node = XmlNode("a", mapOf("title" to "T"))
        assertEquals("\u201CT\u201Cx", StyleResolver.contentText("\"\\201C\" attr(title) open-quote 'x'", node)); assertNull(StyleResolver.contentText("none", node)); assertEquals("", StyleResolver.contentText("counter(chapter)", node))
    }
    @Test fun openerSpacing() {
        val css = ".heading { display: block; margin-bottom: 2em; min-height: 12em; text-align: center } .contents { display: block; padding-top: 3em } .number-block { display: block; min-height: 1.65em } .title { display: block; font-size: 1em; line-height: 1.2; margin: 0 } p { margin: 0 }"
        val c = content("<div class='heading'><div class='contents'><div><div class='number-block'></div><div><h1 class='title'>48</h1></div></div></div></div><p>Body</p>", css)
        assertEquals(2, c.blocks.size); assertEquals(3 * 16 + 1.65 * 16, c.blocks[0].style.marginTop, 0.01); assertEquals((192 - 93.6) + 32, c.blocks[0].style.marginBottom, 0.01); assertEquals(0.0, c.blocks[1].style.marginTop, 0.0)
    }
    @Test fun marginsCollapse() {
        val c = content("<div style='margin-top: 20px; margin-bottom: 30px'><p style='margin: 10px 0'>One</p></div><p style='margin: 5px 0'>Two</p>")
        assertEquals(20.0, c.blocks[0].style.marginTop, 0.0); assertEquals(30.0, c.blocks[0].style.marginBottom, 0.0); assertEquals(5.0, c.blocks[1].style.marginTop, 0.0)
    }
    @Test fun imageWidths() {
        val c = content("<div><span class='block'><span class='size'><img src='rule.svg'/></span></span></div><p><img src='wide.png' style='width: 50%'/></p>", ".block { display: inline-block; width: 11.2em } .size { display: inline-block; width: 28.1% } img { width: 100% }")
        assertEquals(11.2 * 16 * 0.281, c.blocks[0].runs[0].image!!.width!!.value, 0.01); assertEquals(CssLength(50.0, CssLength.Unit.PERCENT), c.blocks[1].runs[0].image!!.width)
    }
    @Test fun percents() {
        val bp = BookProgress(listOf(100, 300, 600))
        assertEquals(25.0, bp.percent(Position(1, 150)), 0.0); assertEquals(100.0, bp.percent(Position(2, 600)), 0.0); assertEquals(99.9, bp.percent(Position(2, 599)), 0.0)
        assertEquals(Position(2, 220), bp.position(62.0)); assertEquals(Position(0, 0), bp.position(0.0)); assertEquals(Position(2, 600), bp.position(100.0))
        val e = BookProgress(listOf(0, 100, 0, 100)); assertEquals(Position(3, 0), e.position(50.0)); assertEquals(Position(1, 20), e.position(10.0))
        assertEquals("""{"href":"OEBPS/text/ch2.xhtml","index":1,"offset":42,"v":2}""", Position(1, 42, "OEBPS/text/ch2.xhtml").encode())
    }
    /** One line per block and per chapter, the same text the Swift side writes. */
    @Test fun dumpBooks() {
        val out = File(System.getenv("DUMP_TO") ?: return)
        for (name in listOf("alice", "moby-dick")) {
            val t0 = System.nanoTime(); val book = Epub(File("src/main/assets/$name.epub")); val sb = StringBuilder()
            for (r in book.readingOrder) {
                val dom = book.chapter(r.index); val c = ChapterParser.parse(dom)
                assertEquals(c.canonicalText.length, ChapterParser.canonicalLength(dom))
                File(out, "$name-${r.index}.kotlin.txt").writeText(c.canonicalText)
                sb.append("chapter ${r.index} ${r.href} ${c.canonicalText.length} ${c.title}\n")
                for (a in c.anchors.toSortedMap()) sb.append("  #${a.key} ${a.value}\n")
                for (b in c.blocks) sb.append("  ${b.kind.name.lowercase()} ${b.start}+${b.length} break=${b.breakBefore} top=${"%.2f".format(b.style.marginTop)} bottom=${"%.2f".format(b.style.marginBottom)} left=${"%.2f".format(b.style.marginLeft)} size=${"%.2f".format(b.runs.firstOrNull()?.style?.fontSize ?: 0.0)} runs=${b.runs.size}\n")
            }
            File(out, "$name.kotlin.summary").writeText(sb.toString()); println("$name ${(System.nanoTime() - t0) / 1_000_000} ms")
        }
    }
}
