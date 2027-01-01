package live.bookworms.rules

import java.net.URLEncoder

/** Addresses of pages to share or to open in the browser. */
object WebLinks {
    private const val SITE = "https://bookworms.live"

    /** The same page on the website (authorHref there). */
    fun author(name: String, key: String?): String =
        "$SITE/authors/${part(name)}" + if (AuthorSearch.isOpenLibraryKey(key)) "?key=$key" else ""

    fun book(id: String): String = "$SITE/books/${part(id)}"

    fun join(code: String): String = "$SITE/join/${part(code)}"

    fun person(username: String): String = "$SITE/people/${part(username)}"

    fun shelf(id: String): String = "$SITE/shelves/${part(id)}"

    fun openLibraryAuthor(key: String): String = "https://openlibrary.org/authors/$key"

    /** How to log from Audible. */
    const val AUDIBLE = "$SITE/audible"

    /** Where friends vote. */
    fun pickVote(code: String): String = "https://${PickVotes.address(code)}"

    /** As JavaScript's encodeURIComponent does it. */
    private fun part(words: String): String = URLEncoder.encode(words, "UTF-8")
        .replace("+", "%20").replace("%21", "!").replace("%27", "'").replace("%28", "(").replace("%29", ")").replace("%7E", "~")
}
