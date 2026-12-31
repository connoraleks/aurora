package live.bookworms.rules

import java.time.Instant
import kotlinx.serialization.Serializable
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Test

class NewsTest {
    @Serializable
    private data class Question(val releases: List<NewsRelease>, val seenId: String? = null, val joinedAt: String? = null, val builtAt: String? = null, val now: String)

    @Test fun `shows the news the website shows`() = replay<Question, List<String>>("news-to-show") { q ->
        News.toShow(q.releases, q.seenId, q.joinedAt, q.builtAt?.let(Instant::parse), Instant.parse(q.now)).map { it.id }
    }

    @Test fun `lists as many at first`() = replay<Int, Int>("news-first", News::first)

    @Test fun `lists the big ones first when some wait`() = replay<List<NewsItem>, List<String>>("news-order") { News.order(it).map { item -> item.title } }

    @Test fun `says the day the same way`() = replay<String, String>("news-label", News::label)

    private fun item(title: String, headline: Boolean = false) = NewsItem(title, "How.", headline = headline)
    private fun release(id: String, vararg items: NewsItem) = NewsRelease(id, "${id.take(10)}T12:00:00Z", items.toList())

    @Test fun `one update tells about every release that is new, under the newest day`() {
        val update = News.update(listOf(release("2026-12-29", item("Search"), item("Stacks")), release("2026-12-20", item("Tags"))))!!
        assertEquals("2026-12-29", update.id)
        assertEquals("December 29, 2026", update.label)
        assertEquals(listOf("Search", "Stacks", "Tags"), update.items.map { it.title })
        assertNull(News.update(emptyList()))
    }

    @Test fun `a highlight is told once, also when two releases carry it`() =
        assertEquals(listOf("Search", "Tags"), News.update(listOf(release("2026-12-29", item("Search")), release("2026-12-20", item("Tags"), item("Search"))))!!.items.map { it.title })

    @Test fun `an update with many opens on the big ones`() =
        assertEquals("Big", News.update(listOf(release("2026-12-29", *Array(9) { item("$it") }), release("2026-12-20", item("Big", headline = true))))!!.items.first().title)

    @Test fun `the list has each day once`() {
        val days = News.byDay(listOf(release("2026-12-29g", item("Search")), release("2026-12-29a", item("Stacks")), release("2026-12-20", item("Tags"))))
        assertEquals(listOf("December 29, 2026" to listOf("Search", "Stacks"), "December 20, 2026" to listOf("Tags")), days.map { day -> day.label to day.items.map { it.title } })
        assertEquals(listOf("2026-12-29g", "2026-12-20"), days.map { it.id })
    }

    @Test fun `the list has only what this build has, the newest first`() {
        val releases = listOf(release("2026-12-20"), release("2026-12-29"), release("2027-01-05"))
        val now = Instant.parse("2026-12-31T00:00:00Z")
        assertEquals(listOf("2026-12-29", "2026-12-20"), News.inBuild(releases, null, now).map { it.id })
        assertEquals(listOf("2026-12-20"), News.inBuild(releases, Instant.parse("2026-12-21T00:00:00Z"), now).map { it.id })
    }

    @Test fun `a time it can't read isn't news`() {
        val broken = listOf(NewsRelease("2026-12-29", "soon", listOf(item("Search"))), release("2026-12-20", item("Tags")))
        assertEquals(listOf("2026-12-20"), News.toShow(broken, null, null, null, Instant.parse("2026-12-31T00:00:00Z")).map { it.id })
        assertEquals(listOf("2026-12-20"), News.inBuild(broken, null, Instant.parse("2026-12-31T00:00:00Z")).map { it.id })
    }
}
