package live.bookworms.app.discover

import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.horizontalScroll
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.BoxWithConstraints
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.aspectRatio
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.lazy.LazyListScope
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.pager.HorizontalPager
import androidx.compose.foundation.pager.rememberPagerState
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.key
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.alpha
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.semantics.LiveRegionMode
import androidx.compose.ui.semantics.clearAndSetSemantics
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.semantics.liveRegion
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.lifecycle.Lifecycle
import androidx.lifecycle.compose.LocalLifecycleOwner
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import androidx.lifecycle.repeatOnLifecycle
import kotlinx.coroutines.flow.drop
import kotlinx.coroutines.launch
import live.bookworms.app.R
import live.bookworms.app.clubs.OpenVotes
import live.bookworms.app.data.MoreLike
import live.bookworms.app.data.OpenRound
import live.bookworms.app.design.AppSheet
import live.bookworms.app.design.Beside
import live.bookworms.app.design.BookCover
import live.bookworms.app.design.CardAction
import live.bookworms.app.design.Choice
import live.bookworms.app.design.ChoiceMenu
import live.bookworms.app.design.CoverGrid
import live.bookworms.app.design.CoverMark
import live.bookworms.app.design.CoverPlus
import live.bookworms.app.design.CoverRound
import live.bookworms.app.design.CoverTap
import live.bookworms.app.design.EmptyNote
import live.bookworms.app.design.FormPart
import live.bookworms.app.design.GlassPanel
import live.bookworms.app.design.Hint
import live.bookworms.app.design.Hold
import live.bookworms.app.design.OnCard
import live.bookworms.app.design.Overline
import live.bookworms.app.design.PillButton
import live.bookworms.app.design.PillKind
import live.bookworms.app.design.Problem
import live.bookworms.app.design.SmallPill
import live.bookworms.app.design.StarPicker
import live.bookworms.app.design.TextIcon
import live.bookworms.app.design.Theme
import live.bookworms.app.design.Waiting
import live.bookworms.app.design.bleeds
import live.bookworms.app.design.keptAsText
import live.bookworms.app.design.reaching
import live.bookworms.app.design.rememberSaving
import live.bookworms.app.library.Outcome
import live.bookworms.app.library.key
import live.bookworms.rules.Dismissal
import live.bookworms.rules.SearchMatch
import live.bookworms.rules.Suggestion
import live.bookworms.rules.SuggestionRow
import live.bookworms.rules.Words

/** Where suggestions lead: a book's page, more like one, Search, and every award. */
class SuggestionDoors(val book: (bookId: String) -> Unit, val like: (MoreLike) -> Unit, val find: () -> Unit, val awards: () -> Unit)

/** What can be done with a suggestion, and what's known of each. */
internal class SuggestionMoves(
    val now: SuggestionsNow, private val busy: Set<String>, val open: (Suggestion) -> Unit, val want: (Suggestion) -> Unit, val start: (Suggestion) -> Unit,
    val read: (Suggestion) -> Unit, val like: (Suggestion) -> Unit, val dismiss: (Suggestion, Dismissal) -> Unit,
    val rounds: List<OpenRound> = emptyList(), val suggest: (Suggestion, OpenRound) -> Unit = { _, _ -> },
) {
    fun busy(item: Suggestion) = item.found.key in busy
    fun place(item: Suggestion): Place = when (val status = now.standing[item.key]) {
        null -> Place.None
        "want_to_read" -> if (item.key in now.added) Place.JustAdded else Place.Wanted
        else -> Place.Had(SearchMatch.statusLabel(status) ?: status)
    }
}

/** Where a suggested book stands with you. */
internal sealed interface Place {
    data object None : Place
    data object JustAdded : Place
    data object Wanted : Place
    data class Had(val label: String) : Place
}

private const val ON_YOUR_LIST = "On your list"

/** The votes a suggestion can go into, and what came of it. */
internal class Suggesting(val rounds: List<OpenRound>, val suggest: suspend (Suggestion, OpenRound) -> Outcome)

/** Any club of yours that takes nominations. */
@Composable
private fun anyClub(votes: OpenVotes): Suggesting {
    val rounds by votes.rounds.collectAsStateWithLifecycle()
    val life = LocalLifecycleOwner.current
    LaunchedEffect(votes, life) { life.repeatOnLifecycle(Lifecycle.State.RESUMED) { votes.load() } }
    return Suggesting(rounds) { item, round -> votes.suggest(item, round, "Found in Discover") }
}

