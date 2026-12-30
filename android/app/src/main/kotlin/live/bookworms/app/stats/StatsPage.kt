package live.bookworms.app.stats

import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.BoxWithConstraints
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.IntrinsicSize
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxHeight
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.State
import androidx.compose.runtime.getValue
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.ui.Modifier
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.unit.dp
import androidx.lifecycle.Lifecycle
import androidx.lifecycle.compose.LocalLifecycleOwner
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import androidx.lifecycle.repeatOnLifecycle
import kotlinx.coroutines.flow.collectLatest
import kotlinx.coroutines.launch
import live.bookworms.app.data.ReadingStats
import live.bookworms.app.design.CardAction
import live.bookworms.app.design.EmptyNote
import live.bookworms.app.design.Overline
import live.bookworms.app.design.PillButton
import live.bookworms.app.design.Theme
import live.bookworms.app.design.TitledCard
import live.bookworms.app.design.Waiting
import live.bookworms.app.design.reaching
import live.bookworms.app.home.twoColumns
import live.bookworms.app.library.OutOfDate
import live.bookworms.app.library.ShelfModel
import live.bookworms.app.share.MonthWrapModel
import live.bookworms.app.share.OfferedSheets
import live.bookworms.app.share.PictureStudio
import live.bookworms.app.share.SharePicturesCard
import live.bookworms.app.share.rememberOffered
import live.bookworms.app.shell.SubPage
import live.bookworms.rules.Days
import live.bookworms.rules.ReadingDays
import live.bookworms.rules.Words

/** Where Stats leads: a day of your log, or this month without one, a book's page, your books in numbers, and your goals. */
class StatsDoors(val history: (day: String?) -> Unit, val book: (String) -> Unit, val numbers: () -> Unit, val goals: () -> Unit)

/** All your numbers (StatsView on the iPhone): today and this week, then the year. */
@Composable
fun StatsPage(shelf: ShelfModel, fix: StreakFixModel, extras: StatsExtras, doors: StatsDoors, studio: PictureStudio, months: MonthWrapModel, back: () -> Unit) {
    val stats by shelf.stats.collectAsStateWithLifecycle()
    val lost by shelf.statsLost.collectAsStateWithLifecycle()
    // It may be the first page after Android closed the app.
    val life = LocalLifecycleOwner.current
    LaunchedEffect(shelf, life) { life.repeatOnLifecycle(Lifecycle.State.RESUMED) { shelf.load() } }
    // Whenever your books come: one was finished, rated or logged.
    LaunchedEffect(shelf, extras, life) { life.repeatOnLifecycle(Lifecycle.State.RESUMED) { shelf.loads.collectLatest { extras.load() } } }
    val scope = rememberCoroutineScope()
    val pictures = rememberOffered()
    OfferedSheets(pictures, studio, months)
    SubPage(back, "Stats", 1100.dp, again = { shelf.refresh() }) {
        val known = stats?.takeIf { it.known }
        if (known == null) {
            if (lost != null) EmptyNote("Couldn't load your stats", "Check your connection and try again.") { PillButton("Try again", { scope.launch { shelf.askStats() } }) } else Waiting("Loading your stats")
            return@SubPage
        }
        lost?.let { OutOfDate(it, what = "stats") }
        val week = @Composable { Now(known, fix, extras, doors) { SharePicturesCard(known, pictures) } }
        val year = @Composable { Longer(known, shelf, extras, doors) }
        val column = @Composable { room: Modifier, cards: @Composable () -> Unit -> Column(room, verticalArrangement = Arrangement.spacedBy(20.dp)) { cards() } }
        BoxWithConstraints(Modifier.fillMaxWidth()) {
            if (twoColumns(maxWidth + 40.dp, Theme.largeText)) {
                Row(horizontalArrangement = Arrangement.spacedBy(20.dp)) {
                    column(Modifier.weight(1f), week)
                    column(Modifier.weight(1f), year)
                }
            } else {
                column(Modifier) {
                    week()
                    year()
                }
            }
        }
    }
}

