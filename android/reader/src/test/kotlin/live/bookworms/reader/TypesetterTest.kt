package live.bookworms.reader

import android.graphics.Typeface
import android.text.Spanned
import live.bookworms.reader.css.Align
import live.bookworms.reader.css.Rgba
import live.bookworms.reader.page.Letters
import live.bookworms.reader.page.LinkSpan
import live.bookworms.reader.page.OffsetMap
import live.bookworms.reader.page.PageTheme
import live.bookworms.reader.page.PictureSpan
import live.bookworms.reader.page.Pictures
import live.bookworms.reader.page.SetBlock
import live.bookworms.reader.page.TextStyle
import live.bookworms.reader.text.BlockKind
import live.bookworms.reader.text.ChapterContent
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner

@RunWith(RobolectricTestRunner::class)
class TypesetterTest {
    private fun set(content: ChapterContent, style: TextStyle = TextStyle(), pictures: Pictures? = null) = typesetter(style, pictures).set(content.blocks, 300.0, 500.0)
    private fun set(body: String, css: String = "", style: TextStyle = TextStyle(), pictures: Pictures? = null) = set(chapter(body, css), style, pictures).blocks
    private val SetBlock.shown get() = layout!!.text as Spanned
    private fun SetBlock.letters(at: Int) = shown.getSpans(at, at + 1, Letters::class.java).single()
    private fun SetBlock.picture() = shown.getSpans(0, shown.length, PictureSpan::class.java).single().let { it.getSize(android.graphics.Paint(), null, 0, 1, null) to it.height }

    @Test fun theBooksWayKeepsItalicSizeAndPlaces() {
        val content = chapter("<p>Plain <em>slanted</em> end</p><h1 style='page-break-before:always'>Big</h1>")
        val setting = set(content)
        val (plain, big) = setting.blocks
        assertEquals("Plain slanted end", plain.words)
        assertEquals(18, big.start)
        assertEquals(21, setting.length)
        assertTrue(plain.letters(6).face.typeface.isItalic)
        assertFalse(plain.letters(0).face.typeface.isItalic)
        assertEquals(32f, big.letters(0).size, 0f)
        assertTrue(big.opensPage)
        val map = OffsetMap(setting.places, setting.length, content.canonicalText.length)
        assertEquals(content.blocks[0].runs[1].at.start, map.canonical(6))
        assertEquals(18, map.shown(content.blocks[1].at.start))
    }

    @Test fun theReadersWayOverridesTheBooks() {
        val (block) = set("<p style='font-size: 40px; text-align: justify; font-family: Courier'>Hi <b>bold</b></p>", style = TextStyle(TextStyle.Mode.OWN, baseSize = 20.0))
        assertEquals(20f, block.letters(0).size, 0f)
        assertEquals(Typeface.create(Typeface.SERIF, 400, false), block.letters(0).face.typeface)
        assertEquals(700, block.letters(3).face.typeface.weight)
        assertEquals(Align.START, block.paragraph.align)
    }

    @Test fun linesAreAsHighAsSaid() {
        fun height(style: String, text: TextStyle = TextStyle()) = set("<p style='$style'>One</p>", style = text)[0].layout!!.height
        assertEquals(22, height("")) // 16 x 1.2 x 1.15, whatever the phone's typeface says of itself
        assertEquals(32, height("line-height: 2"))
        assertEquals(44, height("", TextStyle(sizeScale = 2.0)))
        // A footnote's number doesn't push its line away from the one above.
        assertEquals(set("<p>One two</p>")[0].layout!!.height, set("<p>One two<sup>12</sup></p>")[0].layout!!.height)
        assertTrue(set("<p>สวัสดี</p>")[0].layout!!.height > 25) // signs above signs
        val two = set("<p>One<br/>two</p>")[0].layout!!
        assertEquals(two.getLineBottom(0) - two.getLineTop(0), two.getLineBottom(1) - two.getLineTop(1))
    }

    @Test fun picturesFitThePage() {
        val (figure, after) = set("<div><img src='big.png'/></div><p>after</p>", pictures = RedPictures(2000f, 3000f))
        assertEquals(300 to 450, figure.picture()) // nine tenths of the page
        assertTrue(after.opensPage)
        val small = set("<p>Before</p><div style='page-break-before:always'><img src='o.png'/></div><p>After</p>", pictures = RedPictures(40f, 40f))
        assertEquals(40 to 40, small[1].picture())
        assertEquals(listOf(true, true, false), small.map { it.opensPage })
    }

