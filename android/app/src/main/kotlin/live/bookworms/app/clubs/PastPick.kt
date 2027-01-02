package live.bookworms.app.clubs

import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.runtime.Composable
import androidx.compose.ui.Modifier
import androidx.compose.ui.unit.dp
import kotlinx.serialization.Serializable
import live.bookworms.app.data.Club
import live.bookworms.app.design.PickField
import live.bookworms.app.design.Theme
import live.bookworms.app.friends.found
import live.bookworms.rules.BookTitles
import live.bookworms.rules.ClubPastBooks
import live.bookworms.rules.FoundBook
import live.bookworms.rules.ReadWhen

/** A book that's to go on the club's shelf, and when the club read it. */
@Serializable
internal data class PastPick(val book: FoundBook, val read: ReadWhen = ReadWhen())

/** Any edition of a book is the same one on a club's shelf, as the database has it: by its title and who wrote it. Without an author the title says it. */
internal fun sameBook(title: String, authors: List<String>, other: String, others: List<String>): Boolean {
    val (one, two) = authors.firstOrNull() to others.firstOrNull()
    return BookTitles.key(title) == BookTitles.key(other) && (one == null || two == null || BookTitles.key(one) == BookTitles.key(two))
}

internal fun FoundBook.isSame(book: FoundBook) = bookId != null && bookId == book.bookId || sameBook(title, authors, book.title, book.authors)

/** Where the club has this already, in any edition. One that's up next can move to what it has read. */
internal fun Club.place(book: FoundBook): String? = when {
    current?.book?.found?.isSame(book) == true -> "Reading now"
    finished.any { it.book.found.isSame(book) } -> "On the shelf"
    else -> null
}

/** The year a club [read] a book, then the month for somebody who remembers it (ReadWhenPickers on the iPhone). */
@Composable
internal fun ReadWhenPick(title: String, read: ReadWhen, today: String, enabled: Boolean = true, change: (ReadWhen) -> Unit) {
    // What somebody said somewhere else can be from longer ago, and stays.
    val years = (ClubPastBooks.years(today) + listOfNotNull(read.year)).distinct().sortedDescending()
    val year = @Composable { room: Modifier ->
        PickField("Year", listOf("Not sure") + years.map { "$it" }, read.year?.let { years.indexOf(it) + 1 } ?: 0, room, says = "Year, $title", enabled = enabled) { change(read.inYear(years.getOrNull(it - 1), today)) }
    }
    val month = read.year?.let { (ClubPastBooks.months(it, today) + listOfNotNull(read.month)).distinct().sorted() }?.let { months ->
        @Composable { room: Modifier ->
            PickField("Month", listOf("Just the year") + months.map(ClubPastBooks::monthName), read.month?.let { months.indexOf(it) + 1 } ?: 0, room, says = "Month, $title", enabled = enabled) { change(read.copy(month = months.getOrNull(it - 1))) }
        }
    }
    if (Theme.largeText) Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
        year(Modifier)
        month?.invoke(Modifier)
    } else Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
        year(Modifier.weight(1f))
        if (month == null) Spacer(Modifier.weight(1f)) else month(Modifier.weight(1f))
    }
}
