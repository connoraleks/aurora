package live.bookworms.rules

/** The notes friends leave on somebody's page (src/domain/profile-space.ts). */
object Guestbook {
    /** The database takes no more. */
    const val MOST = 280

    fun title(firstName: String, yours: Boolean): String = if (yours) "Your guestbook" else "$firstName's guestbook"

    /** Why a note didn't go up, by what the database said. */
    fun error(said: String): String = when {
        "guestbook_rate_limit" in said -> "You've left a lot of notes today. Try again tomorrow."
        "row-level security" in said -> "Only friends can sign this guestbook."
        else -> "Couldn't post that note. Try again."
    }
}