/** Today and this week. */
@Composable
private fun Now(stats: ReadingStats, fix: StreakFixModel, extras: StatsExtras, doors: StatsDoors, share: @Composable () -> Unit) {
    Text(ReadingDays.streak(stats.streaks.current, stats.streaks.atRisk, stats.lastSevenDays), color = Theme.colors.inkMuted, style = Theme.callout)
    if (stats.rings.isNotEmpty()) RingsCard(stats.rings, doors.goals)
    val year = stats.year
    Few(Modifier.height(IntrinsicSize.Max)) { room ->
        StatTile("Streak", Words.formatCount(stats.streaks.current), "Longest ${Words.formatCount(stats.streaks.longest)}", room)
        val pages = stats.thisWeek.pages
        StatTile("This week", if (pages > 0) Words.formatCount(pages) else ReadingDays.hours(stats.thisWeek.seconds), if (pages > 0) "pages" else "listened", room)
        StatTile("In ${year.year}", Words.formatCount(year.booksFinished), (if (year.booksFinished == 1) "book" else "books") + if (year.issuesFinished > 0) " + ${Words.counted(year.issuesFinished, "issue")}" else "", room)
    }
    StreakFixCard(fix, stats.hasActivity)
    share()
    val teaser by extras.teaser.collectAsStateWithLifecycle()
    teaser?.let { NumbersCard(it, doors.numbers) }
    TitledCard("Last 7 days") { WeekBars(stats.lastSevenDays, stats.today) { doors.history(it) } }
}

/** The year, and everything before it. */
@Composable
private fun Longer(stats: ReadingStats, shelf: ShelfModel, extras: StatsExtras, doors: StatsDoors) {
    val year = stats.year
    TitledCard("The year") {
        MonthBars(year.finishedByMonth, Days.text(stats.today, "M").toInt() - 1)
        Few { room ->
            Fact(Words.formatCount(year.finishedPages), "pages finished", room)
            Fact(ReadingDays.hours(year.finishedSeconds), "listened", room)
            Fact(Words.formatCount(year.activeDays), "reading days", room)
        }
    }
    val speeds by extras.speeds.collectAsStateWithLifecycle()
    speeds?.let { YourSpeedCard(it, doors.book) }
    val quickest by extras.quickest.collectAsStateWithLifecycle()
    // Their menus come with your books.
    val books by shelf.books.collectAsStateWithLifecycle()
    if (quickest.isNotEmpty()) QuickestReadsCard(quickest, { id -> books?.find { it.bookId == id } }, doors.book)
    TitledCard("Every day", end = { CardAction("History", Modifier.reaching()) { doors.history(null) } }) { YearOfSquares(stats.heatmap) }
    val all = stats.allTime
    Column(Modifier.padding(horizontal = 4.dp).semantics(mergeDescendants = true) {}, verticalArrangement = Arrangement.spacedBy(6.dp)) {
        Overline("All time")
        val words = listOfNotNull(
            Words.counted(all.booksFinished, "book"), if (all.issuesFinished > 0) Words.counted(all.issuesFinished, "comic issue") else null,
            ReadingDays.amount(all.pages, all.seconds), Words.counted(all.activeDays, "day"),
        )
        Text(words.joinToString(" · "), color = Theme.colors.inkMuted, style = Theme.footnote)
    }
}

/** A few small things on a line, each with the same room, or one under the other at large text. */
@Composable
internal fun Few(modifier: Modifier = Modifier, content: @Composable (Modifier) -> Unit) {
    if (Theme.largeText) Column(verticalArrangement = Arrangement.spacedBy(12.dp)) { content(Modifier.fillMaxWidth()) }
    else Row(modifier, horizontalArrangement = Arrangement.spacedBy(12.dp)) { content(Modifier.weight(1f).fillMaxHeight()) }
}

@Composable
private fun Fact(value: String, name: String, modifier: Modifier) = Column(modifier.semantics(mergeDescendants = true) {}, verticalArrangement = Arrangement.spacedBy(2.dp)) {
    Number(value, 20)
    Text(name, color = Theme.colors.inkMuted, style = Theme.footnote)
}
