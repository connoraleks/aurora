package live.bookworms.rules

import kotlinx.serialization.Serializable
import org.junit.Assert.assertEquals
import org.junit.Test

class SpinesTest {
    @Serializable
    data class Book(val title: String, val author: String?, val pages: Int, val genre: String?, val series: String?)

    @Serializable
    data class Mark(val kind: String, val x: Double, val y: Double, val w: Double, val h: Double)

    @Serializable
    data class Title(val x: Double, val y: Double, val w: Double, val h: Double, val lines: List<String>, val size: Double)

    @Serializable
    data class Author(val x: Double, val y: Double, val w: Double, val h: Double, val text: String, val size: Double, val across: Boolean)

    @Serializable
    data class Layout(val width: Double, val height: Double, val style: String, val binding: String, val marks: List<Mark>, val title: Title, val author: Author?)

    private fun key(entry: Enum<*>) = entry.name.lowercase()

    @Test fun `each spine is laid out as on the website`() = replay<Book, Layout>("spine-layouts") { q ->
        Spines.layout(q.title, q.author, q.pages, q.genre, q.series).run {
            Layout(
                width, height, key(style), key(binding), marks.map { Mark(key(it.kind), it.box.x, it.box.y, it.box.w, it.box.h) },
                title.run { Title(box.x, box.y, box.w, box.h, lines, size) }, author?.run { Author(box.x, box.y, box.w, box.h, text, size, across) },
            )
        }
    }

    @Serializable
    data class Pages(val copy: Int?, val book: Int?)

    @Test fun `how long a book is taken to be`() = replay<Pages, Int>("spine-pages") { Spines.pages(it.copy, it.book) }

    @Serializable
    data class Colors(val base: String?, val accent: String?, val ink: String?)

    private fun SpinePalette.asked() = Colors(base, accent, ink)

    @Test fun `what a spine is painted with`() = replay<Colors, SpinePaint>("spine-paints") { Spines.paint(SpinePalette(it.base!!, it.accent!!, it.ink!!)) }

    @Test fun `the cloth of a book whose cover nobody read`() = replay<String, Colors>("spine-cloths") { Spines.cloth(it).asked() }

    @Test fun `only colors that can be read count`() = replay<Colors, Colors?>("spine-palettes") { Spines.checked(it.base, it.accent, it.ink)?.asked() }

    @Serializable
    data class InSeries(val series: String?, val genre: String?)

    @Test fun `the genre a series' spines share`() = replay<List<InSeries>, Map<String, String>>("series-genres") { books -> Series.genres(books.map { it.series?.let(Series::key) to it.genre }) }

    @Test fun `as many stand in a row as fit`() {
        assertEquals(emptyList<List<Int>>(), Spines.rows(emptyList(), 100.0, 2.0))
        assertEquals("the last one fits to the very edge", listOf(listOf(0, 1, 2)), Spines.rows(listOf(32.0, 32.0, 32.0), 100.0, 2.0))
        assertEquals(listOf(listOf(0, 1), listOf(2)), Spines.rows(listOf(32.0, 32.0, 33.0), 100.0, 2.0))
        assertEquals("one that's wider than a row has it alone", listOf(listOf(0), listOf(1), listOf(2)), Spines.rows(listOf(10.0, 140.0, 10.0), 100.0, 2.0))
    }
}
