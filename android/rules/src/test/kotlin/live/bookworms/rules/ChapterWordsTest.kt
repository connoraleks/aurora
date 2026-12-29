package live.bookworms.rules

import org.junit.Assert.assertEquals
import org.junit.Test

class ChapterWordsTest {
    @Test fun `a list is typed as it's read, each chapter with its place`() {
        val text = listOf(TextChapter("Prologue", 0.0), TextChapter("Chapter 1 | The storm", 12.5), TextChapter("Two", 33.333), TextChapter("Three", 60.0))
        assertEquals("Prologue | 0%\nChapter 1 | The storm | 12.5%\nTwo | 33.33%\nThree | 60%", ChapterWords.typed(text))
        val audio = listOf(AudioChapter("Credits", 0.0), AudioChapter("One", 95.4), AudioChapter("Two", 36_123.0))
        assertEquals("Credits | 0:00:00\nOne | 0:01:35\nTwo | 10:02:03", ChapterWords.typedTimes(audio))
        assertEquals("", ChapterWords.typed(emptyList()))
    }

    @Test fun `how many there are, and where they came from`() {
        assertEquals("no chapter list yet.", ChapterWords.book(0, null))
        assertEquals("1 chapter, typed in by a reader", ChapterWords.book(1, "manual"))
        assertEquals("24 chapters, measured by the Book Worms reader", ChapterWords.book(24, "epub"))
        assertEquals("no chapter times yet.", ChapterWords.audiobook(0, null, null, null))
        assertEquals("1,002 chapters, 10h 5m, from Audible (B08G9PRS1K)", ChapterWords.audiobook(1002, 36_300, "audnexus", "B08G9PRS1K"))
        assertEquals("3 chapters, 45m, typed in by a reader", ChapterWords.audiobook(3, 2_700, null, null))
    }

    @Test fun `what tells one edition from another`() {
        assertEquals("Susanna Clarke · read by Chiwetel Ejiofor · 6h 58m", ChapterWords.edition(listOf("Susanna Clarke"), listOf("Chiwetel Ejiofor"), 25_080))
        assertEquals("A, B · read by C, D", ChapterWords.edition(listOf("A", "B"), listOf("C", "D"), null))
        assertEquals("", ChapterWords.edition(emptyList(), emptyList(), null))
    }

    @Test fun `pages and a length in other digits`() {
        assertEquals(272, ChapterWords.pages(" ٢٧٢ "))
        assertEquals(null, ChapterWords.pages("some"))
        assertEquals("16:10", ChapterWords.length(" ١٦:١٠"))
    }
}
