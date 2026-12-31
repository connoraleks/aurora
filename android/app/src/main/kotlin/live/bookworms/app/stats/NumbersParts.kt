package live.bookworms.app.stats

import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.FlowRow
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxHeight
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.MutableState
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.SolidColor
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.clearAndSetSemantics
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.SpanStyle
import androidx.compose.ui.text.buildAnnotatedString
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.text.withStyle
import androidx.compose.ui.unit.dp
import live.bookworms.app.R
import live.bookworms.app.design.Beside
import live.bookworms.app.design.BookCover
import live.bookworms.app.design.CardAction
import live.bookworms.app.design.Chevron
import live.bookworms.app.design.Hint
import live.bookworms.app.design.Lines
import live.bookworms.app.design.ProgressLine
import live.bookworms.app.design.RowDivider
import live.bookworms.app.design.Segments
import live.bookworms.app.design.TextIcon
import live.bookworms.app.design.Theme
import live.bookworms.app.design.TitledCard
import live.bookworms.app.design.reaching
import live.bookworms.rules.BookWords
import live.bookworms.rules.NumbersBook
import live.bookworms.rules.NumbersGroup
import live.bookworms.rules.NumbersTeaser
import live.bookworms.rules.Words

/** What a tap on a number does, as TalkBack says it after "Double tap to". */
private const val SEE_BOOKS = "See these books"

private fun average(stars: Double) = "average ${BookWords.stars(stars)} stars"

/** [says] takes the place of what's written in it. Without [open] it only stands there. */
@Composable
internal fun Modifier.number(says: String, open: (() -> Unit)?, does: String = SEE_BOOKS) =
    (if (open == null) this else clip(RoundedCornerShape(12.dp)).clickable(onClickLabel = does, role = Role.Button, onClick = open)).clearAndSetSemantics { contentDescription = says }

/** "★ 4.1", beside a count or as the answer itself. Whatever it stands in says it. */
@Composable
private fun Average(stars: Double, strong: Boolean = false) = Row(horizontalArrangement = Arrangement.spacedBy(3.dp), verticalAlignment = Alignment.CenterVertically) {
    TextIcon(R.drawable.star_filled, 14.dp, Theme.colors.accent)
    Text(BookWords.stars(stars), color = if (strong) Theme.colors.ink else Theme.colors.inkMuted, maxLines = 1, softWrap = false, style = Theme.callout.copy(fontWeight = if (strong) FontWeight.SemiBold else FontWeight.Normal, fontFeatureSettings = "tnum"))
}

/** A line of a card: what it is, and its answer at the end or under it. [action] is what there is to do about it. [does] says where a tap leads. */
@Composable
internal fun NumberFact(label: String, value: String, average: Double? = null, action: String? = null, does: String = SEE_BOOKS, open: (() -> Unit)? = null) {
    val stars = average?.let { if (value.isEmpty()) "${BookWords.stars(it)} stars" else average(it) }
    val says = "$label: ${listOfNotNull(value.ifEmpty { null }, stars).joinToString(", ")}" + if (action == null) "" else ". $action"
    Box(Modifier.fillMaxWidth().number(says, open, does).heightIn(min = 48.dp).padding(vertical = 10.dp), contentAlignment = Alignment.CenterStart) {
        Beside(Modifier.fillMaxWidth(), gap = 16.dp, under = 2.dp) {
            Text(label, color = Theme.colors.inkMuted, style = Theme.callout)
            Row(horizontalArrangement = Arrangement.spacedBy(6.dp), verticalAlignment = Alignment.CenterVertically) {
                if (value.isNotEmpty()) Text(value, Modifier.weight(1f, fill = false), style = Theme.callout.copy(fontWeight = FontWeight.SemiBold))
                if (average != null) Average(average, strong = value.isEmpty())
                if (action != null) Text(action, color = Theme.colors.accent, style = Theme.callout.copy(fontWeight = FontWeight.SemiBold))
                if (open != null) Chevron()
            }
        }
    }
}

/**
 * Upright bars, one for each rating or decade, the tallest for the most books. One with books
 * [open]s them. The [mark]ed one is what the card talks about, and [axis] what stands under each.
 */