/** The [content] of a page of suggestions, with what a tap on them brings up over it. They can go into the [votes] of your clubs. */
@Composable
internal fun WithMoves(list: Suggestions, doors: SuggestionDoors, votes: Suggesting = anyClub(list.votes), content: @Composable (SuggestionMoves) -> Unit) {
    val now by list.now.collectAsStateWithLifecycle()
    val busy by list.busy.collectAsStateWithLifecycle()
    var problem by rememberSaveable { mutableStateOf<String?>(null) }
    // The book itself, because it leaves the page before its sheet does.
    var rating by rememberSaveable(stateSaver = keptAsText<Suggestion?>()) { mutableStateOf(null) }
    val scope = rememberCoroutineScope()
    fun doing(work: suspend () -> Outcome) {
        scope.launch { (work() as? Outcome.Failed)?.let { problem = it.words } }
    }
    content(
        SuggestionMoves(
            now, busy,
            open = { scope.launch { list.open(it) { words -> problem = words }?.let(doors.book) } },
            want = { doing { list.want(it) } },
            start = { doing { list.start(it) } },
            read = { rating = it },
            like = { doors.like(MoreLike(it)) },
            dismiss = { item, why -> doing { list.dismiss(item, why) } },
            rounds = votes.rounds, suggest = { item, round -> doing { votes.suggest(item, round) } },
        ),
    )
    rating?.let { item -> HowWasSheet(item, list) { rating = null } }
    problem?.let { Problem(it) { problem = null } }
}

/** After "I've read it": how was it? Stars are up to you (QuickRatingSheet on the iPhone). */
@Composable
private fun HowWasSheet(item: Suggestion, list: Suggestions, close: () -> Unit) {
    var stars by rememberSaveable { mutableStateOf<Int?>(null) }
    val saving = rememberSaving("how was ${item.key}")
    AppSheet("How was ${item.candidate.title}?", {
        saving.left(list::tell)
        close()
    }, done = saving.done(unsaved = false)) {
        FormPart("It's added to your read books, with no date and no reading time.", (saving.answer as? Outcome.Failed)?.words) {
            StarPicker(stars, "Your rating", Modifier.align(Alignment.CenterHorizontally)) { stars = it }
            Text(stars?.let(Words::formatStars) ?: "Not rated", Modifier.align(Alignment.CenterHorizontally).clearAndSetSemantics {}, color = Theme.colors.inkMuted, style = Theme.footnote)
        }
        Beside(Modifier.fillMaxWidth(), equal = true) {
            PillButton("Skip", { saving.run { list.read(item, null) } }, kind = PillKind.Secondary, enabled = !saving.busy)
            PillButton("Save", { saving.run { list.read(item, stars) } }, enabled = stars != null && !saving.busy)
        }
    }
}

/** What a suggestion's ⋯ offers, and holding its cover (SuggestionMenuItems on the iPhone). */
private fun choices(item: Suggestion, moves: SuggestionMoves): List<Choice> {
    val turnDown = if (item.whole) emptyList() else buildList {
        add("Not interested" to R.drawable.thumb_down to Dismissal.NotInterested)
        if (item.genres.isNotEmpty()) add("Not my kind of book" to R.drawable.book to Dismissal.NotMyKind)
        item.pageCount?.takeIf { it >= LONG }?.let { add("Too long (under $it pages)" to R.drawable.ruler to Dismissal.TooLong) }
        item.candidate.authors.firstOrNull()?.let { add("Not $it" to R.drawable.no_person to Dismissal.NotThisAuthor) }
        add("Not now" to R.drawable.clock to Dismissal.NotNow)
    }
    return listOfNotNull(
        if (moves.place(item) == Place.None) Choice("I've read it", R.drawable.check) { moves.read(item) } else null,
        Choice("More like this", R.drawable.discover) { moves.like(item) },
    ) + moves.rounds.map { round -> Choice("Suggest to ${round.club}", R.drawable.groups) { moves.suggest(item, round) } } + turnDown.mapIndexed { i, (what, why) -> Choice(what.first, what.second, apart = i == 0, under = "Not for me".takeIf { i == 0 }) { moves.dismiss(item, why) } }
}

