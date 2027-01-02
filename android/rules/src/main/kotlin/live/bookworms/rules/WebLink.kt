package live.bookworms.rules

import java.net.URI
import java.net.URISyntaxException

/** A page of bookworms.live that the app has itself (DeepLinks.webRoute on the iPhone). The other kinds come with their pages. */
sealed interface WebLink {
    data class Book(val id: String) : WebLink
    data class Person(val username: String) : WebLink

    /** An invitation to a club, by its [code]. */
    data class Join(val code: String) : WebLink

    /** Your clubs' goals for the year. */
    data object Goals : WebLink

    /** A club's goal, for a [year] or the one it's about now. */
    data class ClubGoal(val clubId: String, val year: Int?) : WebLink

    /** A shelf somebody shared, or the [replies] under it. */
    data class Shelf(val id: String, val replies: Boolean) : WebLink

    /** How to log from Audible. */
    data object Audible : WebLink

    companion object {
        private val HOSTS = setOf("bookworms.live", "www.bookworms.live")
        private val ID = Regex("[0-9a-f]{8}(-[0-9a-f]{4}){3}-[0-9a-f]{12}")

        /** The id that is in a link, or null when it isn't one. */
        internal fun idOf(text: String): String? = text.lowercase().takeIf(ID::matches)

        /** As the website makes them. */
        private val USERNAME = Regex("[a-z0-9_]{3,24}")

        /** Null for any other [address]: whoever sends a link can write anything in it. */
        fun of(address: String): WebLink? {
            val link = try {
                URI(address)
            } catch (_: URISyntaxException) {
                return null
            }
            if (link.scheme != "https" || link.host?.lowercase() !in HOSTS) return null
            val parts = link.rawPath.orEmpty().split('/').filter { it.isNotEmpty() }
            return when (parts.firstOrNull()) {
                "books" -> parts.getOrNull(1)?.let(::idOf)?.let(::Book)
                "people" -> parts.getOrNull(1)?.takeIf { parts.size == 2 && USERNAME.matches(it) }?.let(::Person)
                "join" -> parts.getOrNull(1)?.takeIf { parts.size == 2 && InviteCodes.isWhole(it) }?.let { Join(InviteCodes.normalize(it)) }
                "goal" -> Goals.takeIf { parts.size == 1 }
                "clubs" -> parts.getOrNull(1)?.takeIf { parts.size == 3 && parts[2] == "goal" }?.let(::idOf)?.let { ClubGoal(it, live.bookworms.rules.ClubGoal.yearOf(link.asked("year"))) }
                "shelves" -> parts.getOrNull(1)?.takeIf { parts.size == 2 }?.let(::idOf)?.let { Shelf(it, replies = link.rawFragment == "replies") }
                "audible" -> Audible.takeIf { parts.size == 1 }
                else -> null
            }
        }

        /** What a link says after its question mark. */
        private fun URI.asked(name: String): String? = rawQuery.orEmpty().split('&').find { it.startsWith("$name=") }?.substringAfter('=')
    }
}
