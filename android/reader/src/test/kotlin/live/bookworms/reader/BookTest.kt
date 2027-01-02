package live.bookworms.reader

import java.security.MessageDigest
import live.bookworms.reader.book.Book
import live.bookworms.reader.book.BookError
import live.bookworms.reader.book.Encryption
import live.bookworms.reader.book.FontLock
import live.bookworms.reader.book.Landmark
import live.bookworms.reader.book.MemoryBytes
import live.bookworms.reader.book.Nav
import live.bookworms.reader.book.Package
import org.junit.Assert.assertArrayEquals
import kotlin.random.Random
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertThrows
import org.junit.Assert.assertTrue
import org.junit.Test

class BookTest {
    private val page = "<html><body><p>x</p></body></html>"

    @Test fun opensAndShowsItsParts() {
        val book = FixtureBook.minimal(
            "OEBPS/ch1.xhtml" to "<html><head><link rel='stylesheet' href='style.css'/><style>b { color: red }</style></head><body><h1 id='c1'>One</h1><p>Text</p></body></html>",
            "OEBPS/ch2.xhtml" to "<html><body><p>Two</p></body></html>",
            extra = mapOf("OEBPS/style.css" to "p { text-indent: 1em }".toByteArray()),
        ).open()
        assertEquals("Fixture", book.metadata.title)
        assertEquals(listOf("Test Author"), book.metadata.authors)
        assertEquals(listOf("OEBPS/ch1.xhtml", "OEBPS/ch2.xhtml"), book.readingOrder.map { it.href })
        assertEquals(listOf("Chapter 1", "Chapter 2"), book.contents.map { it.title })
        assertEquals("urn:uuid:fixture-1", book.key)
        assertEquals(listOf(1, 1), book.chapter(0).sheets.map { it.rules.size })
        assertEquals(1, book.indexOf("OEBPS/ch2.xhtml"))
        assertNull(book.indexOf("OEBPS/ch3.xhtml"))
    }

    @Test fun aBrokenChapterSpoilsOnlyItself() {
        val book = FixtureBook.minimal("OEBPS/ch1.xhtml" to "<html><body><p>open <b>bold</p></body></html>", "OEBPS/ch2.xhtml" to page).open()
        assertEquals("OEBPS/ch1.xhtml", assertThrows(BookError.Chapter::class.java) { book.chapter(0) }.href)
        book.chapter(1)
    }

    /** Not allowed, and then a place belongs to the first, as on the iPhone. */
    @Test fun aChapterListedTwiceIsItsFirst() {
        val made = FixtureBook.minimal("OEBPS/a.xhtml" to page, "OEBPS/b.xhtml" to page)
        made.change("OEBPS/content.opf", "</spine>", "<itemref idref='c1'/></spine>")
        val book = made.open()
        assertEquals(listOf("OEBPS/a.xhtml", "OEBPS/b.xhtml", "OEBPS/a.xhtml"), book.readingOrder.map { it.href })
        assertEquals(0, book.indexOf("OEBPS/a.xhtml"))
    }

    @Test fun whatTheManifestDoesntHaveIsSkipped() {
        val made = FixtureBook.minimal("OEBPS/ch1.xhtml" to page)
        made.change("OEBPS/content.opf", "</spine>", "<itemref idref='ghost'/><itemref idref='gone'/></spine>")
        made.change("OEBPS/content.opf", "</manifest>", "<item id='gone' href='gone.xhtml' media-type='application/xhtml+xml'/></manifest>")
        made.files["OEBPS/nav.xhtml"] = "<html><body><p>no nav here</p></body></html>".toByteArray()
        val book = made.open()
        assertEquals(1, book.readingOrder.size)
        assertTrue(book.contents.isEmpty())
    }

    /** The same key as the iPhone gives the same file: the first MiB and the size. */
    @Test fun aBookWithoutAnIdentifierIsKnownByItsBytes() {
        val made = FixtureBook.minimal("OEBPS/ch1.xhtml" to page, extra = mapOf("big" to Random(7).nextBytes(2 shl 20)))
        made.change("OEBPS/content.opf", "urn:uuid:fixture-1", " ")
        val bytes = made.bytes()
        val sum = MessageDigest.getInstance("SHA-256").apply { update(bytes, 0, 1 shl 20); update(bytes.size.toString().toByteArray()) }.digest()
        assertEquals("sha256:" + sum.joinToString("") { "%02x".format(it) }, Book.open(MemoryBytes(bytes)).key)
    }

