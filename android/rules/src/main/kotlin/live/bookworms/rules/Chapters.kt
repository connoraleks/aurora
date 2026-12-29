package live.bookworms.rules

import java.text.Normalizer
import kotlin.math.abs
import kotlinx.serialization.Serializable

/** Where a chapter starts in the text, as a percent of the book. */
@Serializable
data class TextChapter(val title: String, val startPercent: Double)

/** Where a chapter starts in the audiobook. */
@Serializable
data class AudioChapter(val title: String, val startSeconds: Double)

/** One entry in the list readers pick from, with its place in the audiobook when that's known. */
data class Chapter(
    val index: Int,
    val title: String,
    val startPercent: Double,
    val endPercent: Double,
    val audioStart: Double?,
    val audioEnd: Double?,
)

/** The time a player shows for a chapter: how far in, or how much is left. */
sealed interface ChapterTime {
    data class Elapsed(val seconds: Double) : ChapterTime
    data class Left(val seconds: Double) : ChapterTime
}

/**
 * Chapters as the common language between formats (src/domain/chapters.ts, which says why): the
 * text list and the audiobook's list are matched by title, so "Chapter 12, 14:03 in" and "page
 * 210" are the same spot.
 */
object Chapters {
    private val NUMBER_WORDS = listOf(
        "zero", "one", "two", "three", "four", "five", "six", "seven", "eight", "nine", "ten", "eleven", "twelve",
        "thirteen", "fourteen", "fifteen", "sixteen", "seventeen", "eighteen", "nineteen",
    ).withIndex().associate { (number, word) -> word to number }
    private val TENS = listOf("twenty", "thirty", "forty", "fifty", "sixty", "seventy", "eighty", "ninety")
        .withIndex().associate { (index, word) -> word to (index + 2) * 10 }
    private val ROMAN = mapOf('i' to 1, 'v' to 5, 'x' to 10, 'l' to 50, 'c' to 100)

    private val ACCENTS = Regex("[\\u0300-\\u036f]")
    private val NOT_A_WORD = Regex("""[^a-z0-9\s-]""")
    private val SPACES = Regex("""\s+""")
    private val PREFIXED = Regex("""^(?:chapter|ch|chap)\s+(.+)$""")
    private val DIGITS = Regex("""^(\d+)\b""")

    private fun numberInWords(words: String): Int? {
        val parts = words.split(' ', '-').filter { it.isNotEmpty() }
        return when (parts.size) {
            1 -> NUMBER_WORDS[parts[0]] ?: TENS[parts[0]]
            2 -> {
                val tens = TENS[parts[0]]
                val ones = NUMBER_WORDS[parts[1]]?.takeIf { it < 10 }
                if (tens != null && ones != null) tens + ones else null
            }
            else -> null
        }
    }

    private fun numberInRoman(text: String): Int? {
        val values = text.map { ROMAN[it] ?: return null }
        return values.indices.sumOf { i -> if (values[i] < (values.getOrNull(i + 1) ?: 0)) -values[i] else values[i] }.takeIf { it > 0 }
    }

    /**
     * A key the same chapter gets in a book's contents and in Audible's list: "Chapter 12", "12",
     * "CHAPTER TWELVE" and "12. The Storm" are all "ch:12". Anything else is its lower-cased words.
     */
    fun key(title: String): String {
        val plain = Normalizer.normalize(title.lowercase(), Normalizer.Form.NFKD)
            .replace(ACCENTS, "").replace(NOT_A_WORD, " ").replace(SPACES, " ").trim()
        val prefixed = PREFIXED.find(plain)?.groupValues?.get(1)
        val rest = prefixed ?: plain
        DIGITS.find(rest)?.let { return "ch:${it.groupValues[1].trimStart('0').ifEmpty { "0" }}" }
        if (prefixed == null) return numberInWords(plain)?.let { "ch:$it" } ?: plain
        val words = rest.split(" ")
        val number = numberInWords(words.take(2).joinToString(" ")) ?: numberInWords(words[0]) ?: numberInRoman(words[0])
        return number?.let { "ch:$it" } ?: plain
    }

    /** For each text chapter, its audio chapter or -1. A match only counts after the one before it. */
    private fun match(text: List<TextChapter>, audio: List<AudioChapter>): List<Int> {
        val keys = audio.map { key(it.title) }
        var from = 0
        return text.map { chapter ->
            val key = key(chapter.title)
            val found = (from until keys.size).firstOrNull { keys[it] == key } ?: return@map -1
            from = found + 1
            found
        }
    }

