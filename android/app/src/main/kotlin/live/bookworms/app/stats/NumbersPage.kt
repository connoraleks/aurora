package live.bookworms.app.stats

import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.BoxWithConstraints
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.FlowRow
import androidx.compose.foundation.layout.IntrinsicSize
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.alpha
import androidx.compose.ui.draw.clip
import androidx.compose.ui.semantics.LiveRegionMode
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.liveRegion
import androidx.compose.ui.semantics.selected
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.unit.dp
import androidx.lifecycle.Lifecycle
import androidx.lifecycle.compose.LocalLifecycleOwner
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import androidx.lifecycle.repeatOnLifecycle
import kotlinx.coroutines.flow.collectLatest
import kotlinx.coroutines.launch
import live.bookworms.app.R
import live.bookworms.app.design.Choice
import live.bookworms.app.design.ChoiceMenu
import live.bookworms.app.design.EmptyNote
import live.bookworms.app.design.Hint
import live.bookworms.app.design.PillButton
import live.bookworms.app.design.RowDivider
import live.bookworms.app.design.SmallPill
import live.bookworms.app.design.Theme
import live.bookworms.app.design.TitledCard
import live.bookworms.app.design.Waiting
import live.bookworms.app.friends.NumbersReader
import live.bookworms.app.home.twoColumns
import live.bookworms.app.library.OutOfDate
import live.bookworms.app.library.ShelfModel
import live.bookworms.app.shell.NumbersBooksKey
import live.bookworms.app.shell.SubPage
import live.bookworms.rules.BookNumbers
import live.bookworms.rules.BookWords
import live.bookworms.rules.NumbersChart
import live.bookworms.rules.NumbersFact
import live.bookworms.rules.NumbersGroup
import live.bookworms.rules.ReadingDays
import live.bookworms.rules.Words

/** Where your books in numbers lead: the books behind a number, a book's page, and your library. */
class NumbersDoors(val books: (NumbersBooksKey) -> Unit, val book: (String) -> Unit, val library: () -> Unit)

/**
 * Your books in numbers (BookNumbersView on the iPhone): what you finished by rating, genre,
 * author, decade and length, for a year or for all time. Or a [reader]'s. The website counts, and nothing here does.
 */
@Composable
fun NumbersPage(model: NumbersModel, shelf: ShelfModel, doors: NumbersDoors, reader: NumbersReader? = null, back: () -> Unit) {
    val words = NumbersWords(reader?.firstName)
    val state by model.now.collectAsStateWithLifecycle()
    // "all" or a year. Null until you pick one: the website's own pick.
    var picked by rememberSaveable { mutableStateOf<String?>(null) }
    // What showed before that, which stays until the pick is here.
    var before by rememberSaveable { mutableStateOf<String?>(null) }
    var problem by rememberSaveable { mutableStateOf<String?>(null) }
    val ask: suspend () -> Unit = {
        val wanted = picked
        if (!model.load(wanted) && wanted != null && wanted == picked && model.now.value.run { page(wanted) == null && page(before) != null }) {
            problem = "Couldn't load ${if (wanted == ALL) "all time" else wanted}."
            picked = before
        }
    }
    val life = LocalLifecycleOwner.current
    // Again when the page comes back and whenever your books come: one just rated counts.
    LaunchedEffect(model, shelf, picked, life) { life.repeatOnLifecycle(Lifecycle.State.RESUMED) { shelf.loads.collectLatest { ask() } } }
    val scope = rememberCoroutineScope()
    SubPage(back, words.title, 1100.dp, again = {
        problem = null
        ask()
    }) {
        if (reader != null && state.hidden) {
            EmptyNote(words.hidden)
            return@SubPage
        }
        val here = state.page(picked)
        val page = here ?: state.page(before)
        if (page == null) {
            if (state.lost(picked) == null) Waiting(if (reader == null) "Loading your books in numbers" else "Loading their books in numbers")
            else EmptyNote(words.couldntLoad, "Check your connection and try again.") { PillButton("Try again", { scope.launch { ask() } }) }
            return@SubPage
        }
        val numbers = page.numbers
        if (numbers.all.books == 0 && numbers.years.isEmpty()) {
            EmptyNote("Nothing finished yet", words.nothingFinished) { if (reader == null) PillButton("Go to your library", doors.library) }
            return@SubPage
        }
        val why = problem
        if (why != null) Text(why, Modifier.semantics { liveRegion = LiveRegionMode.Polite }, color = Theme.colors.inkMuted, style = Theme.callout)
        else state.lost(picked)?.let { OutOfDate(it, what = "books in numbers", whose = if (reader == null) "your" else "their") }
        Years(numbers.years, (if (here == null) picked else null) ?: numbers.scope.param) {
            problem = null
            if (here != null) before = picked
            picked = it
        }
        if (reader != null && !page.datesShown) Hint("All time. ${reader.firstName} keeps when they read each book to themselves.")
        val open = { chart: NumbersChart, key: String -> doors.books(NumbersBooksKey(numbers.scope.param, chart, key, reader)) }
        val column = @Composable { room: Modifier, cards: @Composable () -> Unit -> Column(room, verticalArrangement = Arrangement.spacedBy(20.dp)) { cards() } }
        // Kept here, since one column and two have a place of their own for each card.
        val genres = rememberRanked()
        val authors = rememberRanked()
        val first = @Composable {
            Totals(numbers, open)
            Ratings(numbers.ratings, words, open)
            Genres(numbers.genres, genres, words, open)
        }
        val second = @Composable {
            Authors(numbers, authors, words, open)
            if (numbers.decades.bars.isNotEmpty()) Decades(numbers.decades, words, open, doors.book)
            Length(numbers.length, words, open, doors.book)
        }
        // Another year's, until the one you picked is here.
        BoxWithConstraints(Modifier.fillMaxWidth().alpha(if (here == null) 0.5f else 1f)) {
            if (twoColumns(maxWidth + 40.dp, Theme.largeText)) {
                Row(horizontalArrangement = Arrangement.spacedBy(20.dp)) {
                    column(Modifier.weight(1f), first)
                    column(Modifier.weight(1f), second)
                }
            } else {
                column(Modifier) {
                    first()
                    second()
                }
            }
        }
    }
}

