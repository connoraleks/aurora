package live.bookworms.app.friends

import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.rememberScrollState
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.key
import androidx.compose.runtime.mutableStateMapOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.semantics.clearAndSetSemantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import kotlinx.coroutines.launch
import live.bookworms.app.R
import live.bookworms.app.data.BackendError
import live.bookworms.app.design.Arranged
import live.bookworms.app.design.BookCover
import live.bookworms.app.design.FormPart
import live.bookworms.app.design.GlassPanel
import live.bookworms.app.design.Problem
import live.bookworms.app.design.SmallPill
import live.bookworms.app.design.Theme
import live.bookworms.app.design.Waiting
import live.bookworms.app.library.BookActions
import live.bookworms.app.library.key
import live.bookworms.app.library.unlessOffline
import live.bookworms.app.search.authors
import live.bookworms.rules.SpaceBook
import live.bookworms.rules.TopBooks


/** Eight books at most, in your order (the favorites editor on the iPhone). They needn't be in your library. */
@Composable
internal fun TopStep(parts: PageParts, close: () -> Unit) {
    val scroll = rememberScrollState()
    // Outside the finder: what's on its way there goes on when that closes.
    val scope = rememberCoroutineScope()
    val coming = remember { mutableStateMapOf<String, String>() }
    /** The books that were found and are on the page now, by their key. */
    val known = remember { mutableStateMapOf<String, String>() }
    var finding by rememberSaveable { mutableStateOf(false) }
    var wrong by remember { mutableStateOf<String?>(null) }
    StepSheet(PageStep.Top, parts.your, parts.notes, close, scroll, waits = coming.isNotEmpty()) { page ->
        val top = page.now.top
        val full = top.size >= TopBooks.MOST
        fun put(book: SpaceBook) = page.change { it.copy(top = TopBooks.adding(it.top, book)) }
        fun remove(id: String) = page.change { now -> now.copy(top = now.top.filter { it.id != id }) }
        FormPart(if (full) "That's all eight. Remove one to swap it out." else "Up to 8 all-time favorites. Drag the handles to put them in order. People who can see your library see them.", page.wrong) {
            if (top.isNotEmpty()) {
                val byId = top.associateBy { it.id }
                GlassPanel(padding = 0.dp) {
                    Arranged(
                        { page.now.top.map { it.id } }, { byId[it]?.title.orEmpty() }, scroll, { order -> page.change { now -> now.copy(top = now.top.sortedBy { order.indexOf(it.id) }) } },
                        end = { id -> TakeOff("Remove ${byId[id]?.title}", page.still) { remove(id) } },
                    ) { at, id -> byId[id]?.let { Favorite(at + 1, it) } }
                }
            }
            for (title in coming.values) Waiting("Adding $title")
            if (!full) SmallPill("Add a book", { finding = true }, icon = R.drawable.plus, enabled = page.still)
        }
        if (finding) {
            FavoriteBookSheet(parts, top, known, coming.keys, ::put, ::remove, find = { book ->
                if (book.key !in coming) {
                    coming[book.key] = book.title
                    scope.launch {
                        try {
                            val id = book.bookId ?: parts.catalog(book)
                            known[book.key] = id
                            put(SpaceBook(id, book.title, book.authors, book.coverUrl))
                        } catch (e: BackendError) {
                            wrong = BookActions.DIDNT_SAVE.unlessOffline(e)
                        } finally {
                            coming -= book.key
                        }
                    }
                }
            }) { finding = false }
        }
        wrong?.let { words -> Problem(words) { wrong = null } }
    }
}

@Composable
private fun Favorite(number: Int, book: SpaceBook) = Row(horizontalArrangement = Arrangement.spacedBy(10.dp), verticalAlignment = Alignment.CenterVertically) {
    Text("$number", Modifier.widthIn(min = 16.dp), color = Theme.colors.inkMuted, style = Theme.callout.copy(fontWeight = FontWeight.SemiBold))
    BookCover(book.title, book.authors.firstOrNull(), book.coverUrl, Modifier.width(32.dp).clearAndSetSemantics {}, small = true)
    Text(book.title, maxLines = if (Theme.largeText) Int.MAX_VALUE else 2, overflow = TextOverflow.Ellipsis)
}
