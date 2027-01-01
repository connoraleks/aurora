package live.bookworms.rules

/** One person's week in the league (src/domain/competition.ts). The database counts the [points], and who's where. */
data class LeagueRow(val weekStart: String, val userId: String, val pages: Int, val finishes: Int, val days: Int, val points: Int, val rank: Int, val daysRank: Int) {
    /** "340 pages · 1 finish · 5 days" */
    val detail: String get() = listOfNotNull(Words.counted(pages, "page"), Words.counted(finishes, "finish", "finishes").takeIf { finishes > 0 }, Words.counted(days, "day")).joinToString(" · ")
}

/** A week of reading between friends. */
object League {
    const val RULES = "Pages read in any format, up to 400 from one book in a day, plus 50 for each book you finish. Imported history doesn't count. A new week starts every Monday."

    /** "Dec 7 – 13" for the week that starts on [weekStart]. */
    fun weekLabel(weekStart: String): String {
        val end = Days.addDays(weekStart, 6)
        return "${Days.shortDay(weekStart)} – ${if (weekStart.take(7) == end.take(7)) Days.text(end, "d") else Days.shortDay(end)}"
    }

    /** The first three of a week that's over. Nobody when nobody read, or when you were on your own. */
    fun <T> podium(all: List<T>, row: (T) -> LeagueRow): List<T> = if (all.size < 2) emptyList() else all.filter { row(it).rank <= 3 && row(it).points > 0 }.take(3)

    fun <T> byDays(all: List<T>, row: (T) -> LeagueRow): List<T> = all.sortedWith(compareBy<T> { row(it).daysRank }.thenByDescending { row(it).pages })
}

/** Where you are in the league, and your duels, in two short lines. [answer]: a friend waits for yours. */
data class LeagueLine(val title: String, val detail: String, val answer: Boolean) {
    companion object {
        /** [mine] is your row among the [players]. [invites] wait for your answer. */
        fun of(joined: Boolean, mine: LeagueRow?, players: Int, invites: Int, running: Int): LeagueLine {
            val duels = when {
                invites == 1 -> "A friend challenged you to a duel"
                invites > 1 -> "$invites friends challenged you to a duel"
                running > 0 -> "$running ${if (running == 1) "duel" else "duels"} running"
                else -> null
            }
            val points = Words.counted(mine?.points ?: 0, "point")
            return when {
                !joined -> LeagueLine("League and duels", duels ?: "Join the weekly league, scored in pages read", invites > 0)
                mine != null && players > 1 -> LeagueLine("League · ${Words.ordinal(mine.rank)} of $players this week", "$points · ${duels ?: "Challenge a friend to a duel"}", invites > 0)
                else -> LeagueLine("League · $points this week", duels ?: "No friends in the league yet", invites > 0)
            }
        }
    }
}