private const val ALL = "all"

/** The latest year, all time, or an earlier year: those are in a menu, so ten years of reading don't make ten pills. */
@Composable
private fun Years(years: List<Int>, picked: String, pick: (String) -> Unit) {
    val latest = years.firstOrNull()?.toString() ?: return
    val earlier = years.drop(1).map(Int::toString)
    val pill = @Composable { label: String, scope: String -> SmallPill(label, { pick(scope) }, Modifier.semantics { selected = scope == picked }, strong = scope == picked) }
    FlowRow(horizontalArrangement = Arrangement.spacedBy(8.dp), verticalArrangement = Arrangement.spacedBy(8.dp)) {
        pill(latest, latest)
        pill("All time", ALL)
        if (earlier.isEmpty()) return@FlowRow
        val one = picked.takeIf { it != latest && it != ALL }
        Box {
            var open by remember { mutableStateOf(false) }
            SmallPill(
                one ?: "Earlier years", { open = true }, Modifier.semantics { selected = one != null },
                after = R.drawable.down, says = if (one == null) "Earlier years" else "$one. Choose another year", strong = one != null,
            )
            ChoiceMenu(open, { open = false }, earlier.map { year -> Choice(year, picked = year == one) { pick(year) } })
        }
    }
}

@Composable
private fun Totals(numbers: BookNumbers, open: (NumbersChart, String) -> Unit) = Column(verticalArrangement = Arrangement.spacedBy(12.dp)) {
    Few(Modifier.height(IntrinsicSize.Max)) { room ->
        StatTile("Books finished", Words.formatCount(numbers.all.books), "See them", room.clip(RoundedCornerShape(20.dp)).clickable(role = Role.Button) { open(NumbersChart.ALL, "") })
        StatTile("Average rating", numbers.all.average?.let(BookWords::stars) ?: "None", null, room)
    }
    Few(Modifier.height(IntrinsicSize.Max)) { room ->
        StatTile("Pages in those books", Words.formatCount(numbers.pages), null, room)
        StatTile("Listened", ReadingDays.hours(numbers.seconds), null, room)
    }
}

/** What stands at the end of a card's title. */
@Composable
private fun Aside(words: String) = Text(words, color = Theme.colors.inkMuted, style = Theme.footnote)

