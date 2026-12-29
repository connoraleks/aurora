package live.bookworms.rules

/** One of your tags, with how many books carry it. */
data class TagCount(val tag: String, val books: Int)

/** Your tags: each copy's own in the order you added them, and every tag you use, the most used first. */
data class TagIndex(val byBook: Map<String, List<String>> = emptyMap(), val all: List<TagCount> = emptyList()) {
    fun on(id: String): List<String> = byBook[id].orEmpty()

    /** The copies that carry it, in any spelling. */
    fun books(tag: String): Set<String> = BookTags.key(tag).let { key -> byBook.filterValues { tags -> tags.any { BookTags.key(it) == key } }.keys }

    /** With a tag put on a copy or taken off it. */
    fun with(id: String, tag: String, on: Boolean): TagIndex {
        val key = BookTags.key(tag)
        val has = on(id)
        val tags = when {
            !on -> has.filter { BookTags.key(it) != key }
            has.any { BookTags.key(it) == key } -> has
            else -> has + tag
        }
        return BookTags.index(byBook + (id to tags))
    }
}

/** Your own short labels on a copy, which only you see (src/domain/book-tags.ts; the database checks the same rules). */
object BookTags {
    const val MAX = 24
    const val PER_BOOK = 10

    private fun tidy(text: String): String = text.map { if (it == ',' || it.isWhitespace()) ' ' else it }.joinToString("").split(' ').filter { it.isNotEmpty() }.joinToString(" ")

    private fun length(text: String) = text.codePointCount(0, text.length)

    /** As it's kept: one line without commas, 24 characters at most as the database counts them. */
    fun clean(text: String): String = tidy(text).let { if (length(it) > MAX) it.substring(0, it.offsetByCodePoints(0, MAX)).trimEnd() else it }

    /** For a note while typing, so that nothing is cut under your fingers. */
    fun tooLong(typed: String): Boolean = length(tidy(typed)) > MAX

    /** What two spellings of one tag share. */
    fun key(tag: String): String = clean(tag).lowercase()

    /** Why it can't go on a book that has these, or null when it can. */
    fun problem(typed: String, onBook: List<String>): String? {
        val key = key(typed)
        return when {
            key.isEmpty() -> "Type a tag first."
            onBook.any { key(it) == key } -> "This book already has that tag."
            onBook.size >= PER_BOOK -> "A book can have up to $PER_BOOK tags."
            else -> null
        }
    }

    /** Spellings that differ only in capitals are one tag, shown the way most books spell it. */
    fun index(raw: Map<String, List<String>>): TagIndex {
        val byBook = raw.mapValues { (_, tags) -> tags.map(::clean).filter { it.isNotEmpty() } }.filterValues { it.isNotEmpty() }
        val all = byBook.values.flatten().groupBy(::key).values.map { spelled ->
            val ways = spelled.groupingBy { it }.eachCount()
            TagCount(ways.keys.sortedWith(compareByDescending<String> { ways.getValue(it) }.then(Sorting::compare)).first(), spelled.size)
        }
        return TagIndex(byBook, all.sortedByText(compareByDescending { it.books }) { it.tag })
    }

    /** The spelling you already use, so that "beach" typed on a second book joins "Beach". */
    fun knownSpelling(all: List<TagCount>, typed: String): String = clean(typed).let { tag -> all.find { key(it.tag) == key(tag) }?.tag ?: tag }

    /** Tags of yours a book doesn't have, narrowed by what's typed. */
    fun suggestions(all: List<TagCount>, onBook: List<String>, typed: String = "", limit: Int = 8): List<String> {
        val has = onBook.map(::key).toSet()
        val start = key(typed)
        return all.map { it.tag }.filter { key(it) !in has && start in key(it) }.take(limit)
    }

    fun line(tags: List<String>): String = tags.joinToString(", ").ifEmpty { "Add a tag" }
}
