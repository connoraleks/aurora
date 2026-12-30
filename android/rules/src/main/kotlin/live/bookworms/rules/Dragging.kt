package live.bookworms.rules

/** Where a book let go over another lands. */
enum class Landing { Stack, Before, After }

/** What a section does with a book let go on it. */
sealed interface SectionMove {
    data class Status(val status: String) : SectionMove

    /** Read, on no remembered day. */
    data object Undated : SectionMove

    /** Read, on a day that's asked, starting from [suggested]. */
    data class AskDay(val suggested: String) : SectionMove
}

/** Moving books by hand (dropIntent and sectionDrop in src/domain/bookcase.ts, which say why). [Stacks.standOn] says which sections take one. */
object Dragging {
    /** [x] and [y] are shares of what it's let go over. Only a cover's very middle stacks, so there's room around it to rearrange. A list's row goes by height. */
    fun landing(x: Double, y: Double, inList: Boolean, canStack: Boolean): Landing {
        val middle = if (inList) y > 1.0 / 3 && y < 2.0 / 3 else x > 0.35 && x < 0.65 && y > 0.25 && y < 0.75
        if (canStack && middle) return Landing.Stack
        return if ((if (inList) y else x) < 0.5) Landing.Before else Landing.After
    }

    /** Null where it's already there, and where nothing can be moved to. A book that goes to another year keeps its month and day where it can. */
    fun move(section: String, status: String, finishedOn: String?, today: String): SectionMove? {
        val read = status == "finished"
        return when (section) {
            "reading", "want_to_read", "did_not_finish" -> SectionMove.Status(section).takeIf { status != section }
            "finished-undated" -> SectionMove.Undated.takeIf { !read || finishedOn != null }
            "finished" -> SectionMove.AskDay(finishedOn ?: today).takeIf { !read }
            else -> {
                val year = YEAR.matchEntire(section)?.groupValues?.get(1) ?: return null
                SectionMove.AskDay(dayIn(year, finishedOn, today)).takeIf { !read || finishedOn?.startsWith(year) != true }
            }
        }
    }

    private fun dayIn(year: String, from: String?, today: String): String {
        val same = from?.let { year + it.drop(4) }
        return when {
            today.startsWith(year) -> same?.takeIf { it <= today } ?: today
            same == null -> "$year-12-31"
            // Most years don't have it.
            same.endsWith("-02-29") && year.toInt() % 4 != 0 -> "$year-02-28"
            else -> same
        }
    }

    /** The [order] with [moved] just before or after [target]. */
    fun beside(order: List<String>, moved: String, target: String, after: Boolean): List<String> {
        if (moved == target || moved !in order || target !in order) return order
        return (order - moved).toMutableList().apply { add(indexOf(target) + if (after) 1 else 0, moved) }
    }

    private val YEAR = Regex("""finished-(\d{4})""")
}