@Composable
internal fun NumberColumns(groups: List<NumbersGroup>, name: String, mark: String?, axis: (Int, NumbersGroup) -> String, open: (NumbersGroup) -> Unit) =
    Row(Modifier.fillMaxWidth().chart(148.dp).semantics { contentDescription = name }) {
        groups.forEachIndexed { at, group ->
            val some = group.books > 0
            Column(
                Modifier.weight(1f).fillMaxHeight().number("${group.label}: ${if (some) Words.counted(group.books, "book") else "no books"}", if (some) ({ open(group) }) else null).padding(horizontal = 2.dp),
                Arrangement.spacedBy(5.dp), Alignment.CenterHorizontally,
            ) {
                Column(Modifier.weight(1f), Arrangement.spacedBy(3.dp, Alignment.Bottom), Alignment.CenterHorizontally) {
                    if (some) Small("${group.books}", Theme.colors.inkMuted)
                    val fill = when {
                        !some -> SolidColor(Theme.colors.surfaceSunken)
                        group.key == mark -> Brush.verticalGradient(Theme.colors.aurora)
                        else -> SolidColor(Theme.colors.accent.copy(alpha = 0.45f))
                    }
                    Box(Modifier.fillMaxWidth().then(if (some) Modifier.heightIn(min = 6.dp).fillMaxHeight(group.bar.toFloat()) else Modifier.height(3.dp)).background(fill, BarShape))
                }
                Small(axis(at, group), Theme.colors.inkMuted)
            }
        }
    }

/** A genre or a length, with a bar under it. */
@Composable
internal fun NumberBar(group: NumbersGroup, showsAverage: Boolean = true, open: () -> Unit) {
    val stars = group.average.takeIf { showsAverage }
    Column(
        Modifier.fillMaxWidth().number(said(group, stars), if (group.books > 0) open else null).heightIn(min = 48.dp).padding(vertical = 12.dp),
        verticalArrangement = Arrangement.spacedBy(8.dp),
    ) {
        Beside(Modifier.fillMaxWidth(), under = 2.dp) {
            Text(group.label, style = Theme.callout.copy(fontWeight = FontWeight.SemiBold))
            Row(horizontalArrangement = Arrangement.spacedBy(10.dp), verticalAlignment = Alignment.CenterVertically) {
                Count(group)
                if (stars != null) Average(stars)
            }
        }
        ProgressLine(group.bar * 100, height = 6.dp, least = if (group.books > 0) 6.dp else 0.dp)
    }
}

private fun said(group: NumbersGroup, stars: Double?) = "${group.label}: ${Words.counted(group.books, "book")}" + if (stars == null) "" else ", ${average(stars)}"

@Composable
private fun Count(group: NumbersGroup) = Text(Words.counted(group.books, "book"), color = Theme.colors.inkMuted, style = Theme.callout.copy(fontFeatureSettings = "tnum"))

/** An author, and the covers of what you read of theirs. */
@Composable
internal fun NumberAuthor(group: NumbersGroup, library: Map<String, NumbersBook>, open: () -> Unit) {
    val covers = @Composable {
        Row(horizontalArrangement = Arrangement.spacedBy(4.dp)) {
            for (book in group.ids.mapNotNull(library::get).take(4)) BookCover(book.title, book.authors.firstOrNull(), book.coverUrl, Modifier.width(24.dp), small = true)
        }
    }
    Row(
        Modifier.fillMaxWidth().number(said(group, group.average), open).heightIn(min = 48.dp).padding(vertical = 10.dp),
        horizontalArrangement = Arrangement.spacedBy(12.dp), verticalAlignment = Alignment.CenterVertically,
    ) {
        Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(2.dp)) {
            Text(group.label, maxLines = if (Theme.largeText) 4 else 2, overflow = TextOverflow.Ellipsis, style = Theme.callout.copy(fontWeight = FontWeight.SemiBold))
            Row(horizontalArrangement = Arrangement.spacedBy(10.dp), verticalAlignment = Alignment.CenterVertically) {
                Count(group)
                group.average?.let { Average(it) }
            }
            // Beside large words there's no room for them.
            if (Theme.largeText) Box(Modifier.padding(top = 6.dp)) { covers() }
        }
        if (!Theme.largeText) covers()
    }
}

/** What a genre's or author's place comes from. */
internal enum class Rank(val label: String) { Most("Most read"), Best("Highest rated") }

private const val FIRST = 5

/** Which way a card ranks its things, and which of the two lists show all of them. */
internal class Ranked(rank: MutableState<Rank>, private val read: MutableState<Boolean>, private val rated: MutableState<Boolean>) {
    var by by rank
    val all get() = shown.value

    fun showAll() {
        shown.value = true
    }

    private val shown get() = if (by == Rank.Most) read else rated
}

@Composable
internal fun rememberRanked() = Ranked(rememberSaveable { mutableStateOf(Rank.Most) }, rememberSaveable { mutableStateOf(false) }, rememberSaveable { mutableStateOf(false) })

