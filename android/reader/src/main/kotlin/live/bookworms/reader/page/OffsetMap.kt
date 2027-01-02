package live.bookworms.reader.page

/** Between a place in what is shown and a place in the chapter's canonical text. */
class OffsetMap(pieces: List<Piece>, private val shownLength: Int, private val canonicalLength: Int) {
    /** Words of the book: where they are shown, where they are in its text, and how many characters. */
    class Piece(val shown: Int, val canonical: Int, val length: Int)

    private val pieces = pieces.sortedBy { it.shown }

    /** Where this place of the book is shown, or what is shown next when it is hidden. */
    fun shown(canonical: Int): Int {
        val i = last { it.canonical <= canonical }
        pieces.getOrNull(i)?.let { if (canonical < it.canonical + it.length) return it.shown + canonical - it.canonical }
        return pieces.getOrNull(i + 1)?.shown ?: shownLength
    }

    /** The book's place shown here, or the next one of its own when this was made up. */
    fun canonical(shown: Int): Int {
        val i = last { it.shown <= shown }
        pieces.getOrNull(i)?.let { if (shown < it.shown + it.length) return it.canonical + shown - it.shown }
        return pieces.getOrNull(i + 1)?.canonical ?: canonicalLength
    }

    /** The last piece this is true of. It is true up to some piece and of none after it. */
    private fun last(isBefore: (Piece) -> Boolean): Int {
        var low = 0
        var high = pieces.size
        while (low < high) {
            val middle = (low + high) / 2
            if (isBefore(pieces[middle])) low = middle + 1 else high = middle
        }
        return low - 1
    }
}