/** From here a book can be too long. */
private const val LONG = 300

/** Cards a row shows before "See all". */
private const val PREVIEW = 8

/** Big cards to swipe through. */
private const val FEATURED = 10

/** How wide a card in a row is, growing with its words as long as the next one shows. */
@Composable
private fun cardWidth(): Dp = (140.dp * LocalDensity.current.fontScale).coerceAtMost(230.dp)

/** What a page of suggestions says at its top or foot in small print. */
@Composable
internal fun SmallPrint(words: String) = Text(words, color = Theme.colors.inkMuted, style = Theme.footnote)

/**
 * The rows of a page. With [featured] the picks, or until there are some what friends loved, stand
 * large on top, or [beside] the first two rows. The one with a taste of the [awards] leads to all of them.
 */
internal fun LazyListScope.suggestions(moves: SuggestionMoves, awards: (() -> Unit)? = null, featured: Boolean = false, beside: Boolean = false) {
    val rows = moves.now.rows.orEmpty()
    val large = if (featured) rows.find { it.id == "picked" } ?: rows.find { it.id == "friends" } else null
    val rest = rows.filter { it.key != large?.key }
    if (large != null) {
        item("large", "large") {
            if (beside && rest.isNotEmpty()) {
                BoxWithConstraints {
                    val width = minOf(400.dp, maxWidth * 0.46f)
                    Row(horizontalArrangement = Arrangement.spacedBy(24.dp)) {
                        Featured(large, moves, Modifier.width(width))
                        Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(24.dp)) {
                            for (row in rest.take(2)) key(row.key) { SuggestedRow(row, moves, bleeds = false, awards = awards) }
                        }
                    }
                }
            } else {
                Featured(large, moves)
            }
        }
    }
    items(if (large != null && beside) rest.drop(2) else rest, { it.key }, { "row" }) { SuggestedRow(it, moves, awards = awards) }
}

/** A row's name, why it's there, and what stands [end] of it. */
@Composable
private fun RowName(row: SuggestionRow, end: (@Composable () -> Unit)? = null) = Beside(Modifier.fillMaxWidth(), under = 0.dp) {
    Column {
        Text(row.title, Modifier.semantics { heading() }, style = Theme.display(22))
        row.note?.let { SmallPrint(it) }
    }
    end?.invoke()
}

/** A row: its first few cards to scroll sideways, or all of them under each other. It [bleeds] to the edges of the page. */
@Composable
internal fun SuggestedRow(row: SuggestionRow, moves: SuggestionMoves, bleeds: Boolean = true, awards: (() -> Unit)? = null) = Column(verticalArrangement = Arrangement.spacedBy(12.dp)) {
    var all by rememberSaveable { mutableStateOf(false) }
    val taste = row.id == "awards" && awards != null
    val more = !taste && row.items.size > PREVIEW
    RowName(row, if (taste) ({ CardAction("All awards", Modifier.reaching(), awards) }) else if (!more) null else ({ CardAction(if (all) "Show less" else "See all ${row.items.size}", Modifier.reaching()) { all = !all } }))
    if (all && more) {
        CoverGrid(row.items, cardWidth().coerceAtMost(160.dp), { it.key }, gap = 14.dp) { SuggestionCard(it, moves) }
    } else {
        val edge = if (bleeds) 20.dp else 0.dp
        Row(Modifier.bleeds(edge).horizontalScroll(rememberScrollState()).padding(start = edge, end = edge, bottom = 6.dp), horizontalArrangement = Arrangement.spacedBy(14.dp)) {
            for (item in if (more) row.items.take(PREVIEW) else row.items) key(item.key) { SuggestionCard(item, moves, Modifier.width(cardWidth())) }
        }
    }
}

private val Suggestion.named: String get() = candidate.authors.firstOrNull()?.let { "${candidate.title} by $it" } ?: candidate.title