/** The same things ranked two ways. The first five show, and with [more] the rest. */
@Composable
internal fun RankedCard(
    title: String, ranked: Ranked, most: List<NumbersGroup>, best: List<NumbersGroup>, noneRead: String?, noneRated: String, more: (Int) -> String,
    foot: @Composable () -> Unit, line: @Composable (NumbersGroup) -> Unit,
) = TitledCard(title) {
    val rank = ranked.by
    Segments("$title by", Rank.entries, rank, Rank::label) { ranked.by = it }
    val list = if (rank == Rank.Most) most else best
    Column {
        if (list.isEmpty()) (if (rank == Rank.Most) noneRead else noneRated)?.let { Hint(it, Modifier.padding(bottom = 12.dp)) }
        Lines(if (ranked.all) list else list.take(FIRST), { it.key }, line)
        if (list.size > FIRST && !ranked.all) CardAction(more(list.size), onClick = ranked::showAll)
        foot()
    }
}

/** "3 books have no genre yet. Sort them." [action] is what there is to do about it. */
@Composable
internal fun NoGenre(group: NumbersGroup, action: String, open: () -> Unit) {
    val words = "${Words.counted(group.books, "book has", "books have")} no genre yet. "
    RowDivider()
    Box(Modifier.fillMaxWidth().number(words + action, open).heightIn(min = 48.dp).padding(vertical = 10.dp), contentAlignment = Alignment.CenterStart) {
        Text(
            buildAnnotatedString {
                append(words)
                withStyle(SpanStyle(color = Theme.colors.accent, fontWeight = FontWeight.SemiBold)) { append(action) }
            },
            color = Theme.colors.inkMuted, style = Theme.callout,
        )
    }
}

/** What's said of these numbers, which are yours without a [name] (NumbersWords on the iPhone). */
internal class NumbersWords(private val name: String? = null) {
    val title: String get() = "${name?.let(Words::possessive) ?: "Your"} books in numbers"
    val readsMost: String get() = if (name == null) "You read most" else "Reads most"
    val givesMost: String get() = if (name == null) "You give most often" else "Gives most often"
    val ratedHighest: String get() = if (name == null) "You rated highest" else "Rated highest"
    val howRead: String get() = if (name == null) "How you read them" else "How they were read"
    val authorsRead: String get() = if (name == null) "Authors you read" else "Authors read"
    val newAuthors: String get() = if (name == null) "New to you this year" else "New this year"
    val nothingRated: String get() = if (name == null) "Rate a book you finished and your ratings line up here." else "Nothing rated yet."
    val nothingFinished: String get() = if (name == null) "Finish a book and it is counted here: by rating, genre, author, decade and length." else "$name hasn't finished a book here yet."
    val couldntLoad: String get() = "Couldn't load ${if (name == null) "your" else "these"} books in numbers"
    val hidden: String get() = "${Words.possessive(name.orEmpty())} library isn't shared with you."
    val rate: String? get() = if (name == null) "Rate them" else null
    val sort: String get() = if (name == null) "Sort them" else "See them"
}

/** The card on Stats: a few lines, and the way to the rest. */
@Composable
internal fun NumbersCard(teaser: NumbersTeaser, open: () -> Unit) = TitledCard(NumbersWords().title, end = { CardAction("See all", Modifier.reaching(), open) }) {
    Text("By rating, genre, author, decade and length", color = Theme.colors.inkMuted, style = Theme.footnote)
    NumbersTeaserRows(teaser, NumbersWords())
}

/** What was read most and liked most. Each place gives these lines a card and a way on of its own. */
@Composable
internal fun NumbersTeaserRows(teaser: NumbersTeaser, words: NumbersWords) = Column {
    if (teaser.genres.isNotEmpty()) {
        Column(Modifier.padding(bottom = 12.dp), verticalArrangement = Arrangement.spacedBy(8.dp)) {
            Text(words.readsMost + (teaser.scope.year?.let { " in $it" } ?: ""), color = Theme.colors.inkMuted, style = Theme.callout)
            FlowRow(horizontalArrangement = Arrangement.spacedBy(6.dp), verticalArrangement = Arrangement.spacedBy(6.dp)) { teaser.genres.forEach { Genre(it) } }
        }
    }
    val author = teaser.author
    if (author != null) {
        if (teaser.genres.isNotEmpty()) RowDivider()
        NumberFact("Most read author", author.name)
    }
    val average = teaser.average
    if (average != null) {
        if (author != null || teaser.genres.isNotEmpty()) RowDivider()
        NumberFact("Average rating", "", average)
    }
}

@Composable
private fun Genre(genre: NumbersTeaser.Genre) = Text(
    buildAnnotatedString {
        withStyle(SpanStyle(fontWeight = FontWeight.SemiBold)) { append(genre.label) }
        withStyle(SpanStyle(color = Theme.colors.inkMuted)) { append("  ${genre.books}") }
    },
    Modifier.number("${genre.label}: ${Words.counted(genre.books, "book")}", null).border(1.dp, Theme.colors.line, CircleShape).padding(horizontal = 12.dp, vertical = 6.dp), style = Theme.callout,
)
