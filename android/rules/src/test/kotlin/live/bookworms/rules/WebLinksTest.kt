package live.bookworms.rules

import org.junit.Assert.assertEquals
import org.junit.Test

class WebLinksTest {
    @Test fun `an author's page on the website`() {
        assertEquals("https://bookworms.live/authors/Jane%20Austen", WebLinks.author("Jane Austen", null))
        assertEquals("https://bookworms.live/authors/J.R.R.%20Tolkien?key=OL26320A", WebLinks.author("J.R.R. Tolkien", "OL26320A"))
        assertEquals("https://bookworms.live/authors/Fran%C3%A7oise%20%2F%20Sagan%3F", WebLinks.author("Françoise / Sagan?", null))
        assertEquals("Only what's an Open Library key goes on it", "https://bookworms.live/authors/X", WebLinks.author("X", "a&b"))
    }

    @Test fun `an author on Open Library`() = assertEquals("https://openlibrary.org/authors/OL1A", WebLinks.openLibraryAuthor("OL1A"))

    @Test fun `a book has its page on the website`() = assertEquals("https://bookworms.live/books/b1", WebLinks.book("b1"))

    @Test fun `an invite's link has its code`() = assertEquals("https://bookworms.live/join/ABCDE23456", WebLinks.join("ABCDE23456"))
}
