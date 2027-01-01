package live.bookworms.rules

import kotlinx.serialization.SerialName
import kotlinx.serialization.Serializable

/** A friend or clubmate who has a book, as the function book_people gives them. */
@Serializable
data class BookPerson(
    @SerialName("user_id") val id: String,
    val username: String,
    @SerialName("display_name") val name: String,
    @SerialName("avatar_url") val avatarUrl: String? = null,
    val status: String,
    @SerialName("progress_percent") val percent: Double = 0.0,
    val format: String? = null,
    /** In half stars. */
    val rating: Int? = null,
    @SerialName("is_friend") val isFriend: Boolean = false,
    @SerialName("updated_at") val updatedAt: String = "",
) {
    val person get() = Person(id, username, name, avatarUrl)
}

/** What a book's page says of your people (src/domain/book-page.ts). */
object BookPeople {
    private val ORDER = listOf("reading", "finished", "want_to_read", "did_not_finish")

    /** Who reads it now first, the furthest along before the rest. Then who finished it, the rated first, who wants to, and who stopped. Friends before clubmates. */
    fun sorted(people: List<BookPerson>): List<BookPerson> = people.sortedWith(
        compareBy<BookPerson> { person -> ORDER.indexOf(person.status).takeIf { it >= 0 } ?: ORDER.size }
            .thenByDescending { if (it.status == "reading") it.percent else 0.0 }
            .thenByDescending { it.status == "finished" && it.rating != null }
            .thenByDescending { it.isFriend }
            .thenByDescending { it.updatedAt }
            .thenBy { it.id },
    )

    /** After the name: "is 62% through". */
    fun line(status: String, percent: Double): String = when (status) {
        "reading" -> if (percent >= 1) "is ${Percent.text(percent)} through" else "just started"
        "finished" -> "finished it"
        "want_to_read" -> "wants to read it"
        "did_not_finish" -> "didn't finish it"
        else -> "has it"
    }

    /** After a club's name: what it has to do with the book. */
    fun clubLine(status: String): String = when (status) {
        "current" -> "is reading this"
        "finished" -> "read this"
        else -> "has this lined up"
    }

    /** Under somebody who's reading it: "Reading · audiobook". */
    fun note(status: String, format: String?): String? {
        val how = when (Format.of(format)) {
            Format.Physical -> "on paper"
            Format.Ebook -> "ebook"
            Format.Audiobook -> "audiobook"
            null -> return null
        }
        return if (status == "reading") "Reading · $how" else null
    }

    /** One line for [people], each a name and a status: "Ana, Priya and Leo are reading it". */
    fun fold(people: List<Pair<String, String>>): String? {
        if (people.isEmpty()) return null
        val one = people.size == 1
        val who = Words.listedShort(people.map { Words.firstName(it.first) })
        return "$who " + when (people.map { it.second }.distinct().singleOrNull()) {
            "reading" -> if (one) "is reading it" else "are reading it"
            "finished" -> if (one) "has read it" else "have read it"
            "want_to_read" -> if (one) "wants to read it" else "want to read it"
            else -> if (one) "has it" else "have it"
        }
    }
}
