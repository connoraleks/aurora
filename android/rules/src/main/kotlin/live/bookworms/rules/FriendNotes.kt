package live.bookworms.rules

/** What a friend sends with a book: a recommendation, or a note that opens once the reader gets there. */
enum class NoteKind(val key: String) {
    Recommend("recommend"), Spot("spot");

    companion object {
        fun of(key: String): NoteKind? = entries.find { it.key == key }
    }
}

/** The words about what friends send each other with a book (friend-notes.ts). The database decides who sees what, and when. */
object FriendNotes {
    /** The longest note. */
    const val MOST = 280

    /** For so many days a note you got to stands among what's for you. */
    const val REACHED_DAYS = 14

    /** Where a note is. It rounds up, like the place where it opens. */
    fun spot(percent: Double): String = when {
        percent <= 0 -> "the start"
        percent >= 100 -> "the end"
        else -> "${Percent.reach(percent)}%"
    }

    fun waiting(percent: Double): String = when {
        percent >= 100 -> "Opens when you finish"
        percent <= 0 -> "Opens when you start"
        else -> "Opens when you reach ${Percent.reach(percent)}%"
    }

    /** How one you sent is doing. That it wasn't for them is never said. */
    fun sent(kind: NoteKind, percent: Double?, reached: Boolean, added: Boolean, first: String): String = when {
        kind == NoteKind.Recommend -> if (added) "$first has it in their library" else "Sent"
        reached -> "$first reached it"
        else -> "Waiting for $first at ${spot(percent ?: 0.0)}"
    }

    /** What a book's row of them says while it's closed. */
    fun value(waiting: Int, reads: Int, received: Int, sent: Int): String = when {
        waiting > 0 -> "${Words.counted(waiting, "note")} waiting"
        reads > 0 -> "Buddy read"
        received > 0 -> if (received == 1) "1 from a friend" else "$received from friends"
        sent > 0 -> "$sent sent"
        else -> "Recommend or read together"
    }

    /** That it went to so many. */
    fun told(kind: NoteKind, count: Int): String = Words.counted(count, "friend").let {
        if (kind == NoteKind.Recommend) "Recommended to $it." else "Note left for $it. They'll see it when they get there."
    }

    /** What the database's answer means. */
    fun says(error: String): String = when {
        "friend_note_rate_limit" in error -> "You've sent a lot today. Try again tomorrow."
        "friend_notes_one_recommendation" in error -> "You've already recommended this book to them."
        "row-level security" in error -> "You can only send this to a friend."
        "not_friends" in error -> "You can only invite friends."
        "buddy_read_full" in error -> "A buddy read holds ${BuddyReads.MOST} readers. For a bigger group, start a club."
        "not_host" in error -> "Only the hosts can change that."
        "buddy_read_dates" in error -> "Pick a finish date after the start, within a year."
        "buddy_schedule_invalid" in error -> "That schedule doesn't fit the dates. Split it again."
        "buddy_read_limit" in error -> "You can be in ten buddy reads at once. Leave one first."
        "buddy_read_alone" in error -> "Pick at least one friend."
        "no invitation" in error || "not in that buddy read" in error -> "That buddy read isn't open to you anymore."
        else -> "That didn't go through. Try again."
    }
}
