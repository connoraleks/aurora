package live.bookworms.reader

import live.bookworms.reader.book.Xml
import live.bookworms.reader.book.XmlNode
import live.bookworms.reader.css.ComputedStyle
import live.bookworms.reader.css.Display
import live.bookworms.reader.css.Length
import live.bookworms.reader.css.ListStyle
import live.bookworms.reader.css.Rgba
import live.bookworms.reader.css.Selector
import live.bookworms.reader.css.StyleResolver
import live.bookworms.reader.css.Stylesheet
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

class CssTest {
    private fun matches(selector: String, node: XmlNode) = Selector.parse(selector)!!.matches(node)

    @Test fun rulesSpecificityAndMedia() {
        val css = "/* c */ @import url(x.css); p.note > em, h1 { color: #ff0000; margin: 1em 0 2em; } @media print { p { display:none } } @media screen { .x { font-weight: bold !important } } @font-face { font-family: 'Bookerly'; src: url(../fonts/B.otf) format('opentype'); font-style: italic; }"
        val sheet = Stylesheet.parse(css, "OEBPS/css/a.css")
        assertEquals(listOf(102, 1, 100), sheet.rules.map { it.selector.specificity })
        assertEquals(sheet.rules[0].order, sheet.rules[1].order)
        assertEquals(listOf("color", "margin-top", "margin-right", "margin-bottom", "margin-left"), sheet.rules[0].declarations.map { it.property })
        assertEquals("2em", sheet.rules[0].declarations[3].value)
        assertTrue(sheet.rules[2].declarations[0].important)
        val face = sheet.fontFaces.single()
        assertEquals("Bookerly", face.family)
        assertEquals(listOf("OEBPS/fonts/B.otf"), face.sources)
        assertTrue(face.italic)
    }

    /** A page is upright, also where two lie side by side. The iPhone takes rules for a screen turned sideways. */
    @Test fun stylesForAScreenTurnedSideways() {
        fun taken(query: String) = Stylesheet.parse("@media $query { p { margin: 5em } }", "a.css").rules.size == 1
        for (query in listOf("screen", "all", "", "only screen", "SCREEN and (orientation: portrait)", "print, screen", "screen and (orientation:landscape), all")) assertTrue(query, taken(query))
        for (query in listOf("print", "not screen", "not all and (monochrome)", "screen and (orientation: landscape)", "all and (orientation :landscape)", "amzn-kf8")) assertTrue(query, !taken(query))
    }

    @Test fun selectors() {
        val root = Xml.parse("<html><body><div class='chap'><p id='a' class='first'>x</p><p>y<em>z</em></p></div></body></html>")
        val (a, b) = root.descendants().filter { it.name == "p" }
        assertTrue(matches("div.chap > p.first", a))
        assertFalse(matches("div.chap > p.first", b))
        assertTrue(matches("p + p", b))
        assertTrue(matches("p ~ p", b))
        assertTrue(matches("body em", b.elementChildren[0]))
        assertTrue(matches("p:first-child", a))
        assertTrue(matches("#a", a))
        assertTrue(matches("p:not(.first)", b))
        assertEquals("first-letter", Selector.parse("p::first-letter")?.pseudoElement)
        assertEquals("before", Selector.parse("p:before")?.pseudoElement)
        for (no in listOf("p:nth-child(2n)", "", ">", "p >", "p::before em", "a:hover", "[a", "p!", ".", "p[a=]", ":not(p")) assertNull(no, Selector.parse(no))
        val aside = Xml.parse("<aside epub:type='footnote rearnote'>n</aside>")
        assertTrue(matches("aside[epub|type~='footnote']", aside))
    }

    @Test fun lengthsAndColors() {
        assertEquals(15.0, Length.parse("1.5em")!!.points(10.0), 0.0)
        assertEquals(60.0, Length.parse("120%")!!.points(10.0, percentOf = 50.0), 0.0)
        assertEquals(Length.ZERO, Length.parse("0"))
        for (no in listOf("auto", "1.5f", "1 em", "", "em")) assertNull(no, Length.parse(no))
        assertEquals(Rgba(0x663399), Rgba.parse("rebeccapurple"))
        assertEquals(Rgba(0xAABBCC), Rgba.parse("#abc"))
        assertEquals(Rgba(0.0, 0.0, 1.0, 0.5), Rgba.parse("rgba(0, 0, 255, .5)"))
        assertEquals(0xFF112233.toInt(), Rgba(0x112233).argb)
    }

    @Test fun shortForms() {
        val said = Stylesheet.declarations("font: italic bold 1.2em/1.5 \"Times New Roman\", serif; src: url(data:font/woff;base64,AAAA)")
        assertEquals(listOf("font-style", "font-weight", "font-size", "line-height", "font-family", "src"), said.map { it.property })
        assertEquals("\"Times New Roman\", serif", said[4].value)
        assertTrue(Stylesheet.urls(said[5].value).isEmpty())
        assertEquals(listOf("background-color" to "#fff"), Stylesheet.declarations("background: url(a.png) #fff").map { it.property to it.value })
        assertTrue(Stylesheet.declarations("border: 1px solid; margin: 1 2 3 4 5; font: bold; color:; :red").isEmpty())
    }

    @Test fun whoWinsAndWhatIsInherited() {
        val root = Xml.parse("<html><body><div class='c'><p style='text-indent: 2em'>a <em class='x'>b</em></p></div></body></html>")
        val r = StyleResolver(listOf(Stylesheet.parse("div { color: #112233; font-size: 20px } p { font-size: 1.5em; text-indent: 1em } .x { font-weight: bold } em { font-weight: normal !important; color: red }", "a.css")))
        val div = root.first { it.name == "div" }!!
        val p = r.style(div.elementChildren[0], r.style(div, ComputedStyle.ROOT))
        val em = r.style(div.elementChildren[0].elementChildren[0], p)
        assertEquals(30.0, p.fontSize, 0.0)
        assertEquals(60.0, p.textIndent, 0.0)
        assertEquals(Rgba(0x112233), p.color)
        assertTrue(em.italic)
        assertEquals(400, em.fontWeight)
        assertEquals(Rgba(0xFF0000), em.color)
    }

    @Test fun howABrowserShowsThings() {
        val root = Xml.parse("<html><head><title>t</title></head><body><h1 style='page-break-before: always'>H</h1><ul><li>i</li></ul></body></html>")
        val r = StyleResolver(emptyList())
        fun style(name: String, parent: ComputedStyle = ComputedStyle.ROOT) = r.style(root.first { it.name == name }!!, parent)
        assertEquals(32.0, style("h1").fontSize, 0.0)
        assertEquals(700, style("h1").fontWeight)
        assertTrue(style("h1").breakBefore)
        assertEquals(Display.NONE, style("title").display)
        assertEquals(40.0, style("ul").paddingLeft, 0.0)
        assertEquals(Display.LIST_ITEM, style("li", style("ul")).display)
        assertEquals(ListStyle.DISC, style("li", style("ul")).listStyle)
    }

    @Test fun wordsFromCss() {
        val node = Xml.parse("<a title='T'/>")
        assertEquals("\u201CT\u201Cx", StyleResolver.contentText("\"\\201C\" attr(title) open-quote 'x'", node))
        assertNull(StyleResolver.contentText("none", node))
        assertEquals("", StyleResolver.contentText("counter(chapter)", node))
        assertEquals("a\"b\\", StyleResolver.contentText("'a\\\"b\\", node))
    }
}