    @Test fun whatCantBeOpenedSaysWhy() {
        fun why(made: FixtureBook) = assertThrows(BookError::class.java) { made.open() }.message
        assertEquals("This file isn't an EPUB.", assertThrows(BookError::class.java) { Book.open(MemoryBytes("hello".toByteArray())) }.message)
        assertEquals("This EPUB is missing parts it needs to open.", why(FixtureBook(mutableMapOf("a" to ByteArray(1)))))
        assertEquals("This EPUB is missing parts it needs to open.", why(FixtureBook.minimal("OEBPS/ch1.xhtml" to page).also { it.files.remove("OEBPS/content.opf") }))
        val locked = FixtureBook.minimal("OEBPS/ch1.xhtml" to page)
        locked.files["META-INF/encryption.xml"] = encryption("http://www.w3.org/2001/04/xmlenc#aes128-cbc", "OEBPS/ch1.xhtml").toByteArray()
        assertEquals("This book is DRM-protected.", why(locked))
    }

    private fun encryption(way: String, path: String) = "<encryption xmlns='urn:oasis:names:tc:opendocument:xmlns:container' xmlns:enc='http://www.w3.org/2001/04/xmlenc#'><enc:EncryptedData>" +
        "<enc:EncryptionMethod Algorithm='$way'/><enc:CipherData><enc:CipherReference URI='$path'/></enc:CipherData></enc:EncryptedData></encryption>"

    @Test fun packageDocument() {
        val opf = """<package xmlns="http://www.idpf.org/2007/opf" version="3.0" unique-identifier="pub-id">
          <metadata xmlns:dc="http://purl.org/dc/elements/1.1/">
            <dc:title>Dungeon</dc:title><dc:creator>Matt D.</dc:creator><dc:creator>Second</dc:creator>
            <dc:identifier>other</dc:identifier><dc:identifier id="pub-id">urn:isbn:9781234567897</dc:identifier>
            <dc:language>en</dc:language><meta name="cover" content="cov"/>
          </metadata>
          <manifest>
            <item id="nav" href="nav.xhtml" media-type="application/xhtml+xml" properties="nav"/>
            <item id="c1" href="text/ch1.xhtml" media-type="application/xhtml+xml"/>
            <item id="c2" href="text/ch2.xhtml" media-type="application/xhtml+xml"/>
            <item id="cov" href="images/cover.jpg" media-type="image/jpeg"/>
            <item id="ncx" href="toc.ncx" media-type="application/x-dtbncx+xml"/>
          </manifest>
          <spine toc="ncx"><itemref idref="c1"/><itemref idref="c2" linear="no"/><itemref idref="ghost"/></spine>
          <guide><reference type="Copyright-Page" href="text/ch1.xhtml" title="Copyright"/><reference type="text" href="text/ch2.xhtml#start"/></guide>
        </package>"""
        val p = Package.parse(opf.toByteArray(), "OEBPS/content.opf")
        assertEquals("Dungeon", p.metadata.title)
        assertEquals(listOf("Matt D.", "Second"), p.metadata.authors)
        assertEquals("urn:isbn:9781234567897", p.metadata.identifier)
        assertEquals("en", p.metadata.language)
        assertEquals("OEBPS/text/ch1.xhtml", p.manifest["c1"]?.href)
        assertEquals(listOf("c1" to true, "c2" to false, "ghost" to true), p.spine.map { it.id to it.linear })
        assertEquals("OEBPS/nav.xhtml", p.nav)
        assertEquals("OEBPS/toc.ncx", p.ncx)
        assertEquals("OEBPS/images/cover.jpg", p.cover)
        assertEquals(listOf(Landmark("copyright-page", "OEBPS/text/ch1.xhtml", null), Landmark("text", "OEBPS/text/ch2.xhtml", "start")), p.guide)
    }

    private val ops = "xmlns='http://www.w3.org/1999/xhtml' xmlns:epub='http://www.idpf.org/2007/ops'"

    @Test fun contentsOfAnEpub3() {
        val nav = "<html $ops><body><nav epub:type='landmarks'><ol><li><a href='x.xhtml'>Skip</a></li></ol></nav><nav epub:type='toc'><ol><li><a href='text/ch1.xhtml'>One</a><ol><li><a href='text/ch1.xhtml#s2'>One point two</a></li></ol></li><li><span></span><ol><li><a href='text/ch2.xhtml'>Two</a></li></ol></li></ol></nav></body></html>"
        val toc = Nav.contents(nav.toByteArray(), "OEBPS/nav.xhtml")
        assertEquals(listOf("One", "Two"), toc.map { it.title })
        assertEquals("s2", toc[0].children[0].fragment)
        assertEquals("OEBPS/text/ch1.xhtml", toc[0].children[0].href)
        assertTrue(Nav.contents("<html><body><nav/></body></html>".toByteArray(), "nav.xhtml").isEmpty())
    }

