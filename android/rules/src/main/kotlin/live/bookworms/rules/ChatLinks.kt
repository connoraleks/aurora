package live.bookworms.rules

/** The web addresses in a message (src/domain/chat.ts). Nothing in one is trusted. */
object ChatLinks {
    data class Part(val text: String, val isLink: Boolean)

    /** The book a message shares, and the [words] left beside its card. */
    data class Shared(val id: String, val words: String)

    private val ADDRESS = Regex("https?://[^\\s\\u00A0<>\"]+", RegexOption.IGNORE_CASE)

    /** The full stop or bracket after an address isn't part of it. */
    private val AFTER = ".,;:!?'\")]".toCharArray()

    /** Its words, with the addresses picked out. */
    fun parts(text: String): List<Part> = buildList {
        var at = 0
        for (match in ADDRESS.findAll(text)) {
            val found = match.value.trimEnd(*AFTER)
            if (hostOf(found) == null) continue
            if (match.range.first > at) add(Part(text.substring(at, match.range.first), false))
            add(Part(found, true))
            at = match.range.first + found.length
        }
        if (at < text.length) add(Part(text.substring(at), false))
    }

    private val NAMED = Regex("https?://([^/?#\\\\]*)(.*)", setOf(RegexOption.IGNORE_CASE, RegexOption.DOT_MATCHES_ALL))

    /** Letters, digits and hyphens with single dots between, or an address in numbers. */
    private val HOST = Regex("[\\p{L}\\p{N}_-]+(\\.[\\p{L}\\p{N}_-]+)*\\.?|\\[[0-9a-fA-F:.]+]")

    /** Where an address really leads, with a port that isn't the usual one, whatever is written before an "@". Null when it's no address. */
    private fun hostOf(address: String): String? {
        val (secure, whole) = address.startsWith("https", ignoreCase = true) to (NAMED.matchEntire(address) ?: return null).groupValues[1].substringAfterLast('@')
        val port = Regex(":(\\d*)$").find(whole)?.groupValues?.get(1)
        val host = if (port == null) whole else whole.dropLast(port.length + 1)
        if (!HOST.matches(host) || port != null && port.isNotEmpty() && (port.toIntOrNull() ?: return null) > 65_535) return null
        return host.lowercase() + if (port.isNullOrEmpty() || port.toInt() == (if (secure) 443 else 80)) "" else ":$port"
    }

    private val BOOK = Regex("/books/([^/?#]+)/?([?#].*)?", setOf(RegexOption.IGNORE_CASE, RegexOption.DOT_MATCHES_ALL))

    /** The book whose page an address opens on our website, or null for any other. */
    fun book(address: String): String? = if (hostOf(address) != "bookworms.live") null else BOOK.matchEntire(NAMED.matchEntire(address)!!.groupValues[2])?.groupValues?.get(1)?.let(WebLink::idOf)

    /** By the first link to one: a link that starts or ends the message goes, one in the middle of a sentence stays. */
    fun shared(text: String): Shared? {
        val parts = parts(text)
        for ((i, part) in parts.withIndex()) {
            val id = (if (part.isLink) book(part.text) else null) ?: continue
            val (before, after) = listOf(parts.take(i), parts.drop(i + 1)).map { some -> some.joinToString("") { it.text }.trim() }
            return Shared(id, if (before.isNotEmpty() && after.isNotEmpty()) text else before.ifEmpty { after })
        }
        return null
    }
}
