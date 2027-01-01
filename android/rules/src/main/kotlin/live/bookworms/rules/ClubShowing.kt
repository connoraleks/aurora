package live.bookworms.rules

import kotlinx.serialization.json.JsonElement

/** How far a club is with its next book. */
enum class ClubStage(val key: String) { Nominating("nominating"), Voting("voting"), UpNext("up_next") }

/** One of the books, and what the catalog knows of it: "Mystery · 342 pages", or nothing. */
data class ShownBook(val book: SpaceBook, val facts: String)

/**
 * What a club shows people who aren't in it: the books up for vote, or up next (src/domain/club-showing.ts).
 * Who runs it shares a picture and a link, and so does every member once that's switched on. It never
 * says who is in the club, who suggested what, or how the vote is going.
 * [round] is the open round's name. [books] has the first twelve of [total]. Whether you [canShare] it is only asked for a club you're in.
 */
data class ClubShowing(val stage: ClubStage, val round: String? = null, val total: Int = 0, val books: List<ShownBook> = emptyList(), val canShare: Boolean = false) {
    /** Whether Share is there: with the round while there is one, else with what's up next. */
    fun shares(onVote: Boolean): Boolean = canShare && books.isNotEmpty() && toVote == onVote

    /** Joining leads to the vote while there's a round. */
    val toVote: Boolean get() = stage != ClubStage.UpNext

    fun heading(club: String): String = when (stage) {
        ClubStage.Voting -> "Vote on our next book"
        ClubStage.Nominating -> "Help choose our next book"
        ClubStage.UpNext -> "Up next for $club"
    }

    /** Under the heading. */
    val line: String get() = when (stage) {
        ClubStage.Voting -> "${round ?: "The vote"} is open now. Join to rank these."
        ClubStage.Nominating -> if (total == 0) "Nothing suggested yet. Yours could be the first." else "${Words.counted(total, "book")} so far. Add yours before voting opens."
        ClubStage.UpNext -> {
            val titles = books.map { it.book.title }
            when (titles.size) {
                0 -> "Nothing lined up yet."
                1 -> "${titles[0]} is next."
                else -> "${titles[0]} is next, then ${Words.listedShort(titles.drop(1))}."
            }
        }
    }

    /** On the button that joins. */
    val join: String get() = when (stage) {
        ClubStage.Voting -> "Join and vote"
        ClubStage.Nominating -> "Join and suggest a book"
        ClubStage.UpNext -> "Join and read along"
    }

    /** On the same for who's in it. */
    val open: String get() = when (stage) {
        ClubStage.Voting -> "Go to the vote"
        ClubStage.Nominating -> "Suggest a book"
        ClubStage.UpNext -> "Open club"
    }

    /** The books that aren't listed. Null when all are. */
    val rest: String? get() = (total - books.size).takeIf { it > 0 }?.let { "${Words.counted(it, "more book", "more books")} once you join." }

    companion object {
        /** From what the database answers. Null when there's nothing to show, or it's something this version doesn't know. */
        fun of(stored: JsonElement?): ClubShowing? {
            val all = stored.parts ?: return null
            val stage = ClubStage.entries.find { it.key == all["stage"].text } ?: return null
            val books = all["books"].items.mapNotNull { row -> SpaceBook.of(row)?.let { ShownBook(it, row.facts) } }
            return ClubShowing(stage, all["title"].text, maxOf(books.size, all["total"].number?.toInt() ?: 0), books, all["can_share"].yes)
        }

        private val JsonElement.facts: String get() {
            val pages = parts?.get("page_count").number?.toInt() ?: 0
            val genre = Genres.of(null, parts?.get("subjects").items.mapNotNull { it.text }, parts?.get("comic_kind").text)?.let(Genres::label)
            return listOfNotNull(genre, if (pages > 0) Words.counted(pages, "page") else null).joinToString(" · ")
        }
    }
}

/** What sharing it says. */
object ClubShare {
    const val BUTTON = "Share"
    const val LINK_PROMPT = "Or send only the link."
    const val LINK = "Share the link"
    const val PROBLEM = "The link couldn't be made. Check your connection and try again."
    const val NOT_ALLOWED = "Only the owner and admins can share this. An admin can let everyone in Club settings."
}
