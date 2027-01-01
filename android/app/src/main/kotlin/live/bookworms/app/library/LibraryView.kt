package live.bookworms.app.library

import androidx.compose.ui.state.ToggleableState
import live.bookworms.app.data.MyShelf
import live.bookworms.app.data.ShelfRow
import live.bookworms.app.friends.KnownLoans
import live.bookworms.rules.Arrangement
import live.bookworms.rules.BookKind
import live.bookworms.rules.BookTags
import live.bookworms.rules.Bookcase
import live.bookworms.rules.GroupBy
import live.bookworms.rules.Keepsake
import live.bookworms.rules.Lending
import live.bookworms.rules.LibraryArrangement
import live.bookworms.rules.LoanKind
import live.bookworms.rules.MissingBook
import live.bookworms.rules.OnShelf
import live.bookworms.rules.OrderOffer
import live.bookworms.rules.OwnShelf
import live.bookworms.rules.OwnShelves
import live.bookworms.rules.ProfileBookcase
import live.bookworms.rules.Series
import live.bookworms.rules.ShelfAudience
import live.bookworms.rules.ShelfBook
import live.bookworms.rules.ShelfLabel
import live.bookworms.rules.ShelfOrder
import live.bookworms.rules.ShelfSection
import live.bookworms.rules.SpineLayout
import live.bookworms.rules.StackRef
import live.bookworms.rules.StackedShelf
import live.bookworms.rules.Stacks
import live.bookworms.rules.TagCount
import live.bookworms.rules.TagIndex
import live.bookworms.rules.Words

/** How the books on a shelf show. */
enum class Layout(val key: String, val label: String) { Covers("covers", "Covers"), Spines("spines", "Spines"), List("list", "List") }

/** A book on its shelf. [place] is its number in its series there, "#2.5", and [year] when it was read, in a stack that reaches over several. */
data class Standing(val row: ShelfRow, val place: String? = null, val year: String? = null, /** For a copy that's lent or borrowed: who has it, in place of your stars or your place in it. */ val loan: ShelfLabel? = null)

/** Books stacked under one name, on a shelf. [rows] are in the stack's order. */
data class StackView(val ref: StackRef, val name: String, val rows: List<ShelfRow>, /** "2024–26", when they were read over more than one year. */ val years: String?) {
    /** Its id, when it's one you made. */
    val own: String? get() = (ref as? StackRef.Own)?.id

    val ids: Set<String> get() = rows.mapTo(LinkedHashSet()) { it.id }

    /** All, some or none of them, of what's [picked]. */
    fun picked(picked: Set<String>): ToggleableState = rows.count { it.id in picked }.let { if (it == 0) ToggleableState.Off else if (it == rows.size) ToggleableState.On else ToggleableState.Indeterminate }

    /** "3 books, read 2024–26". */
    val says: String get() = Words.counted(rows.size, "book") + years?.let { ", read $it" }.orEmpty()
}

/** What stands in one place on a shelf. */
sealed interface Placed {
    data class One(val standing: Standing) : Placed
    data class Stacked(val stack: StackView) : Placed
}

/** Where the books of this shelf went that are in a stack on another one, and how to get there. */
data class ElsewhereLine(val ref: StackRef, val words: String)

