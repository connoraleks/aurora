package live.bookworms.reader

import java.io.File
import java.util.Locale
import live.bookworms.reader.book.Book
import live.bookworms.reader.book.FileBytes
import live.bookworms.reader.page.BookPictures
import live.bookworms.reader.page.ChapterPages
import live.bookworms.reader.page.Fonts
import live.bookworms.reader.page.TextStyle
import live.bookworms.reader.page.Typesetter
import live.bookworms.reader.text.ChapterParser
import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner

/** Two whole books on a phone, a narrow one and half an open fold, from the smallest text to the largest. */
@RunWith(RobolectricTestRunner::class)
class EveryPageTest {
    private val columns = listOf(341 to 811, 300 to 720, 348 to 760)

    @Test fun alice() = every("alice", columns, listOf(0.7, 1.0, 2.5))
    @Test fun mobyDick() = every("moby-dick", columns.take(1), listOf(1.0, 2.5))

    private fun every(name: String, columns: List<Pair<Int, Int>>, scales: List<Double>) = FileBytes(File(System.getProperty("reader.books"), "$name.epub")).use { file ->
        val book = Book.open(file)
        val fonts = Fonts(book)
        val pictures = BookPictures(book)
        for (resource in book.readingOrder) {
            val dom = book.chapter(resource.index)
            fonts.register(dom.sheets.flatMap { it.fontFaces })
            val content = ChapterParser.parse(dom)
            for (mode in TextStyle.Mode.entries) for (scale in scales) for ((width, height) in columns) {
                val typesetter = Typesetter(TextStyle(mode, sizeScale = scale, justified = true), 1f, fonts, pictures, Locale.ENGLISH)
                val pages = ChapterPages.lay(content, typesetter, width.toDouble(), height.toDouble())
                val where = "$name ${resource.href} $mode at $scale in $width x $height"
                var next = 0
                for (page in 0 until pages.count) {
                    val range = pages.range(page)
                    assertEquals(where, next, range.first)
                    assertTrue("$where: page $page of ${pages.count} ends at ${pages.bottom(page)}", pages.bottom(page) <= height)
                    if (pages.count > 1) assertTrue("$where: page $page is empty", pages.bottom(page) > 0)
                    // A line of stars isn't the book's, so a page with nothing else has no place of its own.
                    val stars = pages.text(page).let { text -> text.isNotEmpty() && text.all { it in "*\u2003 \n" } }
                    assertEquals("$where: page $page, ${pages.text(page).take(40)}", if (stars) page + 1 else page, pages.pageAt(pages.canonicalStart(page)))
                    next = range.last + 1
                }
            }
        }
    }
}