    /**
     * The list readers pick from. The text list wins when there is one, with audio times where
     * titles match. Without one the audio list stands in, placed by time.
     */
    fun merge(text: List<TextChapter>, audio: List<AudioChapter>, audioSeconds: Double?): List<Chapter> {
        val length = audioSeconds?.takeIf { it > 0 }
        fun audioEnd(j: Int) = audio.getOrNull(j + 1)?.startSeconds ?: audioSeconds
        if (text.isNotEmpty()) {
            val match = if (audio.isNotEmpty() && length != null) match(text, audio) else text.map { -1 }
            return text.mapIndexed { i, chapter ->
                val j = match[i]
                Chapter(
                    index = i,
                    title = chapter.title,
                    startPercent = Percent.clamp(chapter.startPercent),
                    endPercent = text.getOrNull(i + 1)?.let { Percent.clamp(it.startPercent) } ?: 100.0,
                    audioStart = if (j >= 0) audio[j].startSeconds else null,
                    audioEnd = if (j >= 0) audioEnd(j) else null,
                )
            }
        }
        if (length == null) return emptyList()
        return audio.mapIndexed { i, chapter ->
            Chapter(
                index = i,
                title = chapter.title,
                startPercent = Percent.clamp(chapter.startSeconds / length * 100),
                endPercent = audio.getOrNull(i + 1)?.let { Percent.clamp(it.startSeconds / length * 100) } ?: 100.0,
                audioStart = chapter.startSeconds,
                audioEnd = audioEnd(i),
            )
        }
    }

    /** The chapter a percent falls in. */
    fun at(chapters: List<Chapter>, percent: Double): Chapter? =
        chapters.takeWhile { it.startPercent <= percent }.lastOrNull() ?: chapters.firstOrNull()

    /** A spot inside a chapter (0 is its start, 1 its end) as a percent of the book. */
    fun percentIn(chapter: Chapter, fraction: Double): Double =
        Percent.clamp(chapter.startPercent + fraction.coerceIn(0.0, 1.0) * (chapter.endPercent - chapter.startPercent))

    /**
     * Whether a listener's audiobook is the recording the chapter times came from. Two readings of
     * one book can differ by hours, so the times only count within 3%.
     */
    fun sameEdition(bookSeconds: Double?, listenerSeconds: Double?): Boolean {
        if (bookSeconds == null || bookSeconds == 0.0) return false
        if (listenerSeconds == null || listenerSeconds == 0.0) return true
        return abs(bookSeconds - listenerSeconds) / bookSeconds <= 0.03
    }

    /** A time in the audiobook as a percent: by the chapter it's in, else by its share of the whole. */
    fun percentFromAudio(chapters: List<Chapter>, seconds: Double, totalSeconds: Double): Double {
        for (chapter in chapters) {
            val start = chapter.audioStart ?: continue
            val end = chapter.audioEnd ?: continue
            if (seconds >= start && seconds < end) return percentIn(chapter, (seconds - start) / (end - start).coerceAtLeast(1.0))
        }
        return Percent.clamp(seconds / totalSeconds * 100)
    }

    /** The other way: where a percent of the book falls in the audiobook, in seconds. */
    fun audioFromPercent(chapters: List<Chapter>, percent: Double, totalSeconds: Double): Int {
        val chapter = at(chapters, percent)
        val start = chapter?.audioStart
        val end = chapter?.audioEnd
        if (start != null && end != null && chapter.endPercent > chapter.startPercent) {
            val into = (percent - chapter.startPercent) / (chapter.endPercent - chapter.startPercent)
            return Math.round(start + into.coerceIn(0.0, 1.0) * (end - start)).toInt()
        }
        return Math.round(percent / 100 * totalSeconds).toInt()
    }

    /** A chapter and a time in it as a percent. [fallbackLength] is used when the chapter has no times of its own. */
    fun percentFromTime(chapter: Chapter, time: ChapterTime, fallbackLength: Double? = null): Double {
        val length = if (chapter.audioStart != null && chapter.audioEnd != null) chapter.audioEnd - chapter.audioStart else fallbackLength
        if (length == null || length <= 0) return chapter.startPercent
        val into = when (time) {
            is ChapterTime.Elapsed -> time.seconds
            is ChapterTime.Left -> length - time.seconds
        }
        return percentIn(chapter, into / length)
    }
}
