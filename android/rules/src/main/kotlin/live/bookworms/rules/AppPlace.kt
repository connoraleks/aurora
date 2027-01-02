package live.bookworms.rules

/** Where in the app something new leads, from the website's way to it (AppNotification.Destination on the iPhone). */
sealed interface AppPlace {
    /** One that a link from outside can lead to as well. */
    data class Linked(val link: WebLink) : AppPlace

    /** What others wrote on somebody's page. */
    data class Guestbook(val username: String) : AppPlace
    data object Friends : AppPlace

    /** The cheers you got, among what friends do. */
    data object Cheers : AppPlace
    data object League : AppPlace

    /** What friends lend, and what of yours is lent. */
    data object Borrowing : AppPlace
    data object Lending : AppPlace
    data class BuddyRead(val id: String) : AppPlace

    /** What somebody made of a book, with the replies, by their [copy]. */
    data class Review(val copy: String) : AppPlace
    data object Messages : AppPlace

    /** A conversation, by its [id]. */
    data class Chat(val id: String) : AppPlace
    data object Clubs : AppPlace
    data class Club(val id: String) : AppPlace
    data class Discussion(val clubId: String, val clubBookId: String) : AppPlace
    data class Meetings(val clubId: String) : AppPlace
    data class Meeting(val clubId: String, val id: String) : AppPlace
    data class Vote(val clubId: String) : AppPlace
    data class Polls(val clubId: String) : AppPlace
    data class Library(val clubId: String) : AppPlace

    /** What readers reported, which only the website shows. */
    data object Reports : AppPlace

    companion object {
        /** Where an alert of this [kind] leads. A book somebody recommends waits among what's for you, where you can add it. */
        fun ofAlert(kind: String, path: String?): AppPlace? = if (kind == "recommendation") Friends else path?.let(::of)

        /** Null for a [path] that leads nowhere here. Nothing in it is taken on trust. */
        fun of(path: String): AppPlace? {
            val address = path.substringBefore('#').substringBefore('?')
            val part = path.substringAfter('#', "")
            val parts = address.split('/').drop(1)
            if (address.substringBefore('/').isNotEmpty() || parts.any(String::isEmpty)) return null
            val only = parts.size == 1
            val id = parts.getOrNull(1)?.takeIf { parts.size == 2 }?.let(WebLink::idOf)
            return when (parts.firstOrNull()) {
                "friends" -> when {
                    only -> if (part == "activity") Cheers else Friends
                    parts.size > 2 -> null
                    else -> when (parts[1]) { "league" -> League; "lending" -> Borrowing; else -> null }
                }
                "shelf" -> Lending.takeIf { only && path.substringBefore('#').substringAfter('?', "") == "shelf=lending" }
                "messages" -> if (only) Messages else id?.let(::Chat)
                "buddy-reads" -> id?.let(::BuddyRead)
                "reviews" -> id?.let(::Review)
                "reports" -> Reports.takeIf { only }
                "clubs" -> if (only) Clubs else inClub(WebLink.idOf(parts[1]) ?: return null, parts.drop(2)) ?: linked(path)
                "people" -> linked(path)?.let { if (part == "guestbook" && it.link is WebLink.Person) Guestbook(it.link.username) else it }
                "books", "shelves", "goal" -> linked(path)
                else -> null
            }
        }

        private fun linked(path: String) = WebLink.of("https://bookworms.live$path")?.let(::Linked)

        private fun inClub(club: String, rest: List<String>): AppPlace? {
            val id = rest.getOrNull(1)?.takeIf { rest.size == 2 }?.let(WebLink::idOf)
            return when (rest.firstOrNull()) {
                null -> Club(club)
                "books" -> id?.let { Discussion(club, it) }
                "meetings" -> if (rest.size == 1) Meetings(club) else id?.let { Meeting(club, it) }
                "vote" -> Vote(club).takeIf { rest.size == 1 }
                "polls" -> Polls(club).takeIf { rest.size == 1 }
                "library" -> Library(club).takeIf { rest.size == 1 }
                else -> null
            }
        }
    }
}