data class SectionView(
    val key: String,
    val title: String,
    /** "12 books". */
    val count: String,
    /** Also those inside a stack, or in one on another shelf. */
    val books: List<Standing>,
    /** How far you are in the series this shelf is, in place of the count. */
    val summary: String? = null,
    val missing: List<MissingBook> = emptyList(),
    val folded: Boolean = false,
    /** What stands there: books, and stacks of them. */
    val on: List<Placed> = books.map(Placed::One),
    val elsewhere: List<ElsewhereLine> = emptyList(),
    /** How they stand spine-out, by the copy's id, and a missing one's by the book's. Only while they do. */
    val spines: Map<String, SpineLayout> = emptyMap(),
    /** The keepsakes before each thing on it, and after the last. */
    val gaps: List<List<Keepsake>> = emptyList(),
) {
    /** All that stands there in order: books, stacks, places for books you don't have, and keepsakes among them. */
    val stands: List<Stands> by lazy {
        val books = on.map(Stands::Book) + missing.map(Stands::Missing)
        if (gaps.isEmpty()) books else gaps.flatMapIndexed { i, gap -> gap.map { Stands.Keep(it, last = i == books.size) } + listOfNotNull(books.getOrNull(i)) }
    }

    /** What you're reading keeps its covers among the spines, with how far you are under them. */
    fun shownAs(layout: Layout): Layout = if (layout == Layout.Spines && key == "reading") Layout.Covers else layout

    /** The same, but its covers too until its [spines] are known. */
    fun standsAs(layout: Layout): Layout = shownAs(layout).let { if (it == Layout.Spines && spines.isEmpty()) Layout.Covers else it }
}

/** One of your own shelves, to open, and how many of your books are on it. */
data class ShelfCount(val id: String, val name: String, val books: Int)

/** The shelf of your own that's open. */
data class OpenShelf(val id: String, val name: String, val description: String?, val order: ShelfOrder, val audience: ShelfAudience)

/** The shelf of what you lend, or of what you have from friends, to open, and how many are on it. */
data class LoanCount(val kind: LoanKind, val books: Int)

/** What the Library shows: your books on their shelves, what narrows them, and what you picked. */
data class LibraryView(
    val sections: List<SectionView>,
    val query: String,
    val status: String?,
    val kind: BookKind?,
    val tag: String?,
    /** Every tag you use, to narrow by. */
    val tags: List<TagCount>,
    /** You have books and comics. */
    val offersKind: Boolean,
    val arrangement: LibraryArrangement,
    val layout: Layout,
    /** A shelf can be folded. Not in a search, which shows every book it found. */
    val folds: Boolean,
    val total: Int,
    val shown: Int,
    /** In your whole library. */
    val books: Int,
    /** The picked books among those that show. Null when you aren't picking. */
    val picked: Set<String>? = null,
    /** How many books have no genre yet, while they're looked up. */
    val findingGenres: Int? = null,
    /** How to get back to your own order. */
    val offer: OrderOffer? = null,
    /** Your own shelves, in your order. */
    val shelves: List<ShelfCount> = emptyList(),
    /** Then it's all that shows, and [total] counts its books. */
    val shelf: OpenShelf? = null,
    /** The two that fill themselves, while there's something on them. */
    val loans: List<LoanCount> = emptyList(),
    /** The open one of those. Then no [shelf] of your own is. */
    val loan: LoanKind? = null,
    /** While the layout is [Layout.Spines]. */
    val bindery: Bindery? = null,
) {
    /** Your whole library, and not one shelf of it. */
    val whole: Boolean get() = shelf == null && loan == null

    /** The open shelf's name. */
    val openName: String? get() = shelf?.name ?: loan?.label

    /** Only some of your books show. */
    val narrowed: Boolean get() = query.isNotEmpty() || status != null || kind != null || tag != null
    val allPicked: Boolean get() = picked?.size == shown

    /** "Read, Comics", without what you typed. */
    val filterName: String? get() = listOfNotNull(status?.let(Bookcase::title), kind?.label, tag).joinToString().ifEmpty { null }

    /** While it's by genre: that they're being looked up, or how to set one yourself. */
    val genreNote: String? get() = when {
        findingGenres != null -> "Finding genres for ${Words.counted(findingGenres, "book")}… Shelves fill in as they’re found."
        sections.any { it.key == "genre-none" } -> "To shelve a book yourself, open it and choose Edit details in its ⋯ menu."
        else -> null
    }

    /** "“dune”, Read: 1 of 52 books". */
    val note: String get() = "${listOfNotNull(query.ifEmpty { null }?.let { "“$it”" }, filterName).joinToString()}: ${Words.formatCount(shown)} of ${Words.counted(total, "book")}"
}

