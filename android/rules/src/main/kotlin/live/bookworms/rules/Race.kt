package live.bookworms.rules

/** Who is where in a club's book, on one line, and who read most this week (src/domain/race.ts). */
object Race {
    /** Somebody in the race, and where they were a week ago. */
    data class Row(val userId: String, val percent: Double, val weekAgo: Double = percent, val finished: Boolean = false) {
        internal val position get() = if (finished) 100.0 else percent.coerceIn(0.0, 100.0)
    }

    /** One face on the line, or several people behind one "+4". [position] is their real place in the book. */
    data class Spot(val userIds: List<String>, val position: Double)

    /** This many at the same place all get a face. Of more only three do. */
    private const val TOGETHER = 4

    /** Who stands on the line, furthest ahead first, and you first among those at your place. */
    fun spots(rows: List<Row>, me: String?): List<Spot> =
        rows.sortedByDescending { it.position }.groupBy { Percent.whole(it.position) }.values.flatMap { place ->
            val here = place.sortedByDescending { it.userId == me }
            val shown = if (here.size > TOGETHER) TOGETHER - 1 else here.size
            here.take(shown).map { Spot(listOf(it.userId), it.position) } + listOfNotNull(here.drop(shown).ifEmpty { null }?.let { rest -> Spot(rest.map { it.userId }, rest.last().position) })
        }

    /**
     * How far along a line of this [width] the middle of each face goes. The one ahead keeps their
     * place and whoever is close behind steps back until they stand side by side. At the start,
     * where there's no room behind, they line up forward. Only when they wouldn't all fit do they stand closer than [gap].
     */
    fun places(spots: List<Spot>, width: Double, gap: Double): List<Double> {
        val apart = minOf(gap, width / (spots.size - 1).coerceAtLeast(1))
        var ahead = Double.POSITIVE_INFINITY
        return spots.mapIndexed { index, spot ->
            ahead = minOf(spot.position / 100 * width, ahead - apart)
            maxOf((spots.size - 1 - index) * apart, ahead)
        }
    }

    /** Who went from behind you to ahead of you in the last week. */
    fun passedYou(rows: List<Row>, me: String?): List<String> {
        val mine = rows.find { it.userId == me }?.takeIf { !it.finished && it.percent > 0 && it.percent < 100 } ?: return emptyList()
        return rows.filter { it.userId != me && it.percent > mine.percent && it.weekAgo < mine.percent }.sortedByDescending { it.percent }.map { it.userId }
    }

    /** "Ana 71%, You 42%": the line for whoever can't see it. */
    fun spoken(rows: List<Row>, me: String?, name: (userId: String) -> String): String =
        spots(rows, me).flatMap { spot -> spot.userIds.map { "${name(it)} ${if (spot.position >= 100) "finished" else Percent.text(spot.position)}" } }.joinToString()

    /** Somebody's week. */
    data class Week(val userId: String, val days: Int, val books: Int, val streak: Int)

    /** Most days read first, then the longest streak, then the most books this year. */
    fun ranked(weeks: List<Week>): List<Week> = weeks.sortedWith(compareByDescending(Week::days).thenByDescending(Week::streak).thenByDescending(Week::books))
}
