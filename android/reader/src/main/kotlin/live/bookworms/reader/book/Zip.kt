package live.bookworms.reader.book

import java.io.ByteArrayOutputStream
import java.io.IOException
import java.nio.ByteBuffer
import java.nio.charset.CharacterCodingException
import java.util.zip.DataFormatException
import java.util.zip.Inflater

class ZipError(what: String) : IOException(what)

/**
 * Reads a zip an entry at a time: its list first, then only the stretch each entry is in. Not the
 * phone's own reader, which can refuse a whole book for one oddly named file in it.
 */
class Zip(private val source: ByteSource) {
    private class Entry(val nameLength: Int, val method: Int, val locked: Boolean, val packed: Long, val unpacked: Long, val start: Long)

    private companion object {
        /** More than any picture, typeface or chapter has, so no file can fill a phone's memory. */
        const val MOST = 32L shl 20
        const val MOST_WORDS = 16L shl 20
        const val FAR = 0xFFFFFFFFL
    }

    private val entries = LinkedHashMap<String, Entry>()
    val paths: List<String> get() = entries.keys.sorted()

    init {
        val (start, length) = find()
        val list = source.read(start, length.toInt())
        var at = 0
        while (at + 46 <= list.size && list.number(at, 4) == 0x02014B50L) {
            val name = list.number(at + 28, 2).toInt()
            val extra = list.number(at + 30, 2).toInt()
            if (at + 46 + name + extra > list.size) throw ZipError("its list is cut off")
            val path = text(list, at + 46, name)
            val sizes = longArrayOf(list.number(at + 24, 4), list.number(at + 20, 4), list.number(at + 42, 4))
            widen(sizes, list, at + 46 + name, extra)
            if (!path.endsWith("/") && sizes.all { it >= 0 }) {
                entries[Paths.normalize(path)] = Entry(name, list.number(at + 10, 2).toInt(), list.number(at + 8, 2).toInt() and 1 != 0, sizes[1], sizes[0], sizes[2])
            }
            at += 46 + name + extra + list.number(at + 32, 2).toInt()
        }
        if (entries.isEmpty()) throw ZipError("nothing in it")
    }

    /** Where its list is: said at the very end, with room for a comment after it. */
    private fun find(): Pair<Long, Long> {
        val size = source.size
        val tail = source.read(maxOf(0, size - 66_000), minOf(size, 66_000).toInt())
        var at = tail.size - 22
        while (at >= 0 && tail.number(at, 4) != 0x06054B50L) at--
        if (at < 0) throw ZipError("not a zip")
        var length = tail.number(at + 12, 4)
        var start = tail.number(at + 16, 4)
        // One of 4 GB or more says it in a record of its own just before.
        if ((start == FAR || length == FAR || tail.number(at + 10, 2) == 0xFFFFL) && at >= 20 && tail.number(at - 20, 4) == 0x07064B50L) {
            val far = tail.number(at - 12, 8)
            if (far !in 0..size - 56) throw ZipError("its list is nowhere")
            val record = source.read(far, 56)
            if (record.number(0, 4) != 0x06064B50L) throw ZipError("its list is nowhere")
            length = record.number(40, 8)
            start = record.number(48, 8)
        }
        if (start !in 0..size || length !in 0..minOf(size - start, MOST)) throw ZipError("its list is nowhere")
        return start to length
    }

    /** Names are UTF-8, or in the letters of whoever packed it. Then any one-byte reading does, as long as it is always the same. */
    private fun text(bytes: ByteArray, from: Int, count: Int): String = try {
        Charsets.UTF_8.newDecoder().decode(ByteBuffer.wrap(bytes, from, count)).toString()
    } catch (_: CharacterCodingException) {
        String(bytes, from, count, Charsets.ISO_8859_1)
    }

    /** The sizes that didn't fit in four bytes, in the order the zip64 field has them. */
    private fun widen(sizes: LongArray, list: ByteArray, from: Int, count: Int) {
        if (sizes.none { it == FAR }) return
        var at = from
        while (at + 4 <= from + count) {
            val length = list.number(at + 2, 2).toInt()
            if (list.number(at, 2) == 1L) {
                var field = at + 4
                for (i in sizes.indices) if (sizes[i] == FAR && field + 8 <= minOf(from + count, at + 4 + length)) {
                    sizes[i] = list.number(field, 8)
                    field += 8
                }
                return
            }
            at += 4 + length
        }
    }

    operator fun contains(path: String): Boolean = Paths.normalize(path) in entries

    fun data(path: String): ByteArray {
        val entry = entry(path)
        return unpacked(entry, entry.packed, entry.unpacked.toInt())
    }

    /** A file of markup or styles, which takes several times its size to read. */
    fun words(path: String): ByteArray = if (entry(path).unpacked > MOST_WORDS) throw ZipError("too much") else data(path)

    /** The first 32 KB, for what a picture's own header says. */
    fun start(path: String, count: Int = 32 shl 10): ByteArray {
        val entry = entry(path)
        // Pictures hardly get smaller in a zip, so twice as many are more than enough.
        return if (entry.unpacked <= count) data(path) else unpacked(entry, minOf(entry.packed, count * 2L), count)
    }

    private fun entry(path: String): Entry =
        entries[Paths.normalize(path)]?.takeIf { !it.locked && it.packed <= MOST && it.unpacked <= MOST } ?: throw ZipError("missing")

    private fun unpacked(entry: Entry, count: Long, size: Int): ByteArray {
        val packed = packed(entry, count.toInt())
        return when {
            entry.method == 0 && packed.size >= size -> if (packed.size == size) packed else packed.copyOf(size)
            entry.method == 8 -> inflated(packed, size)
            else -> throw ZipError("packed in a way nobody reads")
        }
    }

    private fun packed(entry: Entry, count: Int): ByteArray {
        // Its name is said again in front, with an extra field that can differ. Read together, as
        // each reading can be a trip to where the book is.
        if (entry.start + 30 > source.size) throw ZipError("past the end")
        val stretch = source.read(entry.start, minOf(source.size - entry.start, 30L + entry.nameLength + 64 + count).toInt())
        if (stretch.number(0, 4) != 0x04034B50L) throw ZipError("not where it should be")
        val front = 30 + stretch.number(26, 2).toInt() + stretch.number(28, 2).toInt()
        if (entry.start + front + count > source.size) throw ZipError("past the end")
        if (front + count <= stretch.size) return stretch.copyOfRange(front, front + count)
        return source.read(entry.start + front, count)
    }

    private fun inflated(packed: ByteArray, size: Int): ByteArray {
        if (size == 0) return ByteArray(0)
        val inflater = Inflater(true)
        try {
            // One byte more than there is: some versions want to see past the end.
            inflater.setInput(packed.copyOf(packed.size + 1))
            // Grows with what really comes, whatever the list says.
            val out = ByteArrayOutputStream(minOf(size, 4 shl 20))
            val piece = ByteArray(minOf(size, 64 shl 10))
            while (out.size() < size) {
                val n = inflater.inflate(piece, 0, minOf(piece.size, size - out.size()))
                if (n == 0) throw ZipError("less than it says")
                out.write(piece, 0, n)
            }
            return out.toByteArray()
        } catch (_: DataFormatException) {
            throw ZipError("damaged")
        } finally {
            inflater.end()
        }
    }
}

/** A number of this many bytes, the smallest first. Zero past the end. */
private fun ByteArray.number(at: Int, count: Int): Long {
    if (at < 0 || at + count > size) return 0
    var value = 0L
    for (i in count - 1 downTo 0) value = value shl 8 or (this[at + i].toLong() and 0xFF)
    return value
}
