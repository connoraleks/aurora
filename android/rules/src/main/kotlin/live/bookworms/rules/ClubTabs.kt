package live.bookworms.rules

/** What a club's page holds, one of them at a time. */
enum class ClubTab(val label: String) {
    /** The book, everyone's place in it, and what waits for you. */
    Reading("Reading"),

    /** What it read together. */
    Shelf("Shelf"),

    /** Who is in it. */
    Members("Members"),
}

/** A club's page in tabs under one header (src/domain/club-tabs.ts). */
object ClubTabs {
    /** All of them, for TalkBack. */
    const val NAME = "Club page"
    const val READ_TOGETHER = "Read together"
    const val LEADERBOARD = "Leaderboard"
    const val LIBRARY = "Club library"

    /** What waits for you on Reading: a count on its tab while another one is open. */
    fun readingWaits(yourVote: Boolean, comments: Int, reports: Int, chat: Int = 0): Int = chat + (if (yourVote) 1 else 0) + comments + reports

    /**
     * The covers across the header: what the club read together, the latest first, then what it reads and has up next,
     * then books its members have in common. Each once in any edition, and none when they don't fill a row.
     */
    fun banner(finished: List<SpaceBook>, current: SpaceBook?, upNext: List<SpaceBook>, shared: List<SpaceBook>): List<SpaceBook> {
        val taken = HashSet<String>()
        return FavoriteBooks.row((finished + listOfNotNull(current) + upNext + shared).filter { !it.coverUrl.isNullOrEmpty() && BookTitles.fresh(it, taken) })
    }

    /** Since when it reads together, when that was before it was [made][madeOn] here. No month when somebody wasn't sure of it. */
    fun since(finished: List<ReadWhen>, madeOn: String): ReadWhen? {
        val year = finished.mapNotNull { it.year }.minOrNull() ?: return null
        val months = finished.filter { it.year == year }.map { it.month }
        val month = if (null in months) null else months.filterNotNull().minOrNull()
        val madeIn = madeOn.take(4).toInt()
        return ReadWhen(year, month).takeIf { year < madeIn || year == madeIn && month != null && month < madeOn.substring(5, 7).toInt() }
    }

    /** The same among its numbers: 2024, "since March". */
    fun sinceStat(since: ReadWhen): RoomStat? = since.year?.let { RoomStat("$it", since.month?.let { month -> "since ${ClubPastBooks.monthName(month)}" } ?: "first book") }

    /** The row to its books: what's up next, or how many it has finished. */
    fun booksRow(upNext: String?, finished: Int): Pair<String, String> = if (upNext.isNullOrEmpty()) "Books" to ClubBooks.status(null, finished) else "Up next" to upNext

    /** "Ana read on 5 days this week". The [board] has who read most first. */
    fun leader(board: List<Race.Week>, name: (userId: String) -> String): String =
        board.firstOrNull()?.takeIf { it.days > 0 }?.let { "${name(it.userId)} read on ${Words.counted(it.days, "day")} this week" } ?: "Nobody has read yet this week"
}
