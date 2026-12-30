package live.bookworms.rules

import kotlin.math.abs

/** One word read from a picture, and where it stands on its row. */
data class PlayerWord(val text: String, val x0: Double, val x1: Double, val height: Double)

/** What a player's screen says. Every part of it is a guess the reader checks before saving. */
data class PlayerReading(
    val chapterTitle: String? = null,
    /** Which chapter of the book's list, when the title is one of them. */
    val chapterIndex: Int? = null,
    val chapterElapsed: Int? = null,
    val chapterLeft: Int? = null,
    val bookLeft: Int? = null,
    val speed: Double? = null,
)

/** Reads the words of an audiobook player's screenshot (src/domain/player-screenshot.ts, which says why). */
object PlayerText {
    private val CLOCK = Regex("""(\d{1,2}):(\d{2})(?::(\d{2}))?""")

    // Audible leaves out a part that is zero, and shows seconds when the minutes are: "6h 5s left".
    private val BOOK_LEFT = Regex(
        """(?:(\d+)\s*(?:h|hr|hrs|hours?)\b\.?\s*)?(?:(\d+)\s*(?:m|min|mins|minutes?)\b\.?\s*)?(?:(\d+)\s*(?:s|sec|secs|seconds?)\b\.?\s*)?left""",
        RegexOption.IGNORE_CASE,
    )
    private val CHAPTERISH = Regex(
        """^(?:\S{1,2}\s+)?[^\p{L}\p{N}]*((?:chapter|ch\.?|part|book|prologue|epilogue|introduction|preface|interlude|afterword|opening credits|end credits)\b.*)$""",
        RegexOption.IGNORE_CASE,
    )
    private val SPEED = Regex("""(?:^|\s|\()(\d(?:[.,]\d{1,2})?)\s*[x×](?![a-z0-9])""", RegexOption.IGNORE_CASE)
    private val GARBLED = Regex("""(\d{1,2}):([0-5])\D{1,3}""")
    private val DASHES = Regex("[—–−]")
    private val SPACES = Regex("""\s+""")
    private val LONE_MINUS = Regex("""(^|\s)-\s+(?=\d)""")
    private val ONLY_NUMBERS = Regex("""[\d:%]+""")
    private val FOUR_LETTERS = Regex("""\p{L}{4}""")

    private class Row(val line: String, val pieces: List<String>)
    private class Clock(val seconds: Int, val negative: Boolean, val line: Int)

    /** One row of words, with a tab where two stand well apart (more than twice their height). */
    fun rowText(words: List<PlayerWord>): String = buildString {
        words.forEachIndexed { i, word ->
            words.getOrNull(i - 1)?.let { before -> append(if (word.x0 - before.x1 > 2 * maxOf(word.height, before.height)) '\t' else ' ') }
            append(word.text)
        }
    }

    private fun clockSeconds(text: String): Int? {
        val (a, b, c) = CLOCK.matchEntire(text)?.destructured ?: return null
        if (b.toInt() >= 60 || (c.isNotEmpty() && c.toInt() >= 60)) return null
        // m:ss inside a chapter, h:mm:ss for a long one.
        return if (c.isEmpty()) a.toInt() * 60 + b.toInt() else a.toInt() * 3600 + b.toInt() * 60 + c.toInt()
    }

    /** The chapter part of a line, without the list icon a reader may see in front of it ("≡: Chapter 52"). */
    private fun chapterText(line: String): String? = CHAPTERISH.find(line)?.groupValues?.get(1)

    /** One kind of dash, single spaces, and Audible's "- 22:09" as "-22:09". */
    private fun tidy(text: String) = text.replace(DASHES, "-").replace(SPACES, " ").trim().replace(LONE_MINUS, "$1-")