    @Test fun contentsOfAnEpub2() {
        val ncx = "<ncx xmlns='http://www.daisy.org/z3986/2005/ncx/'><navMap><navPoint><navLabel><text>One</text></navLabel><content src='text/ch1.xhtml'/><navPoint><navLabel><text>Sub</text></navLabel><content src='text/ch1.xhtml#a'/></navPoint></navPoint></navMap></ncx>"
        val toc = Nav.ncx(ncx.toByteArray(), "OEBPS/toc.ncx")
        assertEquals(1, toc.size)
        assertEquals("OEBPS/text/ch1.xhtml", toc[0].href)
        assertEquals(listOf("Sub"), toc[0].children.map { it.title })
    }

    @Test fun landmarks() {
        val nav = "<html $ops><body><nav epub:type='toc'><ol><li><a href='text/ch1.xhtml'>One</a></li></ol></nav><nav epub:type='landmarks'><ol><li><a epub:type='copyright-page' href='text/copy.xhtml'>Copyright</a></li><li><a epub:type='toc' href='nav.xhtml#toc'>Contents</a></li><li><a href='x.xhtml'>No type</a></li></ol></nav></body></html>"
        assertEquals(listOf(Landmark("copyright-page", "OEBPS/text/copy.xhtml", null), Landmark("toc", "OEBPS/nav.xhtml", "toc")), Nav.landmarks(nav.toByteArray(), "OEBPS/nav.xhtml"))
        assertTrue(Nav.landmarks("<html><body><nav epub:type='toc'><ol/></nav></body></html>".toByteArray(), "nav.xhtml").isEmpty())
    }

    private fun hex(data: ByteArray) = data.joinToString("") { "%02x".format(it) }
    private val uuid = "urn:uuid:12345678-1234-1234-1234-123456789abc"

    @Test fun lockedFonts() {
        assertEquals(hex(MessageDigest.getInstance("SHA-1").digest(uuid.toByteArray())), hex(FontLock.IDPF.key(" $uuid\n")))
        assertEquals("12345678123412341234123456789abc", hex(FontLock.ADOBE.key(uuid)))
        val font = ByteArray(2000) { (it % 251).toByte() }
        val key = ByteArray(20) { 0xAB.toByte() }
        val once = FontLock.IDPF.turn(font, key)
        assertFalse(once.copyOf(1040).contentEquals(font.copyOf(1040)))
        assertArrayEquals(font.copyOfRange(1040, 2000), once.copyOfRange(1040, 2000))
        assertArrayEquals(font, FontLock.IDPF.turn(once, key))

        val found = Encryption.parse(encryption("http://www.idpf.org/2008/embedding", "OEBPS/fonts/a.otf").toByteArray())
        assertFalse(found.isProtected)
        assertEquals(mapOf("OEBPS/fonts/a.otf" to FontLock.IDPF), found.fonts)

        val made = FixtureBook.minimal("OEBPS/ch1.xhtml" to page, extra = mapOf("OEBPS/fonts/a.otf" to FontLock.IDPF.turn(font, FontLock.IDPF.key("urn:uuid:fixture-1"))))
        made.files["META-INF/encryption.xml"] = encryption("http://www.idpf.org/2008/embedding", "OEBPS/fonts/a.otf").toByteArray()
        assertArrayEquals(font, made.open().data("OEBPS/fonts/a.otf"))
    }

    @Test fun covers() {
        val picture = ByteArray(50) { it.toByte() }
        fun cover(manifest: String = "", meta: String = "", first: String = page): ByteArray? {
            val made = FixtureBook.minimal("OEBPS/ch1.xhtml" to first, extra = mapOf("OEBPS/c.jpg" to picture))
            made.change("OEBPS/content.opf", "</manifest>", "$manifest</manifest>")
            made.change("OEBPS/content.opf", "</metadata>", "$meta</metadata>")
            return made.open().cover()
        }
        assertArrayEquals(picture, cover("<item id='i' href='c.jpg' media-type='image/jpeg' properties='cover-image'/>"))
        assertArrayEquals(picture, cover("<item id='i' href='c.jpg' media-type='image/jpeg'/>", "<meta name='cover' content='i'/>"))
        assertArrayEquals(picture, cover("<item id='cover' href='c.jpg' media-type='image/jpeg'/>"))
        assertArrayEquals(picture, cover(first = "<html><body><svg><image xlink:href='c.jpg'/></svg></body></html>"))
        assertNull(cover())
    }
}
