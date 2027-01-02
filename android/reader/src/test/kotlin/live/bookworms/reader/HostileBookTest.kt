package live.bookworms.reader

import java.io.File
import live.bookworms.reader.book.Book
import live.bookworms.reader.book.BookError
import live.bookworms.reader.book.Xml
import live.bookworms.reader.css.Selector
import live.bookworms.reader.css.StyleResolver
import live.bookworms.reader.css.Stylesheet
import live.bookworms.reader.page.BookPictures
import live.bookworms.reader.page.ChapterPages
import live.bookworms.reader.page.Fonts
import live.bookworms.reader.page.Sfnt
import live.bookworms.reader.page.TextStyle
import live.bookworms.reader.page.Typesetter
import live.bookworms.reader.text.ChapterParser
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertThrows
import org.junit.Assert.assertTrue
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner

/** Files made to break a reader, or broken on their way. None may take the app, or the rest of its book, with it. */
@RunWith(RobolectricTestRunner::class)
class HostileBookTest {
    /** Chapters are read on threads with a megabyte to stand on. */
    private fun <T> onASmallThread(work: () -> T): T {
        var result: Result<T>? = null
        Thread(null, { result = runCatching(work) }, "small", 1L shl 20).apply { start(); join() }
        return result!!.getOrThrow()
    }

    private fun page(body: String, css: String = "") = "<html><head><style>$css</style></head><body>$body</body></html>"

    private fun lay(book: Book, index: Int): ChapterPages {
        val dom = book.chapter(index)
        val fonts = Fonts(book).apply { register(dom.sheets.flatMap { it.fontFaces }) }
        val content = ChapterParser.parse(dom, StyleResolver(dom.sheets))
        return ChapterPages.lay(content, Typesetter(TextStyle(), 1f, fonts, BookPictures(book)), 320.0, 560.0)
    }

    @Test fun markupAsDeepAsIsAllowed() {
        val made = FixtureBook.minimal(
            "OEBPS/a.xhtml" to page("<div>".repeat(250) + "<p>deep</p>" + "</div>".repeat(250)),
            "OEBPS/b.xhtml" to page("<div>".repeat(900) + "<p>deeper</p>" + "</div>".repeat(900)),
        )
        assertEquals("deep", onASmallThread { lay(made.open(), 0).text(0) })
        assertThrows(BookError.Chapter::class.java) { onASmallThread { made.open().chapter(1) } }
    }

    @Test fun stylesInsideStyles() {
        val rules = onASmallThread { Stylesheet.parse("@media all{".repeat(20_000) + "p{color:red}" + "}".repeat(20_000) + "h1{color:red}", "a.css").rules }
        assertEquals(1, rules.size)
        assertEquals(2, Stylesheet.parse("@media all{@supports (x:y){p{color:red}}}h1{color:red}", "a.css").rules.size)
        assertNull(onASmallThread { Selector.parse("p" + ":not(".repeat(20_000) + "a" + ")".repeat(20_000)) })
        assertNotNull(Selector.parse("p:not(:not(a))"))
    }

    @Test fun aFileThatFillsTheMemory() {
        val made = FixtureBook.minimal("OEBPS/a.xhtml" to page("<p>${" ".repeat(20 shl 20)}x</p>"), "OEBPS/b.xhtml" to page("<p>fine</p>"))
        assertThrows(BookError.Chapter::class.java) { made.open().chapter(0) }
        assertEquals("fine", lay(made.open(), 1).text(0))
        made.files["OEBPS/p.png"] = ByteArray(40 shl 20)
        assertThrows(java.io.IOException::class.java) { made.open().data("OEBPS/p.png") }
        made.files["OEBPS/content.opf"] = made.files["OEBPS/content.opf"]!! + ByteArray(20 shl 20) { ' '.code.toByte() }
        assertThrows(BookError.MissingParts::class.java) { made.open() }
    }

    @Test fun aFontCutOffInItsList() {
        val web = File("../../src/assets/fonts/CourierPrime-Bold.woff").readBytes()
        for (length in listOf(20, 44, 60, 100)) assertNull("$length", Sfnt.plain(web.copyOf(length)))
        val made = FixtureBook.minimal(
            "OEBPS/a.xhtml" to page("<p>words</p>", "@font-face { font-family: F; src: url(f.woff) } p { font-family: F }"), extra = mapOf("OEBPS/f.woff" to web.copyOf(60)),
        )
        assertEquals("words", lay(made.open(), 0).text(0))
    }

    @Test fun numbersBeyondSense() {
        val nines = "9".repeat(400)
        val made = FixtureBook.minimal(
            "OEBPS/a.xhtml" to page(
                "<p>a<sub style='font-size:${nines}px'>b</sub></p><p style='margin:${nines}px;line-height:$nines;text-indent:-${nines}em'>c</p><img src='w.svg' alt='w'/>" +
                    "<div style='font-size:9999em'>".repeat(100) + "<p style='font-size:-1em'>d</p><p style='letter-spacing:${nines}em'>e</p>" + "</div>".repeat(100) + "<p>end</p>",
            ),
            extra = mapOf("OEBPS/w.svg" to "<svg xmlns='http://www.w3.org/2000/svg' width='$nines' height='$nines'><rect width='5' height='5'/></svg>".toByteArray()),
        )
        val pages = lay(made.open(), 0)
        assertTrue((0 until pages.count).any { pages.text(it).endsWith("end") })
    }

    /** Its text was searched to the end of the chapter once for every piece of it. */
    @Test(timeout = 20_000) fun aLongChapterIsReadInOneGo() {
        val root = Xml.parse("<body>" + "<p>Some words <i>leaning</i> and more.</p>".repeat(80_000) + "</body>")
        assertEquals(80_000, root.children.size)
    }

    @Test(timeout = 20_000) fun whoStandsBesideWhomAmongMany() {
        val root = Xml.parse("<body>" + "<p/>".repeat(1500) + "</body>")
        assertEquals(false, Selector.parse("a ~ p ~ p ~ p ~ p ~ p")!!.matches(root.children.last()))
        assertEquals(true, Selector.parse("p ~ p ~ p ~ p")!!.matches(root.children.last()))
    }
}
