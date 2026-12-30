package live.bookworms.rules

import kotlinx.serialization.Serializable
import org.junit.Assert.assertEquals
import org.junit.Test

/** A copy in the libraries the website's cases ask about. */
@Serializable
internal data class KnownCopy(
    val id: String, val status: String, val updatedAt: String, val finishedOn: String?, val title: String, val subtitle: String?, val authors: List<String>, val rating: Int?,
    val percent: Double, val libraryPlace: Int, val readPlace: Int, val comicKind: String?, val ownGenre: String?, val subjects: List<String>,
    val bookSeries: String?, val bookPosition: Double?, val bookCount: Int?, val ownSeries: String?, val ownPosition: Double?, val titleSeries: Named?,
    val stackId: String?, val stackPlace: Int,
) {
    @Serializable
    data class Named(val name: String, val position: Double?, val count: Int?)

    fun book() = ShelfBook(
        id, status, updatedAt, finishedOn,
        SeriesSource(title, subtitle, authors, bookSeries, bookPosition, bookCount, ownSeries, ownPosition, titleSeries?.run { TitleSeries(name, position, count) }),
        rating, percent, libraryPlace, readPlace, comicKind, Genres.of(ownGenre, subjects, comicKind), stackId, stackPlace,
    )
}

class ArrangementTest {
    @Serializable
    data class Gap(val id: String, val title: String, val coverUrl: String?, val position: Double?)

    @Serializable
    data class Own(val id: String, val name: String, val entryIds: List<String>)

    private val libraries = known<List<KnownCopy>>("library-books").mapValues { (_, copies) -> copies.map { it.book() } }
    private val missing = known<List<Gap>>("library-missing").mapValues { (_, gaps) -> gaps.map { MissingBook(it.id, it.title, it.coverUrl, it.position) } }
    private val shelves = known<List<Own>>("library-shelves").values.single().map { OwnShelf(it.id, it.name, it.entryIds) }

    @Serializable
    data class Question(val library: String, val arrangement: String, val missing: Boolean, val shelves: Boolean)

    @Serializable
    data class Note(val key: String, val summary: String, val missing: List<String>)

    @Serializable
    data class Section(val key: String, val title: String, val ids: List<String>, val series: Note?, val count: String?)

    @Test fun `every grouping in every order stands as on the website`() = replay<Question, List<Section>>("library-arranged") { q ->
        Arrangement.sections(libraries.getValue(q.library), LibraryArrangement.parse(q.arrangement), if (q.missing) missing else emptyMap(), if (q.shelves) shelves else emptyList())
            .map { Section(it.key, it.title, it.ids, it.series?.run { Note(key, summary, this.missing.map { gap -> gap.id }) }, it.count) }
    }

    @Test fun `words stand in the website's order`() = replay<List<String>, List<String>>("sorting") { it.sortedWith(Sorting::compare) }

    @Serializable
    data class Choices(val by: List<By>, val orders: List<Named>, val kinds: List<Named>)

    @Serializable
    data class By(val key: String, val label: String, val orders: List<String>)

    @Serializable
    data class Named(val key: String, val label: String)

    @Test fun `offers what the website offers`() = replay<String, Choices>("library-choices") {
        Choices(GroupBy.entries.map { By(it.key, it.label, it.orders.map(InsideOrder::key)) }, InsideOrder.entries.map { Named(it.key, it.label) }, BookKind.entries.map { Named(it.key, it.label) })
    }

    @Serializable
    data class Plain(val by: String, val order: String, val stackSeries: Boolean)

    @Serializable
    data class Offer(val why: String, val button: String, val to: String, val places: Boolean)

    @Serializable
    data class Read(val arrangement: Plain, val text: String, val normal: Plain, val offer: Offer?)

    @Test fun `reads what was kept, and offers the way back to your order`() = replay<String?, Read>("library-arrangement") { kept ->
        fun LibraryArrangement.plain() = Plain(by.key, order.key, stackSeries)
        val arrangement = LibraryArrangement.parse(kept)
        Read(arrangement.plain(), arrangement.text, arrangement.normalized.plain(), arrangement.offer()?.run { Offer(why, button, this.arrangement.text, places) })
    }

    @Serializable
    data class Filter(val library: String, val query: String, val status: String?, val kind: String?)

    @Test fun `finds what the website finds`() = replay<Filter, List<String>>("library-filter") { q ->
        Bookcase.matches(libraries.getValue(q.library), q.query, q.status, BookKind.entries.find { it.key == q.kind }).map { it.id }
    }

    @Serializable
    data class Kinds(val comics: Int, val books: Int, val picked: String?)

    @Test fun `asks for books or comics when there are both`() = replay<Kinds, Boolean>("library-kinds") { q ->
        val book = ShelfBook("", "reading", "", null)
        Bookcase.offersKind(List(q.comics) { book.copy(comicKind = "issue") } + List(q.books) { book }, BookKind.entries.find { it.key == q.picked })
    }

    @Serializable
    data class Fold(val folded: List<String>, val key: String, val fold: Boolean)

    @Test fun `remembers the last sixty folds`() = replay<Fold, List<String>>("library-folds") { Bookcase.toggleFold(it.folded, it.key, it.fold) }

    @Test fun `a book whose status this version doesn't know stands nowhere`() {
        val books = listOf(ShelfBook("b", "paused", "2026-12-28", null), ShelfBook("a", "reading", "2026-12-27", null))
        for (by in GroupBy.entries) assertEquals(by.key, listOf("a"), Arrangement.sections(books, LibraryArrangement(by)).flatMap { it.ids })
    }
}
