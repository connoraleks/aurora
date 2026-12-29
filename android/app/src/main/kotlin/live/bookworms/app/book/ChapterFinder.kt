package live.bookworms.app.book

import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.FlowRow
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.foundation.text.input.rememberTextFieldState
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.key
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.alpha
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.input.ImeAction
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.lifecycle.ViewModel
import androidx.lifecycle.viewModelScope
import androidx.lifecycle.viewmodel.compose.viewModel
import io.github.jan.supabase.postgrest.from
import kotlinx.coroutines.launch
import live.bookworms.app.R
import live.bookworms.app.data.AudibleEdition
import live.bookworms.app.data.BackendError
import live.bookworms.app.data.ShelfRow
import live.bookworms.app.design.AppSheet
import live.bookworms.app.design.FormPart
import live.bookworms.app.design.GlassField
import live.bookworms.app.design.GlassPanel
import live.bookworms.app.design.PillButton
import live.bookworms.app.design.RowDivider
import live.bookworms.app.design.SmallPill
import live.bookworms.app.design.Theme
import live.bookworms.app.library.BookActions
import live.bookworms.app.library.Outcome
import live.bookworms.app.shell.Tab.Search
import live.bookworms.rules.ChapterWords

/** Looks a book up at Audible, and keeps the times of the edition you pick. It lives with the page, so what it found is there after the phone turned. */
class AudibleSearch(private val actions: BookActions, private val bookId: String) : ViewModel() {
    var editions by mutableStateOf<List<AudibleEdition>?>(null)
        private set
    var looking by mutableStateOf(false)
        private set

    /** The edition whose times are being saved. */
    var using by mutableStateOf<String?>(null)
        private set
    var problem by mutableStateOf<String?>(null)
        private set
    var used by mutableStateOf(false)
        private set
    private var gone = false

    /** [none] says what to do when there's nothing by those words, and [failed] when Audible doesn't answer. */
    fun search(words: String, none: String, failed: String) {
        if (looking || using != null || words.isBlank()) return
        looking = true
        problem = null
        viewModelScope.launch {
            try {
                val found = actions.findAudible(bookId, words.trim())
                editions = found
                if (found.isEmpty()) problem = none
            } catch (e: BackendError) {
                problem = if (e.isOffline) BookActions.reason(e) else failed
            } finally {
                looking = false
            }
        }
    }

    fun use(asin: String) {
        if (using != null) return
        using = asin
        problem = null
        gone = false
        viewModelScope.launch {
            try {
                val answer = actions.useAudible(bookId, asin)
                when {
                    answer is Outcome.Failed && gone -> actions.notes.show(answer.words)
                    answer is Outcome.Failed -> problem = answer.words
                    else -> used = !gone
                }
            } finally {
                using = null
            }
        }
    }

    /** What it was for is gone: the next one starts over. */
    fun left() {
        gone = true
        used = false
        problem = null
        editions = null
    }
}

/** What you'd type to find it at Audible. */
val ShelfRow.audibleWords: String get() = listOfNotNull(book.title, book.authors.firstOrNull()).joinToString(" ")

/** The other ways to a book's chapters. */
enum class ChapterWay { Search, Type }

/**
 * Where a log by chapter has no chapters to pick from (ChapterFinderSection on the iPhone): it looks
 * the book up at once, so a tap on the right edition fills them in for everybody who reads it.
 */
