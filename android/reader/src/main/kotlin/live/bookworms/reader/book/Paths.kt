package live.bookworms.reader.book

import java.nio.ByteBuffer
import java.nio.charset.CharacterCodingException

/** Addresses inside a book. */
object Paths {
    /** `./OEBPS//a%20b.xhtml` is `OEBPS/a b.xhtml`. */
    fun normalize(path: String): String {
        val parts = ArrayList<String>()
        for (part in decoded(path).split('/')) when (part) {
            "", "." -> Unit
            ".." -> parts.removeLastOrNull()
            else -> parts += part
        }
        return parts.joinToString("/")
    }

    /** What an address in the file [base] leads to, without `#…` and `?…`. */
    fun resolve(href: String, base: String): String {
        val target = href.substring(0, href.indexOfAny(charArrayOf('#', '?')).let { if (it < 0) href.length else it })
        if (target.startsWith("/")) return normalize(target)
        return normalize(base.split('/').filter { it.isNotEmpty() }.dropLast(1).joinToString("/") + "/" + target)
    }

    /** What is behind the `#`. */
    fun fragment(href: String): String? = href.substringAfter('#', "").takeIf { it.isNotEmpty() }?.let(::decoded)

    /** With `%20` and its like as the letters they are, or as it was when one of them isn't one. */
    private fun decoded(text: String): String {
        if ('%' !in text) return text
        val bytes = text.toByteArray()
        val out = ByteBuffer.allocate(bytes.size)
        var i = 0
        while (i < bytes.size) {
            if (bytes[i] != '%'.code.toByte()) { out.put(bytes[i++]); continue }
            val high = digit(bytes, i + 1)
            val low = digit(bytes, i + 2)
            if (high < 0 || low < 0) return text
            out.put((high * 16 + low).toByte())
            i += 3
        }
        out.flip()
        return try { Charsets.UTF_8.newDecoder().decode(out).toString() } catch (_: CharacterCodingException) { text }
    }

    private fun digit(bytes: ByteArray, at: Int) = if (at < bytes.size) Character.digit(bytes[at].toInt(), 16) else -1
}