    /** [text] has one row to a line, and a tab between things that stand apart on the same row. */
    fun read(text: String, chapters: List<Chapter> = emptyList()): PlayerReading {
        val rows = text.lines()
            .map { line -> Row(tidy(line), line.split("\t").map(::tidy).filter { it.isNotEmpty() }) }
            .filter { it.line.isNotEmpty() }

        var bookLeft: Int? = null
        var bookLeftLine = -1
        var speed: Double? = null
        val clocks = mutableListOf<Clock>()
        rows.forEachIndexed { i, row ->
            if (bookLeft == null) {
                BOOK_LEFT.findAll(row.line).firstNotNullOfOrNull(::timeLeft)?.let {
                    bookLeft = it
                    bookLeftLine = i
                }
            }
            if (speed == null) {
                speed = SPEED.find(row.line)?.groupValues?.get(1)?.replace(',', '.')?.toDouble()?.takeIf { it in 0.5..3.5 }
            }
            for (token in row.line.split(" ")) {
                val negative = token.startsWith("-")
                val bare = token.removePrefix("-")
                // The last digit can come out wrong ("-22:0ął"): the tens are enough to be within 5 seconds.
                val seconds = clockSeconds(bare)
                    ?: if (negative) GARBLED.matchEntire(bare)?.destructured?.let { (m, tens) -> m.toInt() * 60 + tens.toInt() * 10 + 5 } else null
                if (seconds != null) clocks += Clock(seconds, negative, i)
            }
        }

        // The time left in the chapter has the minus, and the time into it is the clock nearest to
        // that (the phone's own clock at the top is further away).
        val left = clocks.firstOrNull { it.negative }
        var chapterLeft = left?.seconds
        var chapterElapsed = left?.let {
            clocks.filterNot { it.negative }.minByOrNull { abs(it.line - left.line) }?.takeIf { abs(it.line - left.line) <= 2 }?.seconds
        }
        // No minus to be read: the times share a row with the book's time left, the one into the chapter first.
        if (chapterElapsed == null && bookLeftLine >= 0) {
            val row = clocks.filter { it.line == bookLeftLine && !it.negative }
            chapterElapsed = row.firstOrNull()?.seconds
            if (chapterLeft == null && row.size >= 2) chapterLeft = row.last().seconds
        }

        val known = knownChapter(rows, chapters)
        val title = known?.title
            ?: rows.firstNotNullOfOrNull { row -> row.pieces.firstNotNullOfOrNull(::chapterText) ?: chapterText(row.line) }?.take(200)
        return PlayerReading(title, known?.index, chapterElapsed, chapterLeft, bookLeft, speed)
    }

    private fun timeLeft(match: MatchResult): Int? {
        val parts = match.groupValues.drop(1)
        if (parts.all { it.isEmpty() }) return null
        val (h, m, s) = parts.map { if (it.isEmpty()) 0 else it.toIntOrNull() ?: return null }
        return (h * 3600L + m * 60L + s).takeIf { it <= Int.MAX_VALUE }?.toInt()
    }

    /** A line that is one of the book's chapters beats a line that only looks like a chapter. */
    private fun knownChapter(rows: List<Row>, chapters: List<Chapter>): Chapter? {
        if (chapters.isEmpty()) return null
        val byKey = HashMap<String, Chapter>()
        for (chapter in chapters) byKey.putIfAbsent(Chapters.key(chapter.title), chapter)
        fun titled(name: String) = chapters.firstOrNull { it.title.equals(name, ignoreCase = true) }
        fun known(piece: String, whole: Boolean): Chapter? {
            // A bare number is usually the battery or a time.
            if (ONLY_NUMBERS.matches(piece)) return null
            // Part of a row has to hold a word: a lone "II" there is the pause button.
            val exact = if (whole || FOUR_LETTERS.containsMatchIn(piece)) titled(piece) ?: titled(Chapters.name(piece)) else null
            return exact ?: chapterText(piece)?.let { byKey[Chapters.key(it)] }
        }
        return rows.firstNotNullOfOrNull { row -> known(row.line, whole = true) ?: row.pieces.firstNotNullOfOrNull { known(it, whole = false) } }
    }
}