/** What a [LibraryView] is made of. */
internal data class Asked(
    val rows: List<ShelfRow>? = null,
    val tags: TagIndex? = null,
    val query: String = "",
    val status: String? = null,
    val kind: BookKind? = null,
    val tag: String? = null,
    val picked: Set<String>? = null,
    val arrangement: LibraryArrangement = LibraryArrangement(),
    val layout: Layout = Layout.Covers,
    val folded: List<String> = emptyList(),
    /** The catalog's books of your series, by the series' key. */
    val inSeries: Map<String, List<MissingBook>> = emptyMap(),
    val findingGenres: Boolean = false,
    val shelves: List<MyShelf>? = null,
    /** The open one. */
    val shelf: String? = null,
    val loans: KnownLoans = KnownLoans(),
    /** Of these one is open. */
    val loan: LoanKind? = null,
    val shelfOrder: ShelfOrder = ShelfOrder.Mine,
    /** Your stacks' names, by their ids. */
    val stacks: Map<String, String> = emptyMap(),
    /** The keys of the shelves that stand before the others, on somebody's page. */
    val pinned: List<String> = emptyList(),
)

/** Lays a library out. It keeps what depends on your books alone, so typing in the search box doesn't work it out again. */
internal class Layouter {
    private class Library(val rows: List<ShelfRow>) {
        val byId = rows.associateBy { it.id }
        val books: List<ShelfBook> = rows.shelfBooks()
        val bookById = books.associateBy { it.id }
        val bookIds = rows.mapTo(HashSet()) { it.bookId }
        val bindery by lazy { Bindery(books) }
        val places by lazy { books.associate { it.id to Series.of(it.about)?.position?.let { place -> "#${Series.number(place)}" } } }
    }

    private var library: Library? = null

