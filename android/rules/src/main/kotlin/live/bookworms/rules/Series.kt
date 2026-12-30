package live.bookworms.rules

/** What a copy knows about its series: the reader's own pick, the catalog's, and the title. */
data class SeriesSource(
    val title: String,
    val subtitle: String? = null,
    val authors: List<String> = emptyList(),
    val bookSeries: String? = null,
    val bookPosition: Double? = null,
    val bookCount: Int? = null,
    /** The reader's own series for this copy. Null follows the book, and "" means "not in a series". */
    val ownSeries: String? = null,
    val ownPosition: Double? = null,
    /** The series this book is named after, worked out over the whole library ([Series.byTitle]). */
    val titleSeries: TitleSeries? = null,
)

/** The series a book joins because it carries the series' name. */
data class TitleSeries(val name: String, val position: Double?, val count: Int? = null)

data class SeriesPlacement(
    /** Names that differ only in "The" or "Series" have the same key. */
    val key: String,
    val name: String,
    val position: Double?,
    /** How many books the series has, when the catalog knows. */
    val count: Int?,
    /** From the reader or the catalog, not guessed from a title. */
    val confirmed: Boolean,
)

/** What saving Edit details does to a copy's series. */
sealed interface SeriesEdit {
    data object Unchanged : SeriesEdit

    /** Null follows the book again, and "" takes the copy out of any series. */
    data class Save(val name: String?, val position: Double?) : SeriesEdit
    data class Problem(val words: String) : SeriesEdit
}

/** Which series a book belongs to (src/domain/series-shelf.ts, which says why, and seriesHint in discovery.ts). */
object Series {
    private val WORD_NUMBERS = listOf(
        listOf("one", "two", "three", "four", "five", "six", "seven", "eight", "nine", "ten"),
        listOf("first", "second", "third", "fourth", "fifth", "sixth", "seventh", "eighth", "ninth", "tenth"),
    ).flatMap { words -> words.mapIndexed { index, word -> word to index + 1 } }.toMap()

    // "(The Stormlight Archive, #2)"
    private val IN_BRACKETS = Regex("""\(([^()]+?),?\s*#\s*(\d{1,3})(?:\.\d+)?\)""")

    // "The Stormlight Archive, Book 2"
    private val NAME_BOOK = Regex("""(?:^|[,:(]\s*)([^,:()]+?),?\s+(?:book|volume|vol\.?|part)\s+(\d{1,3}|[a-z]+)\b""", RegexOption.IGNORE_CASE)

    // "Book Two of the Wheel of Time"
    private val BOOK_OF_NAME = Regex("""\b(?:book|volume|vol\.?|part)\s+(\d{1,3}|[a-z]+)\s+(?:of|in)\s+(?:the\s+)?([^,:()]+)""", RegexOption.IGNORE_CASE)

    // "Mistborn #3"
    private val NAME_NUMBER = Regex("""^([^#]+?)\s+#\s*(\d{1,3})\b""")

    private val SPACES = Regex("""\s+""")
    private val ARTICLE = Regex("""^(the|a|an)\s+""")
    private val SERIES_WORD = Regex("""\b(series|saga|trilogy|cycle|chronicles?|sequence|duology|quartet)\b""")
    private val NOT_A_LETTER = Regex("""[^\p{L}\p{N}]+""")

    private const val MAX_NAME = 120
    private const val NO_NAME = "Give the series a name, or clear its number too."
    private const val LONG_NAME = "Keep the series name under $MAX_NAME characters."
    private const val BAD_NUMBER = "The number should be like 1, 2 or 2.5."

    /** "The Stormlight Archive Series" is "stormlightarchive". */
    fun key(name: String): String = name.lowercase().replace(ARTICLE, "").replace(SERIES_WORD, "").replace(NOT_A_LETTER, "")

    /** "2", or "2.5" for a book between two others. */
    fun number(position: Double): String = if (position % 1 == 0.0) position.toLong().toString() else position.toString()

    /** "Book 3 of 9 in Sherlock Holmes", "Book 2.5 in Discworld" (describeSeries in hardcover.ts). */
    fun line(name: String?, position: Double?, count: Int?): String? = when {
        name.isNullOrEmpty() -> null
        position == null || position <= 0 -> "Part of $name"
        count != null && count > 0 && position % 1 == 0.0 && position <= count -> "Book ${number(position)} of $count in $name"
        else -> "Book ${number(position)} in $name"
    }

    private fun wordOrDigits(text: String): Int? = (text.toIntOrNull() ?: WORD_NUMBERS[text.lowercase()])?.takeIf { it > 0 }

    /** The series and number a title or subtitle says it has. The name can be missing. */
    private fun hint(title: String, subtitle: String?): Pair<String?, Int>? {
        fun named(name: String) = name.trim().ifEmpty { null }
        for (text in listOf(title, subtitle.orEmpty())) {
            if (text.isEmpty()) continue
            IN_BRACKETS.find(text)?.destructured?.let { (name, number) -> return name.trim() to number.toInt() }
            NAME_BOOK.find(text)?.destructured?.let { (name, number) -> wordOrDigits(number)?.let { return named(name) to it } }
            BOOK_OF_NAME.find(text)?.destructured?.let { (number, name) -> wordOrDigits(number)?.let { return named(name) to it } }
            NAME_NUMBER.find(text)?.destructured?.let { (name, number) -> return name.trim() to number.toInt() }
        }
        return null
    }

