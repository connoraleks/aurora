package live.bookworms.rules

import org.junit.Assert.assertEquals
import org.junit.Test

/** Which page of the app an address of the website is, as the iPhone reads it (DeepLinks.webRoute). */
class WebLinkTest {
    private val id = "3f2504e0-4f89-41d3-9a0c-0305e82c3301"
    private fun of(path: String) = WebLink.of("https://bookworms.live$path")

    @Test fun `a book, a person and how to log from Audible`() {
        assertEquals(WebLink.Book(id), of("/books/$id"))
        assertEquals(WebLink.Book(id), of("/books/${id.uppercase()}/"))
        assertEquals("the page to share it from is the book", WebLink.Book(id), of("/books/$id/share?from=card#top"))
        assertEquals(WebLink.Person("sam_reader"), of("/people/sam_reader"))
        assertEquals(WebLink.Person("sam_reader"), WebLink.of("https://www.BookWorms.live/people/sam_reader"))
        assertEquals(WebLink.Audible, of("/audible"))
    }

    @Test fun `an invitation to a club`() {
        assertEquals(WebLink.Join("N7J9Z83NQA"), of("/join/N7J9Z83NQA"))
        assertEquals(WebLink.Join("N7J9Z83NQA"), of("/join/n7j9z-83nqa/?from=ana"))
    }

    @Test fun `a shelf, and the replies under it`() {
        assertEquals(WebLink.Shelf(id, replies = false), of("/shelves/$id"))
        assertEquals(WebLink.Shelf(id, replies = false), of("/shelves/${id.uppercase()}/?from=mail#books"))
        assertEquals(WebLink.Shelf(id, replies = true), of("/shelves/$id#replies"))
        assertEquals("https://bookworms.live/shelves/$id", WebLinks.shelf(id))
    }

    @Test fun `your clubs' goals, and a club's`() {
        assertEquals(WebLink.Goals, of("/goal"))
        assertEquals(WebLink.Goals, of("/goal/?from=event"))
        assertEquals(WebLink.ClubGoal(id, null), of("/clubs/$id/goal"))
        assertEquals(WebLink.ClubGoal(id, 2027), of("/clubs/${id.uppercase()}/goal/?from=mail&year=2027"))
        assertEquals("not a year a goal can have", WebLink.ClubGoal(id, null), of("/clubs/$id/goal?year=20270"))
        assertEquals(WebLink.ClubGoal(id, null), of("/clubs/$id/goal?lastyear=2027&year"))
    }

    @Test fun `what this app shares is what it opens`() {
        assertEquals(WebLink.Book(id), WebLink.of(WebLinks.book(id)))
        assertEquals(WebLink.Person("sam_reader"), WebLink.of(WebLinks.person("sam_reader")))
    }

    @Test fun `nothing else`() {
        val others = listOf(
            "/", "/books", "/books/add", "/books/$id-", "/books/%2e%2e/$id", "/people/ab", "/people/Sam%20Reader", "/people/SamReader", "/people/sam_reader/shelf", "/people/${"a".repeat(25)}",
            "/join", "/join/N7J9Z83NQ", "/join/N7J9Z83NQ0", "/join/N7J9Z83NQA/more", "/join/%2e%2e", "/clubs/$id", "/shelves", "/shelves/$id/more", "/shelves/not-an-id", "/shelf/$id", "/goal/more", "/goals", "/clubs", "/clubs/goal", "/clubs/$id/goal/more", "/clubs/$id/meetings", "/clubs/%2e%2e/goal", "/audible/more", "/audible.png",
        )
        assertEquals(emptyList<String>(), others.filter { of(it) != null })
        val elsewhere = listOf("http://bookworms.live/books/$id", "https://bookworms.live.example/books/$id", "https://bookworms.live@example.com/books/$id", "https://example.com/books/$id", "aurora://book/$id", "books/$id", "https://bookworms.live/books/%", "", "::")
        assertEquals(emptyList<String>(), elsewhere.filter { WebLink.of(it) != null })
    }
}
