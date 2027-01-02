package live.bookworms.reader.place

import kotlinx.serialization.SerializationException
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.buildJsonObject
import kotlinx.serialization.json.contentOrNull
import kotlinx.serialization.json.doubleOrNull
import kotlinx.serialization.json.put
import live.bookworms.reader.book.Book

/** A place in a book: which file of the reading order, and how far into its canonical text. The same on every screen and phone. */
data class Position(val index: Int, val offset: Int, val href: String? = null) {
    /** As it is saved, the iPhone's way. */
    fun encoded(): String = buildJsonObject {
        if (href != null) put("href", href)
        put("index", index)
        put("offset", offset)
        put("v", 2)
    }.toString()

    companion object {
        /** A saved place, where it is in this book. Null for anything else. */
        fun decode(text: String, book: Book): Position? {
            val saved = try { Json.parseToJsonElement(text) as? JsonObject } catch (_: SerializationException) { null } ?: return null
            fun number(name: String) = (saved[name] as? JsonPrimitive)?.takeIf { !it.isString }?.doubleOrNull?.takeIf { it % 1 == 0.0 && it in -1e9..1e9 }?.toInt()
            if (number("v") != 2) return null
            val offset = number("offset") ?: return null
            val index = (saved["href"] as? JsonPrimitive)?.contentOrNull?.let(book::indexOf) ?: number("index") ?: return null
            return Position(index, maxOf(0, offset), book.readingOrder.getOrNull(index)?.href ?: return null)
        }
    }
}