    /** What most of the books of each series are, the first by name when tied. A catalog often files one book differently. [books] are a series' key and a genre each. */
    fun genres(books: List<Pair<String?, String?>>): Map<String, String> = books.mapNotNull { (key, genre) -> if (key.isNullOrEmpty() || genre.isNullOrEmpty()) null else key to genre }
        .groupBy({ it.first }) { it.second }.mapValues { (_, genres) -> genres.groupingBy { it }.eachCount().minWith(compareBy({ -it.value }, { it.key })).key }

    fun of(source: SeriesSource): SeriesPlacement? {
        val named = source.titleSeries.takeIf { source.ownSeries == null }
        if (named != null) {
            val key = key(named.name)
            if (key.isNotEmpty()) return SeriesPlacement(key, named.name, named.position, named.count, confirmed = false)
        }
        return stated(source)
    }

    /** The series the copy would show without the reader's own pick. */
    fun ofBook(source: SeriesSource): SeriesPlacement? = of(source.copy(ownSeries = null, ownPosition = null))

    /** What a book says by itself: the reader's pick, the catalog, then its title. */
    internal fun stated(source: SeriesSource): SeriesPlacement? {
        fun Double?.counts() = this?.takeIf { it > 0 }
        val catalog = source.bookSeries?.trim()?.ifEmpty { null }
        source.ownSeries?.let { own ->
            val name = own.trim()
            val key = key(name)
            if (key.isEmpty()) return null
            val same = catalog != null && key(catalog) == key
            return SeriesPlacement(
                key,
                name,
                source.ownPosition.counts() ?: if (same) source.bookPosition.counts() else null,
                if (same) source.bookCount else null,
                confirmed = true,
            )
        }
        catalog?.let { name ->
            val key = key(name)
            if (key.isNotEmpty()) return SeriesPlacement(key, name, source.bookPosition.counts(), source.bookCount, confirmed = true)
        }
        val (name, position) = hint(source.title, source.subtitle) ?: return null
        val key = name?.let(::key)?.ifEmpty { null } ?: return null
        return SeriesPlacement(key, name, position.toDouble(), null, confirmed = false)
    }

    private class Filed(val id: String, val source: SeriesSource, val placement: SeriesPlacement)

    /**
     * Books that belong to a series because they carry its name: "The Three-Body Problem" next to
     * "The Dark Forest (The Three-Body Problem Series, 2)". By the copy's id.
     */
    fun byTitle(library: Map<String, SeriesSource>): Map<String, TitleSeries> {
        val filed = library.mapNotNull { (id, source) -> stated(source)?.let { Filed(id, source, it) } }
        val groups = filed.groupBy { it.placement.key }
        val placements = filed.associate { it.id to it.placement }
        fun authors(source: SeriesSource) = source.authors.map { it.trim().lowercase() }.filter { it.isNotEmpty() }

        val found = LinkedHashMap<String, TitleSeries>()
        for ((id, source) in library) {
            if (source.ownSeries != null) continue
            val key = key(source.title)
            val members = groups[key].takeIf { key.isNotEmpty() } ?: continue
            val placement = placements[id]
            if (placement?.key == key) continue
            val mine = authors(source)
            if (members.none { member -> authors(member.source).any { it in mine } }) continue
            val name = (members.firstOrNull { it.placement.confirmed } ?: members.first()).placement.name
            val together = placement?.let { groups[it.key] }.orEmpty()
            if (placement != null && together.size > 1) {
                if (!sameSeries(placement, together, members)) continue
                val count = together.maxOf { it.placement.count ?: 0 }.takeIf { it > 0 }
                for (book in together) found[book.id] = TitleSeries(name, book.placement.position, count)
                continue
            }
            found[id] = TitleSeries(name, if (members.any { it.placement.position == 1.0 }) null else 1.0)
        }
        return found
    }

    /**
     * Whether the series a book is filed in is the one named after it, under another name: it's
     * the first there, everything has its own number, and no number is taken twice.
     */
    private fun sameSeries(first: SeriesPlacement, filed: List<Filed>, members: List<Filed>): Boolean {
        if (first.position != 1.0 || filed.any { it.placement.position == null || it.source.ownSeries != null }) return false
        val numbers = (filed + members).mapNotNull { it.placement.position }
        return numbers.toSet().size == numbers.size
    }

    /**
     * What saving a typed series does. Only a series that was changed is written, so saving a genre
     * never turns a guess from the title into the reader's own pick.
     */
    fun edit(source: SeriesSource, name: String, position: String): SeriesEdit {
        val typedName = name.trim().replace(SPACES, " ")
        val typedPosition = position.typed().removePrefix("#").replace(',', '.').replace('٫', '.')
        fun says(placement: SeriesPlacement?) =
            typedName == placement?.name.orEmpty() && typedPosition == placement?.position?.let(::number).orEmpty()
        if (says(of(source))) return SeriesEdit.Unchanged
        if (says(ofBook(source))) return SeriesEdit.Save(null, null)
        if (typedName.isEmpty()) return if (typedPosition.isEmpty()) SeriesEdit.Save("", null) else SeriesEdit.Problem(NO_NAME)
        if (typedName.length > MAX_NAME) return SeriesEdit.Problem(LONG_NAME)
        if (typedPosition.isEmpty()) return SeriesEdit.Save(typedName, null)
        val number = typedPosition.takeIf { text -> text.all { it in '0'..'9' || it == '.' } }?.toDoubleOrNull()
        if (number == null || number <= 0 || number >= 10_000) return SeriesEdit.Problem(BAD_NUMBER)
        return SeriesEdit.Save(typedName, Math.round(number * 100) / 100.0)
    }
}
