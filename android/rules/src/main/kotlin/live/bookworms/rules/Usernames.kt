package live.bookworms.rules

import java.util.Locale

/**
 * Which names and usernames are allowed (src/domain/usernames.ts), said in the iPhone app's
 * words (WelcomeRules).
 */
object Usernames {
    const val HINT = "3 to 24 lowercase letters, numbers or underscores."

    private val allowed = Regex("[a-z0-9_]{3,24}")

    /** A username as it is saved: capitals and spaces around it are no reason to say no. */
    fun clean(username: String): String = username.trim().lowercase(Locale.ROOT)

    /** What to change, or null when both can be saved. An emoji counts as one letter, as it does in the database. */
    fun problem(name: String, username: String): String? = when {
        name.isBlank() -> "Add a name."
        name.trim().let { it.codePointCount(0, it.length) } > 60 -> "Keep your name under 60 characters."
        !allowed.matches(clean(username)) -> "Use 3 to 24 lowercase letters, numbers or underscores for your username."
        else -> null
    }

    /** New accounts get the part of the email before the @ as their name. */
    fun looksLikeEmailName(name: String, email: String?): Boolean {
        val start = email?.substringBefore('@').orEmpty()
        return start.isNotEmpty() && name.equals(start, ignoreCase = true)
    }
}
