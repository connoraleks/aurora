package live.bookworms.rules

import kotlinx.serialization.SerialName
import kotlinx.serialization.Serializable
import org.junit.Test

/** Search's one list, in the website's order. */
class TopResultsTest {
    @Serializable
    data class Entry(val item: String, val score: Int, val own: Boolean)

    @Serializable
    data class Group(val kind: String, val entries: List<Entry>)

    @Test
    fun `puts every kind in one list like the website`() = replay<List<Group>, List<String>>("top-results") { groups ->
        TopResults.list(groups.map { group -> TopGroup(TopKind.entries.first { it.name.lowercase() == group.kind }, group.entries.map { TopEntry(it.item, it.score, it.own) }) })
    }

    @Serializable
    data class Found(val query: String, val title: String, val others: List<String?>)

    @Test
    fun `scores what a catalog found like the website`() = replay<Found, Int>("top-found") { TopResults.foundScore(it.query, it.title, it.others) }

    @Serializable
    data class Asked(val query: String, val author: Author)

    @Test
    fun `scores an author like the website`() = replay<Asked, Int>("top-author-score") { TopResults.authorScore(it.query, it.author) }

    @Serializable
    data class Somebody(val query: String, @SerialName("display_name") val name: String, val username: String)

    @Test
    fun `scores a person like the website`() = replay<Somebody, Int>("person-score") { TopResults.personScore(it.query, it.name, it.username) }

    @Serializable
    data class Writer(val authors: List<Named>, val titles: List<Title>) {
        @Serializable
        data class Named(val item: Name, val score: Int, val own: Boolean)

        @Serializable
        data class Name(val name: String)

        @Serializable
        data class Title(val score: Int, val author: String?)
    }

    @Serializable
    data class Placed(val name: String, val score: Int, val own: Boolean)

    @Test
    fun `brings a book's writer along like the website`() = replay<Writer, List<Placed>>("top-writer") { asked ->
        val authors = asked.authors.map { TopEntry(Author(it.item.name), it.score, it.own) }
        val writer = TopResults.authorOfTop(authors.map { it.score }, asked.titles.map { it.score to it.author })
        TopResults.withAuthorOfTop(authors, writer, ::Author).map { Placed(it.item.name, it.score, it.own) }
    }
}
