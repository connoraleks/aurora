package live.bookworms.reader

import android.graphics.Bitmap
import android.graphics.Canvas
import android.graphics.Color
import live.bookworms.reader.page.ChapterPages
import live.bookworms.reader.page.PageTheme
import live.bookworms.reader.page.Pictures
import live.bookworms.reader.page.TextStyle
import live.bookworms.reader.text.ChapterContent
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner

@RunWith(RobolectricTestRunner::class)
class ChapterPagesTest {
    private fun lay(content: ChapterContent, style: TextStyle = TextStyle(), pictures: Pictures? = null, height: Double = 560.0) =
        ChapterPages.lay(content, typesetter(style, pictures), 320.0, height)

    private fun many(count: Int) = (1..count).joinToString("") { "<p>Paragraph $it ${"lorem ipsum dolor ".repeat(12)}</p>" }

    /** Every character is on one page, and no page is empty or runs past its foot. */
    private fun assertWhole(pages: ChapterPages, height: Int) {
        var next = 0
        for (page in 0 until pages.count) {
            val range = pages.range(page)
            assertEquals(next, range.first)
            assertTrue("page $page is empty", !range.isEmpty() && pages.bottom(page) > 0)
            assertTrue("page $page ends at ${pages.bottom(page)} of $height", pages.bottom(page) <= height)
            next = range.last + 1
        }
    }

    private fun drawn(pages: ChapterPages, page: Int, theme: PageTheme = PageTheme.PAPER, height: Int = 560): Bitmap =
        Bitmap.createBitmap(320, height + 100, Bitmap.Config.ARGB_8888).also { pages.draw(Canvas(it), page, theme) }

    /** The rows something is drawn in. */
    private fun rows(picture: Bitmap) = (0 until picture.height).filter { y -> (0 until picture.width).any { picture.getPixel(it, y) != 0 } }

    @Test fun pagesHaveAllTheWordsOnce() {
        val content = chapter(many(40))
        val pages = lay(content)
        assertTrue(pages.count > 5)
        assertWhole(pages, 560)
        val said = (0 until pages.count).joinToString(" ") { pages.text(it) }.split(Regex("\\s+"))
        assertEquals(content.blocks.joinToString(" ") { it.runs.joinToString("") { run -> run.text } }.split(Regex("\\s+")), said)
        for (page in 0 until pages.count) assertEquals(page, pages.pageAt(pages.canonicalStart(page)))
        assertEquals(pages.count - 1, pages.pageAt(content.canonicalText.length))
    }

    @Test fun aBreakStartsAPageAndLeavesNoEmptyOne() {
        val pages = lay(chapter("<h1 style='page-break-before:always'>One</h1><p>a</p><h1 style='page-break-before:always'>Two</h1><p>b</p>"))
        assertEquals(listOf("One\na", "Two\nb"), (0 until pages.count).map(pages::text))
    }

    @Test fun aCoverIsOnePage() {
        val pages = lay(chapter("<div><img src='cover.jpg' alt='A whale'/></div>"), pictures = RedPictures(1200f, 1800f))
        assertEquals(1, pages.count)
        assertEquals(0..0, pages.range(0))
        assertEquals("A whale", pages.text(0))
        assertEquals(Color.RED, drawn(pages, 0).getPixel(160, 200))
    }

    @Test fun aPlaceIsKeptInLargerText() {
        val content = chapter(many(20))
        val (small, large) = lay(content) to lay(content, TextStyle(sizeScale = 1.6))
        val place = small.canonicalStart(2)
        val page = large.pageAt(place)
        assertTrue(page > 2)
        assertTrue(large.canonicalStart(page) <= place && place < large.canonicalStart(page + 1))
    }

    @Test fun nothingToShowIsOneEmptyPage() {
        for (body in listOf("", "<p style='display: none'>hidden</p>", "<div><img src='gone.png'/></div>")) {
            val pages = lay(chapter(body))
            assertEquals(body, 1, pages.count)
            assertTrue(body, pages.range(0).isEmpty())
            assertEquals(0, pages.pageAt(0))
            assertEquals("", pages.text(0))
            assertEquals(emptyList<Int>(), rows(drawn(pages, 0)))
        }
        val notice = lay(ChapterContent.notice("This chapter couldn't be displayed.", 3, "x"))
        assertEquals("This chapter couldn't be displayed.", notice.text(0))
        assertEquals(0, notice.canonicalStart(0))
    }

