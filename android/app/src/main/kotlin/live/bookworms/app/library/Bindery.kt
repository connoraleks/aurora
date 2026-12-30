package live.bookworms.app.library

import java.util.concurrent.ConcurrentHashMap
import live.bookworms.app.data.ShelfRow
import live.bookworms.rules.MissingBook
import live.bookworms.rules.Series
import live.bookworms.rules.ShelfBook
import live.bookworms.rules.SpineLayout
import live.bookworms.rules.Spines

/** How your books look standing spine-out. It takes your whole library, because a series is bound alike, as most of its books are. */
class Bindery internal constructor(books: List<ShelfBook>) {
    private val genreOf = books.associate { it.id to it.genre }
    private val seriesOf = books.associate { it.id to Series.of(it.about)?.key }
    private val genres = Series.genres(books.map { seriesOf[it.id] to it.genre })
    /** Asked from the page and beside it. */
    private val bound = ConcurrentHashMap<String, SpineLayout>()

    private fun spine(row: ShelfRow): SpineLayout = bound.getOrPut(row.id) {
        val series = seriesOf[row.id]
        Spines.layout(row.book.title, row.book.authors.firstOrNull(), Spines.pages(row.totalPages, row.book.pageCount), series?.let(genres::get) ?: genreOf[row.id], series)
    }

    /** The section with the spines of all that stands on it, when it shows them. */
    internal fun bind(section: SectionView): SectionView {
        if (section.folded || section.shownAs(Layout.Spines) != Layout.Spines) return section
        val rows = section.on.flatMap { if (it is Placed.Stacked) it.stack.rows else listOf((it as Placed.One).standing.row) }
        val series = section.books.firstOrNull()?.let { seriesOf[it.row.id] }
        return section.copy(spines = rows.associate { it.id to spine(it) } + section.missing.associate { it.id to it.spine(series) })
    }

    private fun MissingBook.spine(series: String?) = bound.getOrPut("missing $id") { Spines.layout(title, null, Spines.pages(null, null), null, series) }
}