/** One suggestion: its cover with a plus for Want to read, and why it's here. The rest is behind the ⋯, or holding it. */
@Composable
private fun SuggestionCard(item: Suggestion, moves: SuggestionMoves, modifier: Modifier = Modifier) = Box(modifier) {
    var menu by remember { mutableStateOf(false) }
    val book = item.candidate
    val fresh = item.key in moves.now.fresh
    val place = moves.place(item)
    val standing = when (place) {
        Place.JustAdded -> ON_YOUR_LIST
        is Place.Had -> place.label
        Place.None, Place.Wanted -> null
    }
    val says = listOfNotNull(item.named, if (fresh) "New suggestion" else null, standing, item.reason.ifEmpty { null }, item.social, item.meta).joinToString(". ")
    CoverTap(says, { moves.open(item) }, enabled = !moves.busy(item), hold = Hold("More options") { menu = true }) {
        BookCover(book.title, book.authors.firstOrNull(), book.coverUrl, Modifier.fillMaxWidth())
        Column(Modifier.padding(top = 10.dp), verticalArrangement = Arrangement.spacedBy(3.dp)) {
            Text(book.title, maxLines = 2, overflow = TextOverflow.Ellipsis, style = Theme.display(16, most = 1.5f))
            if (book.authors.isNotEmpty()) Text(book.authors.joinToString(), color = Theme.colors.inkMuted, maxLines = 1, overflow = TextOverflow.Ellipsis, style = Theme.footnote)
            if (item.reason.isNotEmpty()) {
                Text(
                    item.reason, color = if (item.runnerUp) Theme.colors.inkMuted else Theme.colors.accent, maxLines = if (item.whole) Int.MAX_VALUE else 2, overflow = TextOverflow.Ellipsis,
                    style = Theme.footnote.copy(fontWeight = FontWeight.Medium),
                )
            }
            item.social?.let { Text(it, color = Theme.colors.inkMuted, maxLines = 2, overflow = TextOverflow.Ellipsis, style = Theme.footnote) }
            item.meta?.let { Text(it, color = Theme.colors.inkMuted, maxLines = 1, overflow = TextOverflow.Ellipsis, style = Theme.footnote) }
        }
    }
    // Over the cover alone.
    Box(Modifier.fillMaxWidth().aspectRatio(2f / 3)) {
        if (fresh) Badge("New", Modifier.align(Alignment.TopStart), strong = true)
        val corner = Modifier.align(Alignment.TopEnd)
        when (place) {
            Place.None -> CoverPlus("Want to read ${book.title}", moves.busy(item), true, { moves.want(item) }, corner)
            Place.Wanted -> CoverRound(R.drawable.play, "Start reading ${book.title}", { moves.start(item) }, corner, moves.busy(item), filled = true)
            Place.JustAdded -> Box(corner.size(48.dp), contentAlignment = Alignment.Center) { CoverMark(R.drawable.check, Modifier.size(32.dp)) }
            is Place.Had -> Badge(place.label, corner)
        }
        Box(Modifier.align(Alignment.BottomEnd)) {
            CoverRound(R.drawable.more, "More options for ${book.title}", { menu = true })
            ChoiceMenu(menu, { menu = false }, choices(item, moves))
        }
    }
}

/** A word on a cover's corner. The cover says it to TalkBack. */
@Composable
private fun Badge(word: String, modifier: Modifier, strong: Boolean = false) = Box(modifier.padding(8.dp).clearAndSetSemantics {}) {
    OnCard {
        val look = if (strong) Modifier.background(Theme.colors.accent, CircleShape) else Modifier.background(Theme.card.surfaceRaised, CircleShape).border(1.dp, Theme.card.lineStrong, CircleShape)
        Text(word, look.padding(horizontal = 8.dp, vertical = 3.dp), color = if (strong) Theme.colors.accentInk else Theme.colors.ink, style = Theme.footnote.copy(fontSize = 12.sp, lineHeight = 16.sp, fontWeight = FontWeight.Bold))
    }
}