    /** The room under a paragraph isn't text: it never sends the paragraph's last line to the next page. */
    @Test fun aLineThatFitsStays() {
        val content = chapter(many(8), "p { margin: 1em 0 }")
        for (height in 300..360 step 4) {
            val pages = lay(content, height = height.toDouble())
            assertWhole(pages, height)
            for (page in 0 until pages.count - 1) assertTrue("$height: page $page", pages.bottom(page) + 22 + 16 > height)
        }
    }

    @Test fun roomBetweenParagraphs() {
        val css = "p { margin: 20px 0 }"
        assertEquals(20 + 22, lay(chapter("<p>One</p><p>Two</p>", css)).bottom(0) - lay(chapter("<p>One</p>", css)).bottom(0))
    }

    @Test fun aHeadingStaysWithWhatItOpens() {
        val content = chapter("<p>One</p><h2>Two</h2><p>Three</p>", "p { margin: 0 } h2 { margin: 0 0 20px }")
        val whole = lay(content).bottom(0)
        assertEquals(1, lay(content, height = whole.toDouble()).count)
        assertEquals("Two\nThree", lay(content, height = whole - 1.0).text(1))
        // Nor is it taken apart.
        val long = chapter("<p>One</p><h2>${"Two ".repeat(30)}</h2><p>Three</p>")
        assertEquals("One", lay(long, height = lay(long).bottom(0) - 30.0).text(0))
    }

    @Test fun headingsInARowShareTheirPages() {
        val contents = (1..60).joinToString("") { "<h3>Part $it</h3>" }
        val pages = lay(chapter(contents))
        assertWhole(pages, 560)
        val rows = (0 until pages.count - 1).map { pages.text(it).lines().size }
        assertTrue("$rows", pages.count <= 8 && rows.count { it < 5 } <= 1)
        // A few of them still go along with the words they open.
        val together = lay(chapter("<p>${"a<br/>".repeat(20)}b</p><h2>Book</h2><h3>Part</h3><h4>Chapter</h4><p>Words</p>"))
        assertEquals("Book\nPart\nChapter\nWords", together.text(1))
    }

    @Test fun aTitleStaysWholeAboveATallPicture() {
        val title = "A rather long title that takes two lines"
        val pages = lay(chapter("<h1>$title</h1><p><img src='a.jpg' alt='A view'/></p>"), TextStyle(sizeScale = 1.6), RedPictures(300f, 460f))
        assertEquals(listOf(title, "A view"), (0 until pages.count).map(pages::text))
    }

    @Test fun aHeadingBeforeAPageOfItsOwnStays() {
        val body = "<p>a</p><div style='height:500px'></div><h3>Last</h3><h3 style='page-break-before:always'>Next</h3><h3>And</h3><p>b</p>"
        assertEquals(listOf("a\nLast", "Next\nAnd\nb"), lay(chapter(body)).let { p -> (0 until p.count).map(p::text) })
    }

    @Test fun theLastLineBreakOfAListingIsNoLine() {
        val (with, without) = lay(chapter("<pre>a\nb\n</pre><p>c</p>")) to lay(chapter("<pre>a\nb</pre><p>c</p>"))
        assertEquals(without.bottom(0), with.bottom(0))
    }

    @Test fun deepQuotesStayOnThePage() {
        val pages = lay(chapter("<blockquote>".repeat(12) + "<p>${"far in ".repeat(20)}</p>" + "</blockquote>".repeat(12)))
        val picture = drawn(pages, 0)
        assertTrue((0 until 320).any { x -> (0 until 560).any { picture.getPixel(x, it) != 0 } })
        assertTrue(pages.bottom(0) < 560)
    }

    @Test fun aPictureWithItsCaptionFitsInLooseText() {
        val content = chapter("<p>Before</p><p><img src='map.png'/><br/>Caption</p><p>After the figure.</p>")
        val pages = lay(content, TextStyle(TextStyle.Mode.OWN, lineHeight = 1.7), RedPictures(2000f, 3000f))
        assertWhole(pages, 560)
    }

    @Test fun aLineHigherThanThePageDoesntStopTheChapter() {
        val pages = lay(chapter("<p><span style='font-size: 900px'>H</span></p><p>The rest of the chapter.</p>"))
        assertEquals(listOf("H", "The rest of the chapter."), (0 until pages.count).map(pages::text))
        assertTrue(rows(drawn(pages, 0)).last() < 560) // and isn't drawn over what is under the page
    }

