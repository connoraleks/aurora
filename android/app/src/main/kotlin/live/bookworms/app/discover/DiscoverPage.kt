package live.bookworms.app.discover

import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.FlowRow
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.lazy.LazyListState
import androidx.compose.foundation.lazy.rememberLazyListState
import androidx.compose.material3.IconButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.key
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import androidx.lifecycle.Lifecycle
import androidx.lifecycle.compose.LocalLifecycleOwner
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import androidx.lifecycle.repeatOnLifecycle
import io.github.jan.supabase.postgrest.from
import live.bookworms.app.R
import live.bookworms.app.book.Heading
import live.bookworms.app.design.AppSheet
import live.bookworms.app.design.EmptyNote
import live.bookworms.app.design.FormPart
import live.bookworms.app.design.Hint
import live.bookworms.app.design.PickChip
import live.bookworms.app.design.Problem
import live.bookworms.app.design.SheetAction
import live.bookworms.app.design.SmallPill
import live.bookworms.app.design.TextIcon
import live.bookworms.app.design.Theme
import live.bookworms.app.design.reaching
import live.bookworms.app.design.seen
import live.bookworms.app.pick.PickVoteCallout
import live.bookworms.app.pick.PickVoteModel
import live.bookworms.app.pick.votes
import live.bookworms.app.shell.LongPage
import live.bookworms.app.shell.Tab.Library
import live.bookworms.rules.Discovery
import live.bookworms.rules.Genres

/** Asks for the suggestions while the page is on the screen. */
@Composable
internal fun Shown(list: Suggestions) {
    val life = LocalLifecycleOwner.current
    LaunchedEffect(list, life) { life.repeatOnLifecycle(Lifecycle.State.RESUMED) { list.shown() } }
}

/** From here the picks stand beside the rows. */
private val Wide = 640.dp

/** Where they come from, and what they're made of. */
private const val SOURCES = "Ratings and popular books come from Open Library. Friends' picks only include people whose library you can already see. " +
    "Picked for you is chosen by Claude from your library each week. You can switch it off in Settings on the website, under Privacy."

/**
 * Discover (DiscoverSection on the iPhone): books for you, each saying why, narrowed to a genre or a
 * length if you like. The Library shows it under its own [head]. Opened from a genre it has a way [back].
 * With [votes] it offers to [ask] friends, while you look around and don't narrow it down.
 */
@Composable
fun DiscoverPage(
    model: DiscoverModel, doors: SuggestionDoors, back: (() -> Unit)?, scroll: LazyListState = rememberLazyListState(), head: (@Composable () -> Unit)? = null,
    votes: PickVoteModel? = null, ask: () -> Unit = {},
) {
    Shown(model.list)
    val (genre, length) = model.filter.collectAsStateWithLifecycle().value
    var filtering by rememberSaveable { mutableStateOf(false) }
    var tuning by rememberSaveable { mutableStateOf(false) }
    var sources by rememberSaveable { mutableStateOf(false) }
    val large = Theme.largeText
    val vote = votes?.let { votes(it) }?.takeIf { it.known && genre == null && length == null }
    WithMoves(model.list, doors) { moves ->
        LongPage(back, "Discover", if (back == null) Dp.Infinity else 900.dp, scroll, again = { model.list.load().join() }) { width ->
            if (head != null) item("head") { head() }
            item("toolbar") { Toolbar(genre, length, model::narrow, { filtering = true }, { tuning = true }, doors.awards) { sources = true } }
            if (vote != null) item("vote") { PickVoteCallout(vote, ask) }
            val rows = moves.now.rows
            when {
                rows == null -> item("waiting") { if (moves.now.failed) NoSuggestions { model.list.load() } else OnTheirWay("Finding books…") }
                rows.isNotEmpty() -> suggestions(moves, doors.awards, featured = true, beside = width >= Wide && !large)
                genre != null || length != null -> item("empty") {
                    EmptyNote("Nothing matches yet", "Try another genre or length.") {
                        SmallPill("Clear filters", { model.narrow(null, null) }, strong = true)
                        SmallPill("Find a book", doors.find)
                    }
                }
                else -> item("empty") {
                    EmptyNote("No suggestions yet", "Rate a few books you've loved, tune your picks, or add friends, and suggestions will start showing up here.") { SmallPill("Find a book", doors.find, strong = true) }
                }
            }
        }
    }
    if (filtering) FilterSheet(model) { filtering = false }
    if (tuning) TuneSheet(model) { tuning = false }
    if (sources) Problem(SOURCES) { sources = false }
}

