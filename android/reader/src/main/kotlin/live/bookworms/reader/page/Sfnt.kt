package live.bookworms.reader.page

import java.io.ByteArrayOutputStream
import java.io.DataOutputStream
import java.util.zip.DataFormatException
import java.util.zip.Inflater

/** What Android doesn't tell of a font file, or can't open by itself. */
internal object Sfnt {
    private fun ByteArray.u16(at: Int) = if (at < 0 || at + 2 > size) 0 else (this[at].toInt() and 0xFF shl 8) or (this[at + 1].toInt() and 0xFF)
    private fun ByteArray.u32(at: Int) = (u16(at).toLong() shl 16 or u16(at + 2).toLong()).coerceAtMost(Int.MAX_VALUE.toLong()).toInt()
    private fun ByteArray.tag(at: Int) = if (at < 0 || at + 4 > size) "" else String(this, at, 4, Charsets.ISO_8859_1)

    /** Whether it has small capitals of its own. */
    fun hasSmallCaps(font: ByteArray): Boolean {
        val start = if (font.tag(0) == "ttcf") font.u32(12) else 0
        val glyphs = (0 until font.u16(start + 4)).map { start + 12 + it * 16 }.firstOrNull { font.tag(it) == "GSUB" }?.let { font.u32(it + 8) } ?: return false
        val features = glyphs + font.u16(glyphs + 6)
        return (0 until font.u16(features)).any { font.tag(features + 2 + it * 6) == "smcp" }
    }

    /** A web font (WOFF) as the plain font in it. Anything else as it is, and null for a damaged one. */
    fun plain(font: ByteArray): ByteArray? {
        if (font.tag(0) != "wOFF") return font
        val count = font.u16(12)
        if (44 + count * 20 > font.size) return null
        var all = 0L
        val tables = (0 until count).map { i ->
            val at = 44 + i * 20
            val (from, packed, size) = Triple(font.u32(at + 4), font.u32(at + 8), font.u32(at + 12))
            if (from > font.size - packed || packed > size) return null
            all += size
            if (all > MOST) return null
            val data = font.copyOfRange(from, from + packed)
            Triple(font.copyOfRange(at, at + 4), font.copyOfRange(at + 16, at + 20), if (packed == size) data else unpacked(data, size) ?: return null)
        }
        val out = ByteArrayOutputStream()
        val to = DataOutputStream(out)
        to.write(font, 4, 4)
        to.writeShort(count)
        val power = if (count == 0) 0 else 31 - Integer.numberOfLeadingZeros(count)
        to.writeShort(16 shl power)
        to.writeShort(power)
        to.writeShort(count * 16 - (16 shl power))
        var at = 12 + count * 16
        for ((tag, sum, data) in tables) {
            to.write(tag)
            to.write(sum)
            to.writeInt(at)
            to.writeInt(data.size)
            at += data.size + 3 and 3.inv()
        }
        for ((_, _, data) in tables) {
            to.write(data)
            repeat(-data.size and 3) { to.write(0) }
        }
        return out.toByteArray()
    }

    private const val MOST = 64 shl 20

    private fun unpacked(data: ByteArray, size: Int): ByteArray? {
        val inflater = Inflater()
        return try {
            inflater.setInput(data)
            ByteArray(size).takeIf { inflater.inflate(it) == size }
        } catch (_: DataFormatException) {
            null
        } finally {
            inflater.end()
        }
    }
}