@Composable
fun ChapterFinder(row: ShelfRow, actions: BookActions, wrong: String?, open: (ChapterWay) -> Unit) {
    val search = viewModel(key = "chapters for ${row.id}") { AudibleSearch(actions, row.bookId) }
    LaunchedEffect(search) {
        if (search.editions == null) {
            search.search(row.audibleWords, "Audible has no match by that title. Search differently, or type the chapters in.", "Audible search isn't responding. Try again in a moment.")
        }
    }
    FormPart("Pick your audiobook's edition to add its chapters for everyone reading this book. Only chapter names and times are saved.", wrong ?: search.problem) {
        Heading("No chapter list yet")
        if (search.looking) {
            Row(Modifier.heightIn(min = 48.dp), horizontalArrangement = Arrangement.spacedBy(12.dp), verticalAlignment = Alignment.CenterVertically) {
                CircularProgressIndicator(Modifier.size(20.dp), color = Theme.colors.inkMuted, strokeWidth = 2.5.dp)
                Text("Looking for this book on Audible…", color = Theme.colors.inkMuted)
            }
        }
        Editions(search, most = 4)
        FlowRow(Modifier.padding(vertical = 8.dp), horizontalArrangement = Arrangement.spacedBy(8.dp), verticalArrangement = Arrangement.spacedBy(16.dp)) {
            SmallPill("Search Audible differently", { open(ChapterWay.Search) }, icon = R.drawable.tab_search)
            SmallPill("Type the chapters in", { open(ChapterWay.Type) }, icon = R.drawable.list)
        }
    }
}

@Composable
private fun Editions(search: AudibleSearch, most: Int = Int.MAX_VALUE) {
    val editions = search.editions.orEmpty().take(most)
    if (editions.isEmpty()) return
    GlassPanel(padding = 0.dp) {
        Column {
            editions.forEachIndexed { i, edition ->
                if (i > 0) RowDivider()
                val what = @Composable { modifier: Modifier ->
                    Column(modifier, verticalArrangement = Arrangement.spacedBy(2.dp)) {
                        Text(edition.title, color = Theme.colors.ink, style = Theme.callout.copy(fontWeight = FontWeight.SemiBold), maxLines = 2, overflow = TextOverflow.Ellipsis)
                        val rest = ChapterWords.edition(edition.authors, edition.narrators, edition.runtimeSeconds)
                        if (rest.isNotEmpty()) Text(rest, color = Theme.colors.inkMuted, style = Theme.footnote, maxLines = if (Theme.largeText) 4 else 2, overflow = TextOverflow.Ellipsis)
                    }
                }
                val use = @Composable {
                    Box(contentAlignment = Alignment.Center) {
                        val saving = search.using == edition.asin
                        SmallPill("Use this", { search.use(edition.asin) }, Modifier.alpha(if (saving) 0f else 1f), says = "Use this: ${edition.title}", enabled = search.using == null)
                        if (saving) CircularProgressIndicator(Modifier.size(20.dp).semantics { contentDescription = "Saving" }, color = Theme.colors.accent, strokeWidth = 2.5.dp)
                    }
                }
                if (Theme.largeText) {
                    Column(Modifier.fillMaxWidth().padding(16.dp), verticalArrangement = Arrangement.spacedBy(12.dp)) {
                        what(Modifier)
                        use()
                    }
                } else {
                    Row(Modifier.fillMaxWidth().padding(horizontal = 16.dp, vertical = 12.dp), horizontalArrangement = Arrangement.spacedBy(12.dp), verticalAlignment = Alignment.CenterVertically) {
                        what(Modifier.weight(1f))
                        use()
                    }
                }
            }
        }
    }
}

/** Audible by your own words, or by a link. It goes once an edition's times are saved. */
@Composable
fun AudibleSheet(row: ShelfRow, actions: BookActions, close: () -> Unit) {
    val search = viewModel(key = "audible ${row.id}") { AudibleSearch(actions, row.bookId) }
    val words = rememberTextFieldState(row.audibleWords)
    val go = { search.search(words.text.toString(), "No matches. Try the title alone, or paste the Audible link.", "Audible search isn't responding. Try again.") }
    AppSheet("Audiobook chapters", { search.left(); close() }, done = search.used) {
        FormPart("No Amazon sign-in needed; only chapter names and times are saved.", search.problem) {
            GlassField(words, "Search Audible or paste a link", keyboard = KeyboardOptions(autoCorrectEnabled = false, imeAction = ImeAction.Search), onSubmit = go)
            PillButton("Search", go, Modifier.fillMaxWidth(), working = search.looking)
        }
        if (!search.editions.isNullOrEmpty()) {
            FormPart {
                Heading("Editions")
                Editions(search)
            }
        }
    }
}
