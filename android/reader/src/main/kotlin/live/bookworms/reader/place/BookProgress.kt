package live.bookworms.reader.place

import kotlin.math.floor
import kotlin.math.roundToLong

/** Between a place and how much of the whole book is read, by canonical characters. */
data class BookProgress(val chapterLengths: List<Int>) {
    private val starts = chapterLengths.runningFold(0) { before, length -> before + maxOf(0, length) }
    val total: Int get() = starts.last()

    /** How many characters come before a chapter. */
    fun chapterStart(index: Int): Int = if (chapterLengths.isEmpty()) 0 else starts[index.coerceIn(chapterLengths.indices)]

    fun characters(position: Position): Int {
        val length = chapterLengths.getOrNull(position.index) ?: return if (position.index < 0) 0 else total
        return chapterStart(position.index) + minOf(maxOf(0, position.offset), length)
    }

    /** 0 to 100 with two decimals. 100 only at the very end. */
    fun percent(position: Position): Double {
        if (total <= 0) return 0.0
        val read = characters(position)
        val value = (read.toDouble() / total * 100 * 100).roundToLong() / 100.0
        return if (read < total && value >= 100) 99.99 else value
    }

    fun position(percent: Double): Position {
        if (total <= 0) return Position(0, 0)
        val read = floor(percent.coerceIn(0.0, 100.0) / 100 * total).toInt()
        if (read >= total) return Position(chapterLengths.lastIndex, chapterLengths.last())
        val index = chapterLengths.indices.last { starts[it] <= read && chapterLengths[it] > 0 }
        return Position(index, read - starts[index])
    }
}