    fun view(asked: Asked, rows: List<ShelfRow>, today: String = ""): LibraryView {
        val library = library?.takeIf { it.rows === rows } ?: Library(rows).also { library = it }
        val query = asked.query.trim().takeIf { Bookcase.searchKey(it).isNotEmpty() }.orEmpty()
        // Until your tags are known, none can say which books to leave out.
        val tag = asked.tag?.let { asked.tags?.all?.find { known -> BookTags.key(known.tag) == BookTags.key(it) }?.tag }
        val searching = query.isNotEmpty() || asked.status != null || tag != null
        val narrowed = searching || asked.kind != null

        val tagged = tag?.let { asked.tags?.books(it) }
        val open = asked.shelf?.let { id -> asked.shelves?.find { it.id == id } }
        val loans = Lending.ownShelves(asked.loans.lending.orEmpty(), asked.loans.borrowing.orEmpty(), rows.map { it.id to it.bookId }, today)
        val loan = loans.find { it.kind == asked.loan }
        val whole = open == null && loan == null
        val from = (open?.books ?: loan?.groups?.flatMap { it.labels.keys })?.mapNotNull(library.bookById::get) ?: library.books
        val shown = Bookcase.matches(from, query, asked.status, asked.kind).filter { Bookcase.knows(it.status) && (tagged == null || it.id in tagged) }
        val missing = if (narrowed || !whole) emptyMap() else asked.inSeries.mapValues { (_, books) -> books.filter { it.id !in library.bookIds } }
        val folds = !searching && whole && asked.picked == null
        val thing = if (asked.kind == BookKind.Comics) "comic" else "book"
        val ids = asked.picked?.let { shown.mapTo(HashSet()) { book -> book.id } }
        val sections = when {
            loan != null -> shown.mapTo(HashSet()) { it.id }.let { left -> loan.groups.map { group -> ShelfSection("loans ${group.title}", group.title, group.labels.keys.filter { it in left }) }.filter { it.ids.isNotEmpty() } }
            open == null -> Arrangement.sections(shown, asked.arrangement, missing, asked.shelves.orEmpty().map { OwnShelf(it.id, it.name, it.books) }).let(ProfileBookcase(pinned = asked.pinned)::pinnedFirst).eachItsOwnKey()
            shown.isEmpty() -> emptyList()
            else -> listOf(ShelfSection("shelf-${open.id}", open.name, OwnShelves.sorted(shown, asked.shelfOrder).map { it.id }))
        }
        // Your own stacks stand in your whole library alone, and a series' also among its comics or its books.
        val names = if (narrowed || !whole) emptyMap() else asked.stacks
        val bySeries = asked.arrangement.stackSeries && !searching && whole
        val stacked = if (names.isEmpty() && !bySeries) null else Stacks.layout(sections, library.books, names, bySeries)
        val labels = loan?.groups.orEmpty().flatMap { it.labels.entries }.associate { it.key to it.value }
        val bindery = if (asked.layout == Layout.Spines) library.bindery else null
        return LibraryView(
            sections = sections.mapIndexed { i, it ->
                val section = section(it, library, thing, folded = folds && it.key in asked.folded, labels)
                stacked?.get(i)?.let { there -> section.stacked(there, library, asked.kind) { key -> sections.find { it.key == key }?.title } } ?: section
            }.map { bindery?.bind(it) ?: it },
            query = query,
            status = asked.status,
            kind = asked.kind,
            tag = tag,
            tags = asked.tags?.all.orEmpty(),
            offersKind = Bookcase.offersKind(from, asked.kind),
            arrangement = asked.arrangement,
            layout = asked.layout,
            folds = folds,
            total = from.size,
            shown = shown.size,
            books = rows.size,
            picked = asked.picked?.filterTo(LinkedHashSet()) { it in ids!! },
            findingGenres = if (asked.findingGenres && !narrowed && whole && asked.arrangement.by == GroupBy.Genre) rows.count { it.book.needsGenre }.takeIf { it > 0 } else null,
            offer = asked.arrangement.offer()?.takeIf { it.places && !narrowed && whole && rows.size > 1 },
            shelves = asked.shelves.orEmpty().map { shelf -> ShelfCount(shelf.id, shelf.name, shelf.books.count { it in library.byId }) },
            shelf = open?.run { OpenShelf(id, name, description, asked.shelfOrder, ShelfAudience.of(audience)) },
            loans = loans.map { LoanCount(it.kind, it.count) },
            loan = loan?.kind,
            bindery = bindery,
        )
    }

    /** "George R.R. Martin" and "George R. R. Martin" are two shelves whose keys come out the same, and a page can't show one key twice. */
    private fun List<ShelfSection>.eachItsOwnKey(): List<ShelfSection> {
        val seen = HashMap<String, Int>()
        return map { section ->
            val before = seen[section.key] ?: 0
            seen[section.key] = before + 1
            if (before == 0) section else section.copy(key = "${section.key} ${before + 1}")
        }
    }

    private fun SectionView.stacked(there: StackedShelf, library: Library, kind: BookKind?, titleOf: (key: String) -> String?): SectionView {
        val standing = books.associateBy { it.row.id }
        return copy(
            on = there.on.map { on ->
                when (on) {
                    is OnShelf.Book -> Placed.One(standing.getValue(on.id))
                    is OnShelf.Stack -> Placed.Stacked(StackView(on.ref, on.name, on.ids.map(library.byId::getValue), Stacks.years(on.ids.map(library.bookById::getValue))))
                }
            },
            elsewhere = there.elsewhere.map { ElsewhereLine(it.ref, Stacks.elsewhere(it.name, it.count, there.on.isEmpty(), titleOf(it.home), kind)) },
        )
    }

    private fun section(section: ShelfSection, library: Library, thing: String, folded: Boolean, loans: Map<String, ShelfLabel>) = SectionView(
        section.key,
        section.title,
        section.count ?: Words.counted(section.ids.size, thing),
        section.ids.map { Standing(library.byId.getValue(it), if (section.series != null) library.places[it] else null, loan = loans[it]) },
        section.series?.summary,
        section.series?.missing.orEmpty(),
        folded,
    )
}
