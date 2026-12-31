package live.bookworms.rules

import kotlinx.serialization.Serializable

// Your books in numbers, as the website counts them (src/domain/book-numbers.ts, answered by
// /api/v1/numbers). Android draws the answer and has no counting rule of its own.

/** A year, or all time. */
@Serializable
data class NumbersScope(val kind: String, val year: Int? = null) {
    /** How a question names it: "all", "2026". */
    val param: String get() = year?.toString() ?: "all"
    val label: String get() = year?.toString() ?: "All time"
}

/** One number and the books behind it. */
@Serializable
data class NumbersGroup(
    /** What it is within its chart: a genre's slug, an author's name key, "2010", "under-200". */
    val key: String,
    val label: String,
    val books: Int,
    val rated: Int,
    /** In stars, to one decimal. */
    val average: Double? = null,
    /** 0 to 1: its size against the biggest of its chart. */
    val bar: Double,
    /** The books behind it, best rated first. */
    val ids: List<String>,
    /** What the page of those books is called, and says under it. */
    val heading: String,
    val line: String,
)

/** A book named as an answer: "Frankenstein, 1818". */
@Serializable
data class NumbersFact(val id: String, val title: String, val detail: String)

/** A finished book, as the lists of the page show it. */
@Serializable
data class NumbersBook(
    val id: String,
    val title: String,
    val authors: List<String>,
    val coverUrl: String? = null,
    /** 1 to 10 (half stars). */
    val rating: Double? = null,
    /** YYYY-MM-DD, or null when no day was given. */
    val finishedOn: String? = null,
) {
    val stars: Int? get() = rating?.let { Math.round(it).toInt() }
}

/** Which chart a number is in. */
@Serializable
enum class NumbersChart { ALL, RATING, GENRE, AUTHOR, DECADE, LENGTH, FORMAT }

/** The orders a list of books can take. */
enum class NumbersOrder(val label: String) { RATING("Highest rated"), FINISHED("Latest finish"), TITLE("Title") }

/** Everything the page shows. */
@Serializable
data class BookNumbers(
    val scope: NumbersScope,
    /** Years with a finished book, newest first. */
    val years: List<Int>,
    val all: NumbersGroup,
    val pages: Int,
    val seconds: Int,
    val ratings: Ratings,
    val genres: Genres,
    val authors: Authors,
    val decades: Decades,
    val length: Length,
    /** Every book a group names, by id. */
    val library: Map<String, NumbersBook>,
) {
    /** Ten [bars], half a star to five. */
    @Serializable
    data class Ratings(val bars: List<NumbersGroup>, val rated: Int, val most: NumbersGroup? = null, val five: NumbersGroup, val unrated: NumbersGroup)

    @Serializable
    data class Genres(val most: List<NumbersGroup>, val best: List<NumbersGroup>, val none: NumbersGroup? = null)

    @Serializable
    data class Authors(
        val most: List<NumbersGroup>,
        val best: List<NumbersGroup>,
        /** How many different authors, also beyond the list. */
        val count: Int,
        /** A year only: authors with nothing finished before it. Its `books` counts the authors. */
        val fresh: NumbersGroup? = null,
    )

    @Serializable
    data class Decades(val bars: List<NumbersGroup>, val best: NumbersGroup? = null, val oldest: NumbersFact? = null, val newest: NumbersFact? = null)

    @Serializable
    data class Length(val bars: List<NumbersGroup>, val averagePages: Int? = null, val longest: NumbersFact? = null, val formats: List<NumbersGroup>)

    /** The group a tap opened, or null when nothing fits any more. */
    fun group(chart: NumbersChart, key: String): NumbersGroup? = when (chart) {
        NumbersChart.ALL -> return all
        NumbersChart.RATING -> ratings.bars + ratings.unrated
        NumbersChart.GENRE -> genres.most + listOfNotNull(genres.none)
        NumbersChart.AUTHOR -> authors.most + authors.best + listOfNotNull(authors.fresh)
        NumbersChart.DECADE -> decades.bars
        NumbersChart.LENGTH -> length.bars
        NumbersChart.FORMAT -> length.formats
    }.firstOrNull { it.key == key }
}

/** The few lines a card shows before the page is opened. */
@Serializable
data class NumbersTeaser(
    val scope: NumbersScope,
    val books: Int,
    /** Up to three, most read first. */
    val genres: List<Genre>,
    val author: Author? = null,
    val average: Double? = null,
) {
    @Serializable
    data class Genre(val slug: String, val label: String, val books: Int)

    @Serializable
    data class Author(val name: String, val books: Int)
}

/** What /api/v1/numbers answers. */
@Serializable
data class ReaderNumbers(
    val numbers: BookNumbers,
    val teaser: NumbersTeaser? = null,
    val orders: Orders,
    /** False for a reader who keeps their reading days to themselves: all time is all there is. */
    val datesShown: Boolean = true,
) {
    /** Every book of the answer by id, in the orders besides best rated. */
    @Serializable
    data class Orders(val finished: List<String>, val title: List<String>)

    /** A group's books. Best rated first is the group's own order; the others follow the website's lists, so no ordering rule is written here. */
    fun books(group: NumbersGroup, order: NumbersOrder): List<NumbersBook> {
        val books = group.ids.mapNotNull { numbers.library[it] }
        val list = when (order) {
            NumbersOrder.RATING -> return books
            NumbersOrder.FINISHED -> orders.finished
            NumbersOrder.TITLE -> orders.title
        }
        val place = list.withIndex().associate { (at, id) -> id to at }
        return books.sortedBy { place[it.id] ?: Int.MAX_VALUE }
    }
}
