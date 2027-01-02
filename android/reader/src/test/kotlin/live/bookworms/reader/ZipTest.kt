package live.bookworms.reader

import java.io.File
import java.io.IOException
import live.bookworms.reader.book.ByteSource
import live.bookworms.reader.book.FileBytes
import live.bookworms.reader.book.MemoryBytes
import live.bookworms.reader.book.Paths
import live.bookworms.reader.book.Zip
import live.bookworms.reader.book.ZipError
import org.junit.Assert.assertArrayEquals
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Assert.assertThrows
import org.junit.Assert.assertTrue
import org.junit.Test

class ZipTest {
    private class Counted(val data: ByteArray) : ByteSource {
        var asked = 0
        override val size get() = data.size.toLong()
        override fun read(from: Long, count: Int): ByteArray { asked += count; return MemoryBytes(data).read(from, count) }
    }

    private fun noise(count: Int) = ByteArray(count) { ((it * 7919) xor (it shr 5)).toByte() }

    @Test fun hrefsBecomePaths() {
        assertEquals("OEBPS/images/a b.png", Paths.resolve("../images/a%20b.png#x", "OEBPS/text/ch1.xhtml"))
        assertEquals("OEBPS/ch1.xhtml", Paths.normalize("./OEBPS//ch1.xhtml"))
        assertEquals("note-2", Paths.fragment("ch1.xhtml#note-2"))
        assertEquals("images/a.png", Paths.resolve("/images/a.png?x=1", "OEBPS/text/ch1.xhtml"))
        assertEquals("a.xhtml", Paths.resolve("../../../a.xhtml", "OEBPS/ch1.xhtml"))
        assertEquals("ch1.xhtml", Paths.resolve("ch1.xhtml", "content.opf"))
        // What isn't an escape stays as it is, the whole of it.
        assertEquals("100% é%20x", Paths.normalize("100% é%20x"))
        assertEquals("é", Paths.normalize("%C3%A9"))
        assertEquals("a%FFb%20c", Paths.normalize("a%FFb%20c"))
        assertEquals("p 1", Paths.fragment("x#p%201"))
        assertNull(Paths.fragment("x#"))
        assertNull(Paths.fragment("x"))
    }

    @Test fun readsOneEntryAtATime() {
        val words = "the lantern keeper ".repeat(4000).toByteArray()
        val page = noise(300_000)
        val source = Counted(zip(listOf("a/words.txt" to words, "a/page é.jpg" to page, "empty.txt" to ByteArray(0), "a/" to ByteArray(0)), stored = setOf("a/page é.jpg")))
        val zip = Zip(source)
        assertEquals(listOf("a/page é.jpg", "a/words.txt", "empty.txt"), zip.paths)
        val before = source.asked
        assertArrayEquals(words, zip.data("a/words.txt"))
        assertTrue(source.asked - before < 20_000)
        assertArrayEquals(page, zip.data("a/page%20é.jpg"))
        assertArrayEquals(ByteArray(0), zip.data("empty.txt"))
        assertArrayEquals(page.copyOf(32 shl 10), zip.start("a/page é.jpg"))
        assertArrayEquals(words.copyOf(32 shl 10), zip.start("a/words.txt"))
        assertThrows(ZipError::class.java) { zip.data("missing.txt") }
    }

    @Test fun aBrokenZipIsRefused() {
        fun refused(data: ByteArray) { assertThrows(ZipError::class.java) { Zip(MemoryBytes(data)) } }
        refused("hello".toByteArray())
        refused(ByteArray(0))
        val whole = zip(listOf("a.txt" to noise(5000)))
        refused(whole.copyOf(whole.size - 30))
        refused(whole.copyOf().also { for ((i, b) in listOf(0xF0, 0xFF, 0xFF, 0x7F).withIndex()) it[whole.size - 6 + i] = b.toByte() })
        refused(zip(listOf("only/" to ByteArray(0))))
    }

    /** Android's own zip reader refuses a whole book for one of these. */
    @Test fun strayEntriesDontSpoilABook() {
        val zip = Zip(MemoryBytes(zip(listOf("../x.txt" to "1".toByteArray(), "/y.txt" to "2".toByteArray(), "b//c.txt" to "3".toByteArray(), "b/c.txt" to "4".toByteArray()))))
        assertEquals(listOf("b/c.txt", "x.txt", "y.txt"), zip.paths)
        assertEquals("4", String(zip.data("b/c.txt")))
    }

    @Test fun damageInsideAnEntryIsItsOwn() {
        val words = "the lantern keeper ".repeat(400).toByteArray()
        val bytes = zip(listOf("a.txt" to words, "b.txt" to words))
        for (i in 40..60) bytes[i] = 0x55
        val zip = Zip(MemoryBytes(bytes))
        assertThrows(ZipError::class.java) { zip.data("a.txt") }
        assertArrayEquals(words, zip.data("b.txt"))
    }

    @Test fun aFileIsReadInPlace() {
        val file = File.createTempFile("zip", ".epub").apply { deleteOnExit(); writeBytes(zip(listOf("a.txt" to "hi".toByteArray()))) }
        FileBytes(file).use { assertEquals("hi", String(Zip(it).data("a.txt"))) }
        assertThrows(IOException::class.java) { FileBytes(File("/nowhere/x.epub")) }
    }
}