/** The filters in use, each with its way off, and what else there is to set. */
@Composable
private fun Toolbar(genre: String?, length: String?, narrow: (String?, String?) -> Unit, filter: () -> Unit, tune: () -> Unit, awards: () -> Unit, sources: () -> Unit) =
    FlowRow(horizontalArrangement = Arrangement.spacedBy(8.dp), verticalArrangement = Arrangement.spacedBy(10.dp), itemVerticalAlignment = Alignment.CenterVertically) {
        val on = listOfNotNull(genre, length).size
        SmallPill(if (on > 0) "Filter · $on" else "Filter", filter, icon = R.drawable.filter, says = if (on > 0) "Filter, $on on" else null)
        genre?.let(Genres::label)?.let { SmallPill(it, { narrow(null, length) }, after = R.drawable.close, says = "Remove filter: $it", strong = true) }
        Discovery.LENGTHS.find { it.key == length }?.label?.let { SmallPill(it, { narrow(genre, null) }, after = R.drawable.close, says = "Remove filter: $it", strong = true) }
        SmallPill("Tune your picks", tune)
        SmallPill("Awards", awards)
        IconButton(sources, Modifier.reaching().size(48.dp).semantics { contentDescription = "Where suggestions come from" }) { TextIcon(R.drawable.info, 22.dp, Theme.colors.inkMuted, Modifier.seen()) }
    }

/** A genre and a length, which narrow the page under the sheet at once. */
@Composable
private fun FilterSheet(model: DiscoverModel, close: () -> Unit) {
    val (genre, length) = model.filter.collectAsStateWithLifecycle().value
    // They stay in their order while you pick.
    val taste by model.taste.collectAsStateWithLifecycle()
    val genres = remember(taste) { model.genres(genre) }
    AppSheet("Filter", close, action = if (genre == null && length == null) null else SheetAction("Clear") { model.narrow(null, null) }, way = "Close") {
        FormPart {
            Heading("Genre")
            Chips {
                PickChip("All genres", genre == null, { model.narrow(null, length) })
                for (slug in genres) PickChip(Genres.label(slug) ?: slug, genre == slug, { model.narrow(slug.takeIf { genre != slug }, length) })
            }
        }
        FormPart(Discovery.LENGTHS.joinToString(" ") { "${it.label} is ${it.note}." }) {
            Heading("Length")
            Chips {
                PickChip("Any length", length == null, { model.narrow(genre, null) })
                for (one in Discovery.LENGTHS) PickChip(one.label, length == one.key, { model.narrow(genre, one.key.takeIf { length != one.key }) })
            }
        }
    }
}

@Composable
internal fun Chips(content: @Composable () -> Unit) = FlowRow(Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.spacedBy(8.dp), verticalArrangement = Arrangement.spacedBy(8.dp)) { content() }

/** Books like one, on a page of their own, so Back leads to where you were (MoreLikeView on the iPhone). */
@Composable
fun MoreLikePage(model: MoreLikeModel, doors: SuggestionDoors, back: () -> Unit) {
    Shown(model.list)
    WithMoves(model.list, doors) { moves ->
        LongPage(back, "More like ${model.like.title}", again = { model.list.load().join() }) {
            item("about") { Hint("Books about the same things, then more by the same author.") }
            val rows = moves.now.rows
            when {
                rows == null -> item("waiting") { if (moves.now.failed) NoSuggestions { model.list.load() } else OnTheirWay("Finding books…") }
                rows.isEmpty() -> item("empty") { EmptyNote("Nothing similar found", "Open Library didn't have close matches for this one.") }
                else -> suggestions(moves)
            }
        }
    }
}

/** The same at the foot of a book's page: its rows, or nothing at all. */
@Composable
fun MoreLikeThis(model: MoreLikeModel, doors: SuggestionDoors, modifier: Modifier = Modifier) {
    Shown(model.list)
    WithMoves(model.list, doors) { moves ->
        val rows = moves.now.rows.orEmpty()
        if (rows.isNotEmpty()) {
            Column(modifier, verticalArrangement = Arrangement.spacedBy(24.dp)) {
                rows.forEachIndexed { i, row -> key(row.key) { SuggestedRow(if (i == 0 && !row.title.startsWith("More by")) row.copy(title = "More like this") else row, moves) } }
            }
        }
    }
}
