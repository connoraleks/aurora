package live.bookworms.rules

/** Hosts and co-hosts set the days and weeks, name co-hosts and take people out. */
enum class BuddyRole(val key: String, val label: String?) {
    Host("host", "Host"), CoHost("cohost", "Co-host"), Reader("reader", null);

    companion object {
        fun of(key: String?): BuddyRole = entries.find { it.key == key } ?: Reader
    }
}

/**
 * Somebody in a buddy read. There's no [percent] before you've both joined, nor for a book they keep to themselves.
 * They [rated] it, and the [rating] comes once you've finished too.
 */
data class BuddyMember(val person: Person, val joined: Boolean, val role: BuddyRole, val percent: Double?, val rated: Boolean, val rating: Int?)

/** A book some friends read together, as far as it's yours to see. You've [joined] it or you're invited. */
data class BuddyRead(
    val id: String, val ended: Boolean, val starts: String?, val ends: String?, val joined: Boolean, val role: BuddyRole, val invitedBy: String?,
    val book: SpaceBook, val weeks: List<BuddyWeek>, val members: List<BuddyMember>,
) {
    val hosting: Boolean get() = joined && !ended && role != BuddyRole.Reader
}

/** The words about buddy reads (friend-notes.ts). */
object BuddyReads {
    /** So many readers, whoever began it and who's invited counted in. */
    const val MOST = 20

    /** "With Sam and Jo", or who invited you. */
    fun with(read: BuddyRead, me: String): String {
        if (!read.joined) return read.invitedBy?.let { "$it invited you" } ?: "You're invited"
        val others = read.members.filter { it.person.id != me }.map { Words.firstName(it.person.displayName) }
        return if (others.isEmpty()) "Waiting for friends to join" else "With ${Words.listed(others)}"
    }

    /** What its days ask just now: "This week: Chapters 6–10", "Starts Jan 5" or "Finish by Feb 1". */
    fun week(read: BuddyRead, today: String): String? {
        val (starts, ends) = read.starts to read.ends
        return when (val on = BuddySchedule.now(read.weeks, today)) {
            null -> if (starts != null && today < starts) "Starts ${Days.shortDay(starts)}" else if (ends != null && today <= ends) "Finish by ${Days.shortDay(ends)}" else null
            else -> "This week: ${read.weeks[on].label}"
        }
    }

    /** Furthest first, and who's still invited last. */
    fun standings(read: BuddyRead): List<BuddyMember> =
        read.members.sortedWith(compareByDescending<BuddyMember> { it.joined }.thenByDescending { it.percent ?: -1.0 }.thenBy { Sorting.Key(it.person.displayName) })

    /** Where somebody is: "40%", "Finished · 4.5★". */
    fun standing(member: BuddyMember): String {
        val percent = member.percent
        return when {
            !member.joined -> "Invited"
            percent == null -> "Not started"
            percent < 100 -> Percent.text(percent)
            else -> listOfNotNull("Finished", member.rating?.let { "${it / 2}${if (it % 2 == 1) ".5" else ""}★" }).joinToString(" · ")
        }
    }
}
