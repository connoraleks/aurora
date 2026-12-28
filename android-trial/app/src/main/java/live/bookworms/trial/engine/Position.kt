package live.bookworms.trial.engine

/** The same place on both phones: a reading-order index and an offset into the chapter's canonical text. */
data class Position(val index: Int, val offset: Int, val href: String? = null) {
    /** The same JSON the iPhone app stores. */
    fun encode() = "{" + (href?.let { "\"href\":\"" + it.replace("\\", "\\\\").replace("\"", "\\\"") + "\"," } ?: "") + "\"index\":$index,\"offset\":$offset,\"v\":2}"
}

class BookProgress(private val lengths: List<Int>) {
    private val starts = lengths.runningFold(0) { a, l -> a + maxOf(0, l) }
    val total = starts.last()
    fun characters(p: Position) = if (p.index !in lengths.indices) (if (p.index < 0) 0 else total) else starts[p.index] + p.offset.coerceIn(0, lengths[p.index])
    fun percent(p: Position): Double {
        if (total <= 0) return 0.0
        val chars = characters(p)
        val v = Math.round(chars.toDouble() / total * 100 * 100) / 100.0
        return if (chars < total && v >= 100) 99.99 else v
    }
    fun position(percent: Double): Position {
        if (total <= 0) return Position(0, 0)
        val chars = Math.floor(percent.coerceIn(0.0, 100.0) / 100 * total).toInt()
        if (chars >= total) return Position(lengths.size - 1, lengths.last())
        var index = 0
        for (i in lengths.indices) if (starts[i] <= chars && lengths[i] > 0) index = i
        return Position(index, chars - starts[index])
    }
}

class OffsetMap(private val rendered: IntArray, private val canonical: IntArray, private val lengths: IntArray, private val renderedLength: Int, private val canonicalLength: Int) {
    fun rendered(c: Int) = map(canonical, rendered, c, renderedLength)
    fun canonical(r: Int) = map(rendered, canonical, r, canonicalLength)
    private fun map(from: IntArray, to: IntArray, v: Int, end: Int): Int {
        if (from.isEmpty()) return 0
        var low = 0; var high = from.size - 1; var found = -1
        while (low <= high) { val m = (low + high) / 2; if (from[m] <= v) { found = m; low = m + 1 } else high = m - 1 }
        if (found >= 0 && v < from[found] + lengths[found]) return to[found] + v - from[found]
        return if (found + 1 < to.size) to[found + 1] else end
    }
}
