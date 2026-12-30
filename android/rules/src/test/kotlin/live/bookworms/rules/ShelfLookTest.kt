package live.bookworms.rules

import kotlinx.serialization.Serializable
import org.junit.Test

class ShelfLookTest {
    @Serializable
    data class Shade(val color: String, val alpha: Double)

    @Serializable
    data class Board(val top: Shade, val faceFrom: Shade, val faceTo: Shade, val edge: Shade)

    @Serializable
    data class Labels(val fill: Shade, val ink: Shade, val quiet: Shade, val star: Shade)

    @Serializable
    data class Wood(val from: String, val to: String)

    @Serializable
    data class Style(val label: String, val board: Board?, val labels: Labels?, val wood: Wood?)

    private fun Tint.told() = Shade(color, alpha)

    @Test fun `every shelf is made of what it is on the website`() = replay<String, Style>("shelf-styles") { key ->
        val style = ShelfStyle.entries.single { it.key == key }
        Style(
            style.label, style.board?.run { Board(top.told(), from.told(), to.told(), edge.told()) },
            style.labels?.run { Labels(fill.told(), ink.told(), quiet.told(), star.told()) }, style.wood?.run { Wood(first, second) },
        )
    }

    @Test fun `what can stand behind it, and its edges`() = replay<String, List<List<String>>>("shelf-choices") { of ->
        if (of == "backs") ShelfBack.entries.map { listOf(it.key, it.label) } else ShelfEdge.entries.map { listOf(it.key, it.label) }
    }

    @Serializable
    data class Row(val bookcase_shelf: String?, val bookcase_back: String?, val bookcase_edge: String?)

    @Serializable
    data class Look(val shelf: String, val back: String, val edge: String)

    @Test fun `anything that can't be read is the plain look`() = replay<Row, Look>("shelf-look-rows") {
        ShelfLook.of(it.bookcase_shelf, it.bookcase_back, it.bookcase_edge).run { Look(style.key, back.key, edge.key) }
    }

    @Serializable
    data class Book(val title: String, val author: String?, val status: String, val percent: Double, val rating: Int?, val number: Double?, val year: String?)

    @Serializable
    data class Words(val number: String?, val title: String, val stars: Int?, val percent: Double?, val text: String?, val end: String?)

    private fun ShelfLabel.told() = Words(number, title, (second as? SecondLine.Stars)?.rating, (second as? SecondLine.Progress)?.percent, (second as? SecondLine.Text)?.text, end)

    @Test fun `what a book's label says`() = replay<Book, Words>("shelf-label-books") {
        ShelfLabel.book(it.title, it.author, it.status, it.percent, it.rating, it.number?.let { number -> "#${Series.number(number)}" }, it.year).told()
    }

    @Serializable
    data class Stack(val name: String, val count: Int, val years: String?)

    @Test fun `what a stack's says`() = replay<Stack, Words>("shelf-label-stacks") { ShelfLabel.stack(it.name, it.count, it.years).told() }

    @Serializable
    data class Missing(val title: String, val number: Double?)

    @Test fun `what one says under a book you don't have`() = replay<Missing, Words>("shelf-label-missing") { ShelfLabel.missing(it.title, it.number).told() }

    @Test fun `the stars of a stack are its books' together`() = replay<List<Int?>, Int?>("shelf-ratings") { ShelfLabel.rating(it) }
}
