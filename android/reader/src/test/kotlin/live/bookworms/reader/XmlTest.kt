package live.bookworms.reader

import live.bookworms.reader.book.Xml
import live.bookworms.reader.book.XmlError
import org.junit.Assert.assertEquals
import org.junit.Assert.assertThrows
import org.junit.Test

class XmlTest {
    private fun text(xml: String) = Xml.parse(xml).textContent
    private fun refuses(xml: String) { assertThrows(xml.take(60), XmlError::class.java) { Xml.parse(xml) } }

    @Test fun elementsTextAndAttributes() {
        val root = Xml.parse("<html xmlns='http://www.w3.org/1999/xhtml'><body class='a b' id='top'><p epub:type='noteref'>Hi <em>there</em></p></body></html>")
        val body = root.first { it.name == "body" }!!
        assertEquals(setOf("a", "b"), body.classes)
        assertEquals("top", body.id)
        val p = body.elementChildren[0]
        assertEquals("noteref", p.attribute("epub:type"))
        assertEquals(setOf("noteref"), p.semanticTypes)
        assertEquals("Hi there", p.textContent)
        assertEquals(listOf("#text", "em"), p.children.map { it.name })
    }

    @Test fun siblings() {
        val root = Xml.parse("<a>x<b/>y<c/><d/></a>")
        val (b, c, d) = root.elementChildren
        assertEquals(listOf(0, 1, 2), listOf(b.index, c.index, d.index))
        assertEquals(c, d.previousElementSibling)
        assertEquals(null, b.previousElementSibling)
        assertEquals(listOf(false, true), listOf(c.isLastElementChild, d.isLastElementChild))
    }

    @Test fun commonBreakageIsRepaired() {
        val html = "<html><body><p>Fish &amp; chips & mash&nbsp;&mdash;yes<br>next<img src='a.png'></p></body></html>"
        refuses(html)
        val p = Xml.parseLenient(html.toByteArray()).first { it.name == "p" }!!
        assertEquals("Fish & chips & mash\u00A0\u2014yesnext", p.textContent)
        assertEquals(listOf("br", "img"), p.elementChildren.map { it.name })
    }

    @Test fun aDoctypeIsReadPastAndItsEntitiesKnown() {
        val html = """<?xml version="1.0" encoding="utf-8"?>
            <!DOCTYPE html PUBLIC "-//W3C//DTD XHTML 1.1//EN" "http://www.w3.org/TR/xhtml11/DTD/xhtml11.dtd" [ <!ENTITY a "<b>"> <!-- ] > --> ]>
            <html xmlns="http://www.w3.org/1999/xhtml"><body><p>caf&eacute;</p></body></html>"""
        assertEquals("café", Xml.parseLenient(html.toByteArray()).first { it.name == "p" }?.textContent)
    }

    @Test fun hopelessMarkupIsRefused() {
        for (html in listOf("<html><body><p>open <b>bold</p></body></html>", "", "  ", "words", "<a>", "<a></b>"))
            assertThrows(html, XmlError::class.java) { Xml.parseLenient(html.toByteArray()) }
    }

    @Test fun strictnessIsLibxml2s() {
        for (xml in listOf(
            "<a b=c/>", "<a b/>", "<a b='1' b='2'/>", "<a b='<'/>", "<a b='1'c='2'/>", "<a>1 & 2</a>", "<a>&nope;</a>", "<a/>tail", "<a/><b/>", "\n<?xml version='1.0'?><a/>",
            "<a>\u0001</a>", "<a>&#1;</a>", "<a>&#x110000;</a>", "<a><!-- x -- y --></a>", "<a>]]></a>", "<1a/>", "< a/>", "<a></a x>", "<a", "<a><![CDATA[x</a>",
        )) refuses(xml)
    }

    @Test fun whatIsAllowed() {
        assertEquals("a<b&c", text("<?xml version='1.0'?>\n<!-- hi --><a>a<![CDATA[<b&]]>c<?pi x?><!-- - --></a >\n<!-- bye -->\n"))
        assertEquals("\uD83D\uDE00A\u00E9", text("<a>&#x1F600;&#65;&#233;</a>"))
        assertEquals("&<>'\"", text("<a>&amp;&lt;&gt;&apos;&quot;</a>"))
        assertEquals("x", text("<x:a xmlns:x='u' x:b='1' xml:lang='en'><x:c>x</x:c></x:a>"))
        assertEquals(mapOf("b" to "1 2 3\n'", "x:y" to ">", "xmlns:x" to "u"), Xml.parse("<a B='1\n2\t3&#10;&apos;' x:Y=\">\" xmlns:x = 'u'/>").attributes)
    }

    /** Older libraries refuse these. The one on an iPhone doesn't, and books are full of them. */
    @Test fun aPrefixNobodyDeclaredIsFine() {
        assertEquals("x", text("<a><x:b c:d='1' e:f:g='2'>x</x:b></a>"))
        assertEquals("pagebreak", Xml.parse("<mbp:pagebreak/>").name)
    }

    @Test fun linesAreUnixLines() = assertEquals("a\nb\nc\n", text("<a>a\r\nb\rc\n</a>"))

    @Test fun namesAreLowercasedAndLocal() {
        val root = Xml.parse("<DC:Title xmlns:DC='u'>x</DC:Title>")
        assertEquals("title", root.name)
    }

    @Test fun textInPiecesIsOneNode() = assertEquals(1, Xml.parse("<a>b&amp;c<!-- -->d<![CDATA[e]]></a>").children.size)

    /** Nothing stands for something longer, so a small file can't fill the memory, and nothing recurses. */
    @Test fun aVeryDeepBookIsRefused() = refuses("<a>".repeat(5000) + "</a>".repeat(5000))

    @Test fun bytesInOtherEncodings() {
        val latin = "<?xml version='1.0' encoding='iso-8859-1'?><a>café</a>"
        assertEquals("café", Xml.parseLenient(latin.toByteArray(Charsets.ISO_8859_1)).textContent)
        assertEquals("café", Xml.parseLenient(latin.toByteArray()).textContent)
        assertEquals("café", Xml.parseLenient("\uFEFF<a>café</a>".toByteArray()).textContent)
        assertEquals("café", Xml.parseLenient("\uFEFF<?xml version='1.0' encoding='utf-16'?><a>café</a>".toByteArray(Charsets.UTF_16LE)).textContent)
        assertEquals("caf\uFFFD", Xml.parseLenient("<a>café</a>".toByteArray(Charsets.ISO_8859_1)).textContent)
    }
}
