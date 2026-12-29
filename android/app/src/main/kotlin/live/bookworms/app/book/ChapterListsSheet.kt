package live.bookworms.app.book

import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.foundation.text.input.rememberTextFieldState
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.key
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.saveable.listSaver
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.runtime.toMutableStateList
import androidx.compose.ui.Modifier
import androidx.compose.ui.input.key.type
import androidx.compose.ui.semantics.LiveRegionMode
import androidx.compose.ui.semantics.liveRegion
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontFamily
import androidx.compose.ui.text.input.KeyboardType
import androidx.lifecycle.ViewModel
import androidx.lifecycle.viewModelScope
import androidx.lifecycle.viewmodel.compose.viewModel
import io.github.jan.supabase.postgrest.from
import kotlinx.coroutines.flow.map
import kotlinx.coroutines.launch
import kotlinx.serialization.json.put
import live.bookworms.app.data.ChapterKind
import live.bookworms.app.data.ChapterLists
import live.bookworms.app.data.ShelfRow
import live.bookworms.app.design.AppSheet
import live.bookworms.app.design.FormPart
import live.bookworms.app.design.GlassField
import live.bookworms.app.design.Segments
import live.bookworms.app.design.SheetAction
import live.bookworms.app.design.Theme
import live.bookworms.app.library.BookActions
import live.bookworms.app.library.Outcome
import live.bookworms.rules.ChapterWords
import live.bookworms.rules.Durations
import live.bookworms.rules.Words

/** Saves typed lists for [ChapterListsSheet], also while the phone turns. */
class TypedChapters(private val actions: BookActions, private val bookId: String) : ViewModel() {
    var busy by mutableStateOf(false)
        private set

    /** What came of the last save, good or bad. */
    var said by mutableStateOf<String?>(null)
        private set
    var wrong by mutableStateOf<String?>(null)
        private set
    private var gone = false

    fun save(kind: ChapterKind, lines: String, pages: Int?, length: String?, saved: () -> Unit) {
        if (busy) return
        quiet()
        busy = true
        gone = false
        viewModelScope.launch {
            try {
                var count = 0
                val answer = actions.saveChapters(bookId, kind, lines, pages, length) { count = it }
                if (answer is Outcome.Failed) {
                    if (gone) actions.notes.show(answer.words) else wrong = answer.words
                } else {
                    saved()
                    if (!gone) said = if (count > 0) "Saved ${Words.counted(count, "chapter")}." else "Cleared."
                }
            } finally {
                busy = false
            }
        }
    }

    fun quiet() {
        said = null
        wrong = null
    }

    fun left() {
        gone = true
        quiet()
    }
}

/** The four things you can type, as they were last saved. */
private class Kept(vararg now: String) {
    val texts = now.toList().toMutableStateList()
}

/**
 * A book's chapter lists to type in or put right, a chapter a line (ChapterListEditor on the
 * iPhone). It stays after a save, which says how many chapters it read from what you typed.
 */
@Composable
fun ChapterListsSheet(row: ShelfRow, lists: ChapterLists, actions: BookActions, close: () -> Unit) {
    val saving = viewModel(key = "chapter lists ${row.id}") { TypedChapters(actions, row.bookId) }
    var kind by rememberSaveable { mutableStateOf(ChapterKind.Text) }
    val first = remember { listOf(ChapterWords.typed(lists.text), row.totalPages?.toString().orEmpty(), ChapterWords.typedTimes(lists.audio), lists.audioSeconds?.let(Durations::hourMinute).orEmpty()) }
    val book = rememberTextFieldState(first[0])
    val pages = rememberTextFieldState(first[1])
    val audio = rememberTextFieldState(first[2])
    val length = rememberTextFieldState(first[3])
    val fields = listOf(book, pages, audio, length)
    val kept = rememberSaveable(saver = listSaver({ it.texts.toList() }, { Kept(*it.toTypedArray()) })) { Kept(*first.toTypedArray()) }
    val scroll = rememberScrollState()

    fun save() {
        val at = if (kind == ChapterKind.Text) 0 else 2
        val now = listOf(fields[at], fields[at + 1]).map { it.text.toString() }
        saving.save(kind, now[0], if (at == 0) ChapterWords.pages(now[1]) else null, if (at == 0) null else ChapterWords.length(now[1])) {
            kept.texts[at] = now[0]
            kept.texts[at + 1] = now[1]
        }
    }

    AppSheet(
        "Chapter lists",
        close = {
            saving.left()
            close()
        },
        unsaved = fields.withIndex().any { (i, field) -> field.text.toString() != kept.texts[i] },
        action = SheetAction("Save", saving.busy, ::save), scroll = scroll,
    ) {
        FormPart("Chapter titles may contain spoilers.", saving.wrong) {
            Segments("List", ChapterKind.entries, kind, { if (it == ChapterKind.Text) "Book" else "Audiobook" }) {
                kind = it
                saving.quiet()
            }
            saving.said?.let { Text(it, Modifier.semantics { liveRegion = LiveRegionMode.Polite }, color = Theme.colors.ink) }
        }
        LaunchedEffect(saving.said) { if (saving.said != null) scroll.animateScrollTo(0) }
        key(kind) {
            val ofBook = kind == ChapterKind.Text
            FormPart(
                if (ofBook) "One per line. Add where it starts if you know it: Chapter 3 | p. 40, or Chapter 3 | 12%. Chapters without one are spread evenly."
                else "One per line with its start time: Chapter 3 | 1:02:03.",
            ) {
                GlassField(
                    if (ofBook) book else audio, if (ofBook) "Chapter 1 | p. 1" else "Chapter 1 | 0:00:00", name = if (ofBook) "The book's chapters" else "The audiobook's chapters",
                    lines = 14, least = 8, style = Theme.callout.copy(fontFamily = FontFamily.Monospace), keyboard = KeyboardOptions(autoCorrectEnabled = false),
                )
            }
            FormPart {
                Heading(if (ofBook) "Pages in your copy" else "Audiobook length")
                GlassField(if (ofBook) pages else length, if (ofBook) "For p. numbers" else "16:10", name = if (ofBook) "Pages in your copy" else "Audiobook length", keyboard = KeyboardOptions(keyboardType = if (ofBook) KeyboardType.Number else KeyboardType.Text))
            }
        }
    }
}