/** The picks one at a time, each with room for its whole reason. */
@Composable
private fun Featured(row: SuggestionRow, moves: SuggestionMoves, modifier: Modifier = Modifier) = Column(modifier, verticalArrangement = Arrangement.spacedBy(12.dp)) {
    val items = row.items.take(FEATURED)
    val pages = rememberPagerState { items.size }
    Text(row.title, Modifier.semantics { heading() }, style = Theme.display(22))
    // All of them are laid out, so the page stays as high as the highest.
    HorizontalPager(pages, beyondViewportPageCount = FEATURED, pageSpacing = 12.dp, verticalAlignment = Alignment.Top, key = { items[it].key }) { i ->
        FeaturedCard(items[i], if (items.size > 1) "${i + 1} of ${items.size}" else row.title, moves)
    }
    if (items.size > 1) {
        Row(Modifier.fillMaxWidth().clearAndSetSemantics {}, horizontalArrangement = Arrangement.spacedBy(6.dp, Alignment.CenterHorizontally)) {
            for (i in items.indices) Box(Modifier.size(7.dp).background(if (i == pages.currentPage) Theme.colors.ink else Theme.colors.ink.copy(alpha = 0.25f), CircleShape))
        }
    }
    row.note?.let { SmallPrint(it) }
}

@Composable
private fun FeaturedCard(item: Suggestion, over: String, moves: SuggestionMoves) = GlassPanel(Modifier.fillMaxWidth(), padding = 16.dp) {
    var menu by remember { mutableStateOf(false) }
    val book = item.candidate
    val place = moves.place(item)
    val busy = moves.busy(item)
    val cover = @Composable {
        CoverTap("Open ${book.title}", { moves.open(item) }, Modifier.width(96.dp), enabled = !busy, hold = Hold("More options") { menu = true }) { BookCover(book.title, book.authors.firstOrNull(), book.coverUrl) }
    }
    val words = @Composable { modifier: Modifier ->
        Column(modifier, verticalArrangement = Arrangement.spacedBy(5.dp)) {
            Overline(over, Theme.colors.accent)
            Text(book.title, maxLines = if (Theme.largeText) 6 else 3, overflow = TextOverflow.Ellipsis, style = Theme.display(20))
            listOfNotNull(book.authors.joinToString().ifEmpty { null }, item.meta).ifEmpty { null }?.let { SmallPrint(it.joinToString(" · ")) }
            if (item.reason.isNotEmpty()) Text(item.reason, style = Theme.callout)
            item.social?.let { SmallPrint(it) }
            Row(Modifier.padding(top = 4.dp), horizontalArrangement = Arrangement.spacedBy(6.dp), verticalAlignment = Alignment.CenterVertically) {
                val fit = Modifier.weight(1f, fill = false)
                when (place) {
                    Place.None -> SmallPill("Want to read", { moves.want(item) }, fit, says = "Want to read ${book.title}", enabled = !busy, strong = true)
                    Place.Wanted -> SmallPill("Start reading", { moves.start(item) }, fit, says = "Start reading ${book.title}", enabled = !busy, strong = true)
                    Place.JustAdded, is Place.Had -> Row(fit, horizontalArrangement = Arrangement.spacedBy(6.dp), verticalAlignment = Alignment.CenterVertically) {
                        TextIcon(R.drawable.check, 18.dp, Theme.colors.accent)
                        Text(if (place is Place.Had) place.label else ON_YOUR_LIST, Modifier.semantics { liveRegion = LiveRegionMode.Polite }, style = Theme.footnote.copy(fontWeight = FontWeight.SemiBold))
                    }
                }
                Box {
                    CoverRound(R.drawable.more, "More options for ${book.title}", { menu = true })
                    ChoiceMenu(menu, { menu = false }, choices(item, moves))
                }
            }
        }
    }
    if (Theme.largeText) {
        Column(verticalArrangement = Arrangement.spacedBy(14.dp)) {
            cover()
            words(Modifier)
        }
    } else {
        Row(horizontalArrangement = Arrangement.spacedBy(16.dp)) {
            cover()
            words(Modifier.weight(1f))
        }
    }
}

/** Books are on their way, which takes the catalogs a while. */
@Composable
internal fun OnTheirWay(words: String) = Column(Modifier.fillMaxWidth().padding(top = 24.dp).semantics(mergeDescendants = true) {}, verticalArrangement = Arrangement.spacedBy(4.dp), horizontalAlignment = Alignment.CenterHorizontally) {
    Waiting("")
    Hint(words)
}

/** They didn't come. */
@Composable
internal fun NoSuggestions(again: () -> Unit) = EmptyNote("Couldn't load suggestions", "Check your connection and try again.") { SmallPill("Try again", again) }