    /** Only spaces and tabs are nothing beside a picture. The iPhone counts a line break as words. */
    @Test fun aPictureAfterALineBreakIsAParagraph() {
        assertEquals(BlockKind.Paragraph, chapter("<p><br/><img src='a.jpg'/></p>").blocks.single().kind)
        assertEquals(BlockKind.Image, chapter("<p> <img src='a.jpg'/> </p>").blocks.single().kind)
    }

    @Test fun aPictureThatCantBeShownShowsNothing() {
        val content = chapter("<p>Before</p><div><img src='missing.svg'/></div><p>After</p>")
        val setting = set(content)
        assertEquals(listOf("Before", "", "After"), setting.blocks.map { it.words })
        assertNull(setting.blocks[1].layout)
        assertEquals(8, OffsetMap(setting.places, setting.length, content.canonicalText.length).shown(content.blocks[2].at.start))
    }

    @Test fun anOrnamentKeepsItsMarginsAndSize() {
        val css = "p { margin: 0 } .break { margin: 1.4em 0; text-align: center } .block { display: inline-block; width: 11.2em } .size { display: inline-block; width: 28.1% } img { width: 100% }"
        val ornament = set("<p>Before</p><div class='break'><span class='block'><span class='size'><img src='rule.svg'/></span></span></div><p>After</p>", css, pictures = RedPictures(144f, 64f))[1]
        assertEquals(50 to 22, ornament.picture())
        assertEquals(22.4, ornament.paragraph.before, 0.01)
        assertEquals(22.4, ornament.paragraph.after, 0.01)
    }

    @Test fun smallCapitalsAreMadeWhereTheTypefaceHasNone() {
        val (block) = set("<p><span style='font-variant: small-caps'>Time to</span> Straße <span style='font-variant: small-caps'>Straße ﬁn</span></p>")
        assertEquals("TIME TO Straße STRAßE ﬁN", block.shown.toString())
        assertEquals("Time to Straße Straße ﬁn", block.words) // as it is read out
        assertEquals(16f, block.letters(0).size, 0.01f)
        assertEquals(16f * 0.7f, block.letters(1).size, 0.01f)
        assertEquals(16f, block.letters(9).size, 0.01f)
    }

    @Test fun capitalsKeepEveryLetterInItsPlace() {
        assertEquals("DON’T STOP", set("<p style='text-transform: uppercase'>Don’t stop</p>")[0].shown.toString())
        assertEquals("Don’t Stop NASA", set("<p style='text-transform: capitalize'>don’t stop NASA</p>")[0].shown.toString())
        assertEquals("Straße", set("<p style='text-transform: uppercase'>Straße</p>")[0].shown.toString()) // ß would become two
    }

    @Test fun listsHangTheirMarkers() {
        val (item) = set("<ul><li>One thing that is long enough to need a second line here</li></ul>")
        assertEquals("•\tOne", item.words.take(5))
        val layout = item.layout!!
        assertEquals(40f, item.x + layout.getPrimaryHorizontal(2), 1f)
        assertEquals(40f, item.x + layout.getPrimaryHorizontal(layout.getLineStart(1)), 1f)
    }

    @Test fun linksSayWhereTheyLead() {
        val (block) = set("<p>See <a href='#n1' epub:type='noteref'>1</a> and <a href='http://a.b/'>this</a></p>")
        val links = block.shown.getSpans(0, block.shown.length, LinkSpan::class.java).map { it.target to it.note }
        assertEquals(listOf("OEBPS/c.xhtml#n1" to "n1", "http://a.b/" to null), links)
    }

    @Test fun colorsFollowThePage() {
        val night = PageTheme.NIGHT
        assertEquals(night.text, night.words(null))
        assertEquals(night.text, night.words(Rgba(0x000000)))
        assertEquals(night.text, night.words(Rgba(0xFFFFFF)))
        assertEquals(night.text, night.words(Rgba(0xC00000).copy(a = 0.0)))
        val red = night.words(Rgba(0xC00000))
        assertTrue(red.r > red.g + 0.3)
    }

    @Test fun placesInWhatIsMadeUpAndHidden() {
        // "1.\tHello" shown at 0, where the book's own starts after three made-up characters. Six hidden ones follow.
        val map = OffsetMap(listOf(OffsetMap.Piece(3, 0, 5), OffsetMap.Piece(9, 11, 4)), 13, 15)
        assertEquals(listOf(0, 0, 2, 11, 11, 14, 15), listOf(0, 3, 5, 8, 9, 12, 13).map(map::canonical))
        assertEquals(listOf(3, 7, 9, 9, 9, 12, 13), listOf(0, 4, 5, 10, 11, 14, 99).map(map::shown))
        val nothing = OffsetMap(emptyList(), 0, 0)
        assertEquals(0 to 0, nothing.canonical(5) to nothing.shown(5))
    }
}
