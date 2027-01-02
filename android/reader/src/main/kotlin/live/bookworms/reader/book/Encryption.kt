package live.bookworms.reader.book

import java.security.MessageDigest

/** The two ways publishers scramble the start of a font, which anybody with the book can undo. */
enum class FontLock(val algorithm: String, private val length: Int) {
    IDPF("http://www.idpf.org/2008/embedding", 1040),
    ADOBE("http://ns.adobe.com/pdf/enc#RC", 1024);

    /** Made of the book's identifier. */
    fun key(identifier: String): ByteArray = when (this) {
        IDPF -> MessageDigest.getInstance("SHA-1").digest(identifier.filter { it !in " \t\r\n" }.toByteArray())
        ADOBE -> identifier.lowercase().removePrefix("urn:uuid:").filter { it in '0'..'9' || it in 'a'..'f' }
            .chunked(2).filter { it.length == 2 }.take(16).map { it.toInt(16).toByte() }.toByteArray()
    }

    /** Scrambled or unscrambled: the same step. */
    fun turn(data: ByteArray, key: ByteArray): ByteArray {
        if (key.isEmpty()) return data
        return data.copyOf().also { for (i in 0 until minOf(length, it.size)) it[i] = (it[i].toInt() xor key[i % key.size].toInt()).toByte() }
    }
}

/** What META-INF/encryption.xml says: which fonts are only scrambled, and whether anything is really locked. */
class Encryption(val fonts: Map<String, FontLock>, val isProtected: Boolean) {
    companion object {
        val NONE = Encryption(emptyMap(), false)

        fun parse(data: ByteArray): Encryption {
            val fonts = HashMap<String, FontLock>()
            var locked = false
            for (item in Xml.parseLenient(data).descendants()) if (item.name == "encrypteddata") {
                val algorithm = item.first { it.name == "encryptionmethod" }?.attribute("algorithm")
                val lock = FontLock.entries.firstOrNull { it.algorithm == algorithm }
                if (lock == null) locked = true
                else item.first { it.name == "cipherreference" }?.attribute("uri")?.let { fonts[Paths.normalize(it)] = lock }
            }
            return Encryption(fonts, locked)
        }
    }
}
