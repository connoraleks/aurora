package live.bookworms.app.discover

import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.text.input.clearText
import androidx.compose.foundation.text.input.rememberTextFieldState
import androidx.compose.material3.IconButton
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.key
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import io.github.jan.supabase.postgrest.from
import kotlinx.coroutines.delay
import kotlinx.coroutines.flow.map
import live.bookworms.app.R
import live.bookworms.app.book.Heading
import live.bookworms.app.data.BackendError
import live.bookworms.app.data.Taste
import live.bookworms.app.design.AppSheet
import live.bookworms.app.design.FormPart
import live.bookworms.app.design.GlassField
import live.bookworms.app.design.Hint
import live.bookworms.app.design.Lines
import live.bookworms.app.design.OpenRow
import live.bookworms.app.design.PickChip
import live.bookworms.app.design.PickField
import live.bookworms.app.design.SheetAction
import live.bookworms.app.design.SmallPill
import live.bookworms.app.design.TextIcon
import live.bookworms.app.design.Theme
import live.bookworms.app.design.Waiting
import live.bookworms.app.design.keptAsText
import live.bookworms.app.design.rememberSaving
import live.bookworms.app.library.Outcome
import live.bookworms.app.library.key
import live.bookworms.rules.FoundBook
import live.bookworms.rules.Genres

/** As many genres of a kind, and as many books you loved, as your answers hold. */
private const val MOST = 12

private val lengths = listOf(null, 300, 450, 600)

private fun lengthLabel(pages: Int?) = if (pages == null) "Any length" else "Up to $pages pages"

/** Your answers, once they came. What's shown before that would be saved over them. */
@Composable
internal fun TuneSheet(model: DiscoverModel, close: () -> Unit) {
    val taste by model.taste.collectAsStateWithLifecycle()
    val start = remember(taste != null) { taste }
    if (start != null) return Answers(start, model, close)
    var tries by remember { mutableIntStateOf(0) }
    var failed by remember { mutableStateOf(false) }
    LaunchedEffect(tries) {
        failed = false
        failed = !model.askTaste()
    }
    AppSheet(TITLE, close, way = "Close") {
        if (failed) {
            Hint("Couldn't load your answers. Check your connection and try again.")
            SmallPill("Try again", { tries++ })
        } else {
            Waiting("Loading your answers")
        }
    }
}

private const val TITLE = "Tune your picks"

/**
 * The genres you love and the ones to skip, how long a book may be, and a few you loved, which are
 * kept apart from your library (TastePickerView on the iPhone).
 */
@Composable
private fun Answers(start: Taste, model: DiscoverModel, close: () -> Unit) {
    val first = rememberSaveable(saver = keptAsText()) { start }
    var taste by rememberSaveable(stateSaver = keptAsText()) { mutableStateOf(first) }
    val saving = rememberSaving("tune your picks")
    AppSheet(
        TITLE,
        {
            saving.left(model.list::tell)
            close()
        },
        unsaved = taste != first, done = saving.done(taste != first),
        action = SheetAction("Save", saving.busy) { saving.run { model.saveTaste(taste) } },
    ) {
        FormPart(null, (saving.answer as? Outcome.Failed)?.words) {
            Heading("Genres you love")
            GenreChips(taste.genres) { taste = taste.copy(genres = taste.genres.turned(it), avoid = taste.avoid - it) }
        }
        FormPart("We'll skip these genres everywhere in Discover.") {
            Heading("Not for you")
            GenreChips(taste.avoid) { taste = taste.copy(avoid = taste.avoid.turned(it), genres = taste.genres - it) }
        }
        FormPart {
            Heading("How long?")
            // One set on the website may be another.
            val all = (lengths + first.maxPages).distinct()
            PickField("How long?", all.map(::lengthLabel), all.indexOf(taste.maxPages)) { taste = taste.copy(maxPages = all[it]) }
        }
        FormPart("Used for “Because you loved”. They aren't added to your library, so they don't count toward stats or goals.") {
            Heading("A few books you loved")
            Lines(taste.loved, { it.key }) { book -> Loved(book) { taste = taste.copy(loved = taste.loved - book) } }
            if (taste.loved.size < MOST) LovedSearch(model::search) { book -> if (taste.loved.none { it.title == book.title && it.authors.firstOrNull() == book.authors.firstOrNull() }) taste = taste.copy(loved = taste.loved + book) }
        }
    }
}

private fun List<String>.turned(slug: String) = if (slug in this) this - slug else this + slug

@Composable
private fun GenreChips(picked: List<String>, turn: (String) -> Unit) {
    Chips { for (genre in Genres.all) PickChip(genre.label, genre.slug in picked, { turn(genre.slug) }, enabled = genre.slug in picked || picked.size < MOST) }
    if (picked.size >= MOST) SmallPrint("That's $MOST, the most there can be.")
}

@Composable
private fun Loved(book: FoundBook, remove: () -> Unit) = Row(Modifier.fillMaxWidth().padding(vertical = 4.dp), horizontalArrangement = Arrangement.spacedBy(8.dp), verticalAlignment = Alignment.CenterVertically) {
    Column(Modifier.weight(1f)) {
        Text(book.title, style = Theme.callout.copy(fontWeight = FontWeight.SemiBold))
        if (book.authors.isNotEmpty()) SmallPrint(book.authors.joinToString())
    }
    IconButton(remove, Modifier.size(48.dp).semantics { contentDescription = "Remove ${book.title}" }) { TextIcon(R.drawable.close, 20.dp, Theme.colors.inkMuted) }
}

/** Finds the ones you loved as you type. */
@Composable
private fun LovedSearch(search: suspend (String) -> List<FoundBook>, pick: (FoundBook) -> Unit) {
    val field = rememberTextFieldState()
    var found by remember { mutableStateOf<List<FoundBook>?>(null) }
    var failed by remember { mutableStateOf(false) }
    val asked = field.text.toString().trim()
    LaunchedEffect(asked) {
        failed = false
        if (asked.length < 2) {
            found = null
            return@LaunchedEffect
        }
        delay(300)
        try {
            found = search(asked).take(6)
        } catch (_: BackendError) {
            found = null
            failed = true
        }
    }
    GlassField(field, "Search for a book you loved")
    found?.let { books ->
        if (books.isEmpty()) Hint("No books found.") else Lines(books, { it.key }) { book ->
            OpenRow(book.title, listOf(book.authors.joinToString()), {
                pick(book)
                field.clearText()
            }, chevron = false)
        }
    }
    if (failed) Hint("Couldn't search. Check your connection and try again.")
}