    @Test fun oneParagraphOverManyPages() {
        val pages = lay(chapter("<p>${"lorem ipsum dolor ".repeat(600)}</p>"))
        assertTrue(pages.count > 10)
        assertWhole(pages, 560)
        // A page shows its own lines and nothing of those before and after.
        val rows = rows(drawn(pages, 3))
        assertTrue("${rows.first()} to ${rows.last()}", rows.first() >= 0 && rows.last() < pages.bottom(3))
    }

    @Test fun aChaptersOpeningRoomIsKept() {
        val css = ".heading { display: block; margin-bottom: 2em; min-height: 12em; text-align: center } .contents { display: block; padding-top: 3em } " +
            ".number-block { display: block; min-height: 1.65em } .title { display: block; font-size: 1em; line-height: 1.2; margin: 0 } p { margin: 0 }"
        val opener = "<div class='heading'><div class='contents'><div><div class='number-block'></div><div><h1 class='title'>48</h1></div></div></div></div>"
        val pages = lay(chapter("$opener<p>Body</p>", css))
        assertEquals(1, pages.count)
        assertTrue(rows(drawn(pages, 0)).first() > 74)
        assertTrue(pages.bottom(0) > 74 + 19 + 90)
        val two = lay(chapter("<p>One</p><h2 style='page-break-before: always; margin-top: 60px'>Two</h2>", "p { margin: 0 }"))
        assertTrue(rows(drawn(two, 0)).first() < 15)
        assertTrue(rows(drawn(two, 1)).first() > 60)
    }

    @Test fun roomAboveGivesWayToAPictureThatNeedsIt() {
        val pages = lay(chapter("<div style='margin-top: 2000px'><img src='a.png' style='width: 300px; height: 400px'/></div><p>x</p>"), pictures = RedPictures(30f, 30f))
        assertWhole(pages, 560)
    }

    @Test fun otherColorsNeedNoNewLayout() {
        val pages = lay(chapter("<p>Words <a href='b.xhtml'>link</a></p>"))
        fun colors(theme: PageTheme) = drawn(pages, 0, theme).let { p -> (0 until 40).flatMap { y -> (0 until 320).map { p.getPixel(it, y) } }.toSet() }
        assertTrue(PageTheme.NIGHT.text.argb in colors(PageTheme.NIGHT) && PageTheme.NIGHT.link.argb in colors(PageTheme.NIGHT))
        assertTrue(PageTheme.PAPER.text.argb in colors(PageTheme.PAPER) && PageTheme.NIGHT.text.argb !in colors(PageTheme.PAPER))
    }

    @Test fun aFingerFindsASmallLink() {
        val content = chapter("<p>${"word ".repeat(30)}<a href='#n' epub:type='noteref'><sup>1</sup></a></p><aside id='n' epub:type='footnote'><p>The note.</p></aside><p>Far away.</p>")
        val pages = lay(content)
        val found = (0 until 320 step 4).flatMap { x -> (0 until 120 step 4).mapNotNull { y -> pages.linkAt(0, x.toFloat(), y.toFloat())?.let { link -> Triple(x, y, link) } } }
        assertEquals(setOf("n"), found.map { it.third.note }.toSet())
        assertTrue(found.maxOf { it.first } - found.minOf { it.first } in 20..48)
        assertNull(pages.linkAt(0, 5f, 5f))
        assertEquals("The note.", ChapterPages.footnote(content, "n", typesetter(), 320.0, 560.0)!!.text(0))
        assertNull(ChapterPages.footnote(content, "other", typesetter(), 320.0, 560.0))
    }

    @Test fun aLongFootnoteIsOnePage() {
        val content = chapter("<p>a</p><aside id='n' epub:type='footnote'>${many(30)}</aside>")
        val note = ChapterPages.footnote(content, "n", typesetter(), 320.0, 560.0)!!
        assertEquals(1, note.count)
        assertTrue(note.bottom(0) > 2000)
    }

    @Test fun narrowColumnsAndWordsWiderThanThem() {
        val deep = "<blockquote>".repeat(6) + "<p>Honorificabilitudinitatibus ${"word ".repeat(20)}</p>" + "</blockquote>".repeat(6)
        assertWhole(lay(chapter(deep), TextStyle(sizeScale = 2.5)), 560)
    }
}
