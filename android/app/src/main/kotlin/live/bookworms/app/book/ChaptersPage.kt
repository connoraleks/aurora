package live.bookworms.app.book

import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.FlowRow
import androidx.compose.foundation.layout.calculateEndPadding
import androidx.compose.foundation.layout.calculateStartPadding
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalLayoutDirection
import androidx.compose.ui.semantics.LiveRegionMode
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.semantics.liveRegion
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.SpanStyle
import androidx.compose.ui.text.buildAnnotatedString
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.text.withStyle
import androidx.compose.ui.unit.dp
import androidx.lifecycle.ViewModel
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import androidx.lifecycle.viewModelScope
import kotlinx.coroutines.flow.Flow
import kotlinx.coroutines.flow.collectLatest
import kotlinx.coroutines.flow.map
import kotlinx.coroutines.launch
import live.bookworms.app.R
import live.bookworms.app.data.Backend
import live.bookworms.app.data.BackendError
import live.bookworms.app.data.ChapterLists
import live.bookworms.app.data.ShelfRow
import live.bookworms.app.design.Beside
import live.bookworms.app.design.RoundButton
import live.bookworms.app.design.SmallPill
import live.bookworms.app.design.TextButton
import live.bookworms.app.design.Theme
import live.bookworms.app.design.TitledCard
import live.bookworms.app.design.page
import live.bookworms.app.library.BookActions
import live.bookworms.app.library.ShelfModel
import live.bookworms.app.shell.LocalPageRoom
import live.bookworms.app.shell.Tab.Search
import live.bookworms.rules.ChapterWords

/** One book's chapter lists, for as long as their page is open. */
class ChaptersModel(private val backend: Backend, private val shelf: ShelfModel, val bookId: String) : ViewModel() {
    /** Null until they came. */
    var lists by mutableStateOf<ChapterLists?>(null)
        private set
    var failed by mutableStateOf(false)
        private set
    val copy: Flow<ShelfRow?> = shelf.books.map { shelf.byBook(bookId) }

    init {
        viewModelScope.launch { shelf.load() }
        viewModelScope.launch { shelf.chapterChanges(bookId).collectLatest { ask() } }
    }

    fun again() {
        viewModelScope.launch { ask() }
    }

    private suspend fun ask() {
        failed = false
        try {
            lists = backend.chapters(bookId)
        } catch (_: BackendError) {
            failed = true
        }
    }
}

/** The lists that line up everybody's progress, and the two ways to fill them (ChaptersPanel on the iPhone). */
@Composable
fun ChaptersPage(model: ChaptersModel, actions: BookActions, back: () -> Unit) {
    val copy by model.copy.collectAsStateWithLifecycle(null)
    var way by rememberSaveable { mutableStateOf<ChapterWay?>(null) }
    val room = LocalPageRoom.current
    val direction = LocalLayoutDirection.current
    val start = room.calculateStartPadding(direction)
    val end = room.calculateEndPadding(direction)
    val top = room.calculateTopPadding()
    Box(Modifier.page()) {
        Box(Modifier.fillMaxSize().verticalScroll(rememberScrollState()), contentAlignment = Alignment.TopCenter) {
            Column(
                Modifier.padding(start = start, end = end, top = top + 4.dp, bottom = room.calculateBottomPadding() + 40.dp).widthIn(max = 640.dp).fillMaxWidth(),
                verticalArrangement = Arrangement.spacedBy(12.dp),
            ) {
                Box(Modifier.fillMaxWidth().heightIn(min = 48.dp).padding(horizontal = 60.dp), contentAlignment = Alignment.Center) {
                    Text(copy?.book?.title.orEmpty(), Modifier.semantics { heading() }, textAlign = TextAlign.Center, maxLines = 2, overflow = TextOverflow.Ellipsis, style = Theme.display(18, most = 1.3f))
                }
                TitledCard("Chapters") {
                    Text(
                        "Chapters line up everyone's progress, whatever they're reading on: a listener on “Chapter 12, 14:03” lands on the same spot as a reader on page 210.",
                        color = Theme.colors.inkMuted, style = Theme.footnote,
                    )
                    val lists = model.lists
                    when {
                        lists != null -> Lists(lists) { way = it }
                        model.failed -> Beside(Modifier.fillMaxWidth()) {
                            Text("Couldn't load the chapters.", Modifier.semantics { liveRegion = LiveRegionMode.Polite }, color = Theme.colors.inkMuted, style = Theme.callout)
                            TextButton("Try again", model::again, color = Theme.colors.accent, style = Theme.callout.copy(fontWeight = FontWeight.SemiBold))
                        }
                        else -> CircularProgressIndicator(Modifier.padding(vertical = 12.dp).size(24.dp).semantics { contentDescription = "Loading the chapters" }, color = Theme.colors.inkMuted, strokeWidth = 2.5.dp)
                    }
                }
            }
        }
        RoundButton(R.drawable.back, "Back", back, Modifier.align(Alignment.TopStart).padding(start = start, top = top + 4.dp))
    }
    copy?.let { row -> ChapterSheets(way, row, model.lists ?: ChapterLists(), actions) { way = null } }
}

/** The sheet for a [way] to a book's chapters. */
@Composable
fun ChapterSheets(way: ChapterWay?, row: ShelfRow, lists: ChapterLists, actions: BookActions, close: () -> Unit) = when (way) {
    ChapterWay.Search -> AudibleSheet(row, actions, close)
    ChapterWay.Type -> ChapterListsSheet(row, lists, actions, close)
    null -> {}
}

@Composable
private fun Lists(lists: ChapterLists, open: (ChapterWay) -> Unit) {
    Column(verticalArrangement = Arrangement.spacedBy(6.dp)) {
        Line("Book", ChapterWords.book(lists.text.size, lists.textSource))
        Line("Audiobook", ChapterWords.audiobook(lists.audio.size, lists.audioSeconds, lists.audioSource, lists.audibleAsin))
    }
    FlowRow(Modifier.padding(vertical = 8.dp), horizontalArrangement = Arrangement.spacedBy(8.dp), verticalArrangement = Arrangement.spacedBy(16.dp)) {
        SmallPill(if (lists.audio.isEmpty()) "Find audiobook chapter times" else "Use a different audiobook edition", { open(ChapterWay.Search) }, icon = R.drawable.headphones)
        SmallPill("See or edit the lists", { open(ChapterWay.Type) }, icon = R.drawable.list)
    }
}

@Composable
private fun Line(list: String, words: String) = Text(buildAnnotatedString {
    withStyle(SpanStyle(Theme.colors.ink, fontWeight = FontWeight.SemiBold)) { append("$list: ") }
    append(words)
}, color = Theme.colors.inkMuted, style = Theme.callout)
