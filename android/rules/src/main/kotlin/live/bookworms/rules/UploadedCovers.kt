package live.bookworms.rules

import kotlin.math.max
import kotlin.math.roundToInt

/** Cover pictures readers put on their own copies: `<reader>/<book>-<time>.jpg` (src/domain/uploaded-covers.ts). */
object UploadedCovers {
    /** The longest side of one, in pixels. */
    const val MOST = 1800

    fun path(me: String, bookId: String, now: Long): String = "$me/$bookId-$now.jpg"

    /** How wide and high to draw a picture so its longer side is at most [MOST]. Never bigger than it is. */
    fun fit(width: Int, height: Int): Pair<Int, Int> {
        val ratio = minOf(1.0, MOST / max(width, height).toDouble())
        return (width * ratio).roundToInt() to (height * ratio).roundToInt()
    }

    /** The [files] none of the [used] addresses show. [prefix] is what the address of each begins with. */
    fun stale(files: List<String>, used: List<String?>, prefix: String): List<String> {
        val shown = used.mapNotNullTo(HashSet()) { it?.takeIf { it.startsWith(prefix) }?.removePrefix(prefix) }
        return files.filter { it !in shown }
    }
}