@Composable
private fun Ratings(ratings: BookNumbers.Ratings, words: NumbersWords, open: (NumbersChart, String) -> Unit) = TitledCard("Ratings", end = { Aside("${Words.formatCount(ratings.rated)} rated") }) {
    val books = { group: NumbersGroup -> open(NumbersChart.RATING, group.key) }
    if (ratings.rated > 0) {
        // Whole stars only under the bars: ten labels don't fit a phone.
        NumberColumns(ratings.bars, "Books by rating, half a star to five stars", ratings.most?.key, { at, _ -> if (at == 0) "½" else if (at % 2 == 1) "${(at + 1) / 2}" else "" }, books)
    } else {
        Hint(words.nothingRated)
    }
    Column {
        ratings.most?.let {
            RowDivider()
            NumberFact(words.givesMost, it.label) { books(it) }
        }
        if (ratings.rated > 0) {
            RowDivider()
            val five = ratings.five
            NumberFact("Five stars", if (five.books > 0) Words.counted(five.books, "book") else "None yet", open = if (five.books > 0) ({ books(five) }) else null)
        }
        if (ratings.unrated.books > 0) {
            RowDivider()
            NumberFact("Not rated yet", Words.counted(ratings.unrated.books, "book"), action = words.rate) { books(ratings.unrated) }
        }
    }
}

@Composable
private fun Genres(genres: BookNumbers.Genres, ranked: Ranked, words: NumbersWords, open: (NumbersChart, String) -> Unit) = RankedCard(
    "Genres", ranked, genres.most, genres.best, "No genres known yet.", "A genre is ranked here once three of its books are rated.", { "Show all $it genres" },
    foot = { genres.none?.let { none -> NoGenre(none, words.sort) { open(NumbersChart.GENRE, none.key) } } },
) { NumberBar(it) { open(NumbersChart.GENRE, it.key) } }

@Composable
private fun Authors(numbers: BookNumbers, ranked: Ranked, words: NumbersWords, open: (NumbersChart, String) -> Unit) {
    val authors = numbers.authors
    RankedCard(
        "Authors", ranked, authors.most, authors.best, null, "An author is ranked here once two of their books are rated.", { "Show more authors" },
        foot = {
            RowDivider()
            NumberFact(words.authorsRead, Words.formatCount(authors.count))
            authors.fresh?.takeIf { it.books > 0 }?.let {
                RowDivider()
                NumberFact(words.newAuthors, Words.formatCount(it.books)) { open(NumbersChart.AUTHOR, it.key) }
            }
        },
    ) { NumberAuthor(it, numbers.library) { open(NumbersChart.AUTHOR, it.key) } }
}

/** A book named as an answer: "Frankenstein, 1818". */
@Composable
private fun Named(label: String, fact: NumbersFact, open: (String) -> Unit) = NumberFact(label, "${fact.title}, ${fact.detail}", does = "Open this book") { open(fact.id) }

@Composable
private fun Decades(decades: BookNumbers.Decades, words: NumbersWords, open: (NumbersChart, String) -> Unit, book: (String) -> Unit) = TitledCard("Decades", end = { Aside("when the books first came out") }) {
    NumberColumns(decades.bars, "Books by the decade they first came out", decades.bars.maxByOrNull { it.books }?.key, { _, decade -> decade.label }) { open(NumbersChart.DECADE, it.key) }
    Column {
        decades.best?.let {
            RowDivider()
            NumberFact(words.ratedHighest, it.label, it.average) { open(NumbersChart.DECADE, it.key) }
        }
        decades.oldest?.let {
            RowDivider()
            Named("Oldest", it, book)
        }
        decades.newest?.takeIf { it.id != decades.oldest?.id }?.let {
            RowDivider()
            Named("Newest", it, book)
        }
    }
}

@Composable
private fun Length(length: BookNumbers.Length, words: NumbersWords, open: (NumbersChart, String) -> Unit, book: (String) -> Unit) = TitledCard("Length", end = length.averagePages?.let { { Aside("average ${Words.formatCount(it)} pages") } }) {
    Column {
        length.bars.forEachIndexed { at, bar ->
            if (at > 0) RowDivider()
            NumberBar(bar, showsAverage = false) { open(NumbersChart.LENGTH, bar.key) }
        }
        length.longest?.let {
            RowDivider()
            Named("Longest", it, book)
        }
        if (length.formats.isNotEmpty()) {
            RowDivider()
            Column(Modifier.padding(top = 12.dp), verticalArrangement = Arrangement.spacedBy(10.dp)) {
                Text(words.howRead, color = Theme.colors.inkMuted, style = Theme.callout)
                FlowRow(horizontalArrangement = Arrangement.spacedBy(8.dp), verticalArrangement = Arrangement.spacedBy(8.dp)) {
                    for (format in length.formats) SmallPill("${Words.formatCount(format.books)} ${format.label.lowercase()}", { open(NumbersChart.FORMAT, format.key) })
                }
            }
        }
    }
}
