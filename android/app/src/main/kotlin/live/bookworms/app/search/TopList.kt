package live.bookworms.app.search

import live.bookworms.app.data.MyClub
import live.bookworms.app.data.ShelfRow
import live.bookworms.app.library.idOf
import live.bookworms.app.library.key
import live.bookworms.rules.Author
import live.bookworms.rules.AuthorSearch
import live.bookworms.rules.BookSeries
import live.bookworms.rules.ComicSeries
import live.bookworms.rules.FoundBook
import live.bookworms.rules.Friends
import live.bookworms.rules.Person
import live.bookworms.rules.SearchMatch
import live.bookworms.rules.SearchPlace
import live.bookworms.rules.SeriesSearch
import live.bookworms.rules.TopEntry
import live.bookworms.rules.TopGroup
import live.bookworms.rules.TopKind
import live.bookworms.rules.TopResults

/** A line of Search's one list. */
internal sealed interface TopRow {
    /** What it's known by in the list. */
    val key: String

    data class Mine(val row: ShelfRow) : TopRow {
        override val key get() = "yours ${row.id}"
    }

    data class Found(val book: FoundBook) : TopRow {
        override val key get() = "book ${book.key}"
    }

    data class OfSeries(val series: BookSeries) : TopRow {
        override val key get() = "series ${series.key} ${series.author}"
    }

    data class By(val author: Author) : TopRow {
        override val key get() = "author ${AuthorSearch.key(author.name)}"
    }

    data class Comic(val series: ComicSeries) : TopRow {
        override val key get() = "comic ${series.key}"
    }

    data class Somebody(val person: Person) : TopRow {
        override val key get() = "person ${person.id}"
    }

    data class Club(val club: MyClub) : TopRow {
        override val key get() = "club ${club.id}"
    }

    data class Page(val place: SearchPlace) : TopRow {
        override val key get() = "page ${place.id}"
    }
}

/** So many of your books are looked through for one list. */
private const val MOST_MINE = 100
private const val MOST_AUTHORS = 8
private const val MOST_SERIES = 8

/** Your own books that fit. The ones [kept] were added right here, and stay where they were among what was found. */
internal fun yours(query: String, shelf: List<ShelfRow>, kept: Set<String>): List<ShelfRow> =
    SearchMatch.library(query, shelf, MOST_MINE) { SearchMatch.Item(it.book.title, it.book.authors, it.ownSeriesName ?: it.book.seriesName) }.filterNot { it.bookId in kept }

/** What the catalogs found, without your own listed beside them. They answered before you added some, which are [known] by now. */
internal fun fresh(found: List<FoundBook>, mine: List<ShelfRow>, known: Map<String, String>): List<FoundBook> {
    val ids = mine.map { it.bookId }.toSet()
    return SearchMatch.withoutShown(found, mine.map { SearchMatch.bookKey(it.book.title, it.book.authors.firstOrNull()) }.toSet()).filterNot { known.idOf(it) in ids }
}

/** The series among your own books, then the catalog's. */
internal fun series(query: String, shelf: List<ShelfRow>, found: List<BookSeries>, limit: Int): List<BookSeries> =
    SeriesSearch.merge(SeriesSearch.library(query, shelf.map { it.authorCopy() }), found, limit)

/** The authors of your own books, then the catalog's. */
internal fun authors(query: String, shelf: List<ShelfRow>, found: List<Author>, limit: Int): List<Author> =
    AuthorSearch.merge(AuthorSearch.inLibrary(query, shelf) { it.book.authors }, found, limit)

/** Your [friends] by that name, who are there at once, then everybody else who was found. */
internal fun people(query: String, friends: List<Person>, found: List<Person>): List<Person> {
    val ids = friends.mapTo(HashSet()) { it.id }
    return Friends.match(friends, query) + found.filter { it.id !in ids }
}

/** So many of your clubs that fit. */
private const val MOST_CLUBS = 20

/** Your clubs that fit. Nobody finds one they aren't in. */
internal fun clubs(query: String, clubs: List<MyClub>): List<MyClub> = SearchMatch.clubs(query, clubs, MOST_CLUBS, { it.name }, { it.description })

/**
 * The best of every kind for [query], in the order [TopResults] gives them (topRows in the iPhone's
 * SearchView). Yours fit as you type, and what a catalog found joins when it comes.
 */
internal fun topRows(query: String, shelf: List<ShelfRow>, found: FoundNow, kept: Set<String> = emptySet(), known: Map<String, String> = emptyMap(), friends: List<Person> = emptyList(), clubs: List<MyClub> = emptyList()): List<TopRow> {
    fun score(title: String, others: List<String?> = emptyList()) = TopResults.foundScore(query, title, others)
    val yours = yours(query, shelf, kept)
    val mine = yours.map { TopEntry(it, score(it.book.title, it.book.authors + (it.ownSeriesName ?: it.book.seriesName)), own = true) }
    val books = fresh(found.books, yours, known).map { TopEntry(it, score(it.title, it.authors)) }
    val series = series(query, shelf, found.bookSeries, MOST_SERIES).map { TopEntry(it, score(it.name, listOf(it.author)), own = it.libraryCount > 0) }
    val authors = authors(query, shelf, found.authors, MOST_AUTHORS).map { TopEntry(it, TopResults.authorScore(query, it), own = it.libraryCount > 0) }
    // Whoever wrote the book you typed comes along.
    val titles = mine.map { it.score to it.item.book.authors.firstOrNull() } + series.map { it.score to it.item.author } + books.map { it.score to it.item.authors.firstOrNull() }
    val writers = TopResults.withAuthorOfTop(authors, TopResults.authorOfTop(authors.map { it.score }, titles)) { name ->
        Author(name, libraryCount = AuthorSearch.byAuthor(shelf, name) { it.book.authors }.size)
    }
    fun <T> group(kind: TopKind, entries: List<TopEntry<T>>, row: (T) -> TopRow) = TopGroup(kind, entries.map { TopEntry(row(it.item), it.score, it.own) })
    return TopResults.list(
        listOf(
            group(TopKind.Library, mine, TopRow::Mine),
            group(TopKind.Series, series, TopRow::OfSeries),
            group(TopKind.Book, books, TopRow::Found),
            group(TopKind.Author, writers, TopRow::By),
            group(TopKind.Comic, found.comics.map { TopEntry(it, score(it.name)) }, TopRow::Comic),
            group(TopKind.Club, clubs(query, clubs).map { TopEntry(it, score(it.name, listOf(it.description)), own = true) }, TopRow::Club),
            group(TopKind.Person, people(query, friends, found.people).map { TopEntry(it, TopResults.personScore(query, it.displayName, it.username), own = it in friends) }, TopRow::Somebody),
            group(TopKind.Place, SearchMatch.places(query).map { TopEntry(it, score(it.title, listOf(it.words))) }, TopRow::Page),
        ),
    )
}
