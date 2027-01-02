package live.bookworms.reader

import android.graphics.Paint
import android.graphics.Typeface
import java.io.File
import live.bookworms.reader.book.FontLock
import live.bookworms.reader.css.FontFace
import live.bookworms.reader.page.Face
import live.bookworms.reader.page.Fonts
import live.bookworms.reader.page.Sfnt
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotEquals
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner

@RunWith(RobolectricTestRunner::class)
class FontsTest {
    private val anton = File("../app/src/main/res/font/anton.ttf").readBytes() // very narrow letters
    private val exo = File("../app/src/main/res/font/exo2_bold.ttf").readBytes()
    private val web = File("../../src/assets/fonts/CourierPrime-Bold.woff").readBytes() // every letter 0.6 wide

    private fun width(face: Face, text: String = "Hamburg") = Paint().apply { typeface = face.typeface; textSize = 100f }.measureText(text)

    private fun fonts(vararg files: Pair<String, ByteArray>, change: FixtureBook.() -> Unit = {}) =
        Fonts(FixtureBook.minimal("OEBPS/c.xhtml" to "<html><body/></html>", extra = mapOf(*files)).apply(change).open())

    private val serif = Fonts(null).typeface(listOf("serif"), 400, false)

    @Test fun aBooksOwnTypefaceIsFoundByWeightAndSlant() {
        val fonts = fonts("a.ttf" to anton, "b.ttf" to exo)
        fonts.register(listOf(FontFace("Mine", listOf("a.ttf"), 400, false), FontFace("Mine", listOf("b.ttf"), 700, false)))
        val plain = fonts.typeface(listOf("mine", "serif"), 400, false)
        val bold = fonts.typeface(listOf("MINE"), 800, false)
        assertNotEquals(width(serif), width(plain))
        assertNotEquals(width(plain), width(bold))
        assertTrue("${width(plain)} ${width(bold)} ${width(serif)}", width(plain) < width(bold) * 0.9)
        assertEquals(width(plain), width(fonts.typeface(listOf("Mine"), 300, true)), 3f) // slanted by the phone, as wide
        assertEquals(1.505f, plain.line, 0.01f) // Anton says so itself
        assertEquals(1.2f, serif.line, 0.001f)
    }

    @Test fun aWebFontOpens() {
        val fonts = fonts("w.woff" to web)
        fonts.register(listOf(FontFace("Web", listOf("w.woff"), 400, false)))
        assertEquals(60f * 7, width(fonts.typeface(listOf("Web"), 400, false)), 2f)
        assertNull(Sfnt.plain(web.copyOf(3000)))
    }

    @Test fun aScrambledOneOpens() {
        val locked = FontLock.IDPF.turn(anton, FontLock.IDPF.key("urn:uuid:fixture-1"))
        val fonts = fonts("a.ttf" to locked) {
            files["META-INF/encryption.xml"] = """<encryption xmlns="urn:oasis:names:tc:opendocument:xmlns:container"><EncryptedData xmlns="http://www.w3.org/2001/04/xmlenc#">
                <EncryptionMethod Algorithm="http://www.idpf.org/2008/embedding"/><CipherData><CipherReference URI="a.ttf"/></CipherData></EncryptedData></encryption>""".toByteArray()
        }
        fonts.register(listOf(FontFace("Mine", listOf("a.ttf"), 400, false)))
        val plain = fonts("a.ttf" to anton).apply { register(listOf(FontFace("Mine", listOf("a.ttf"), 400, false))) }
        assertEquals(width(plain.typeface(listOf("Mine"), 400, false)), width(fonts.typeface(listOf("Mine"), 400, false)), 0f)
    }

    @Test fun aDamagedOrMissingOneIsReplaced() {
        val fonts = fonts("bad.ttf" to ByteArray(5000) { it.toByte() }, "half.ttf" to anton.copyOf(900), "good.ttf" to anton)
        fonts.register(listOf(FontFace("Bad", listOf("bad.ttf"), 400, false), FontFace("Half", listOf("half.ttf"), 400, false), FontFace("Gone", listOf("gone.ttf"), 400, false)))
        for (name in listOf("Bad", "Half", "Gone", "Never heard of")) {
            val face = fonts.typeface(listOf(name), 400, false)
            assertEquals(name, width(serif), width(face), 0f)
            assertEquals(name, 1.2f, face.line, 0.001f)
        }
        // The next file of the same rule, and the next name of the list.
        fonts.register(listOf(FontFace("Second", listOf("bad.ttf", "good.ttf"), 400, false)))
        assertTrue(width(fonts.typeface(listOf("Gone", "Second"), 400, false)) < width(serif) * 0.8)
    }

    @Test fun thePhonesOwn() {
        val fonts = Fonts(null)
        assertEquals(Typeface.create(Typeface.MONOSPACE, 400, false), fonts.typeface(listOf("Courier New"), 400, false).typeface)
        assertEquals(Typeface.create(Typeface.SANS_SERIF, 700, true), fonts.typeface(listOf("Papyrus", "sans-serif"), 600, true).typeface)
        assertTrue(fonts.typeface(listOf("fantasy"), 400, true).typeface.isItalic)
    }

    @Test fun smallCapitalsOfItsOwn() {
        assertFalse(Sfnt.hasSmallCaps(anton))
        assertFalse(Sfnt.hasSmallCaps(ByteArray(7)))
        // A font with one table, which lists one feature.
        fun font(feature: String) = ByteArray(12 + 16 + 30).also {
            it[5] = 1
            "GSUB".toByteArray().copyInto(it, 12)
            it[12 + 11] = 28
            it[28 + 7] = 10
            it[28 + 11] = 1
            feature.toByteArray().copyInto(it, 28 + 12)
        }
        assertTrue(Sfnt.hasSmallCaps(font("smcp")))
        assertFalse(Sfnt.hasSmallCaps(font("liga")))
    }
}
