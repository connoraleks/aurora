package live.bookworms.reader.book

/** White space as Swift counts it. Kotlin's own answer differs by a few control characters. */
internal fun Char.isSpace(): Boolean = when (this) {
    in '\u0009'..'\u000D', ' ', '\u0085', '\u00A0', '\u1680', in '\u2000'..'\u200A', '\u2028', '\u2029', '\u202F', '\u205F', '\u3000' -> true
    else -> false
}

internal fun String.words(): List<String> {
    val found = ArrayList<String>()
    var start = -1
    for (i in indices) {
        if (this[i].isSpace()) {
            if (start >= 0) found += substring(start, i)
            start = -1
        } else if (start < 0) start = i
    }
    if (start >= 0) found += substring(start)
    return found
}

/** Without white space at its ends, and one space between words. */
internal fun String.collapsed(): String = words().joinToString(" ")

internal fun String.trimmed(): String = trim { it.isSpace() }
