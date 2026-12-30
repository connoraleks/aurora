package live.bookworms.app.library

import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.material3.Icon
import androidx.compose.runtime.Composable
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.runtime.staticCompositionLocalOf
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.res.painterResource
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.unit.dp
import androidx.lifecycle.ViewModelStoreOwner
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import androidx.lifecycle.viewmodel.compose.LocalViewModelStoreOwner
import java.io.Serializable
import kotlinx.coroutines.launch
import kotlinx.serialization.json.add
import live.bookworms.app.R
import live.bookworms.app.book.FinishDateSheet
import live.bookworms.app.data.ChapterLists
import live.bookworms.app.data.ShelfRow
import live.bookworms.app.design.Choice
import live.bookworms.app.design.ChoiceMenu
import live.bookworms.app.design.Hold
import live.bookworms.app.design.NO_SHARING
import live.bookworms.app.design.Problem
import live.bookworms.app.design.Question
import live.bookworms.app.design.Theme
import live.bookworms.app.design.shareWords
import live.bookworms.app.log.LogSheet
import live.bookworms.app.log.Timed
import live.bookworms.app.search.yours
import live.bookworms.app.timer.TimerModel
import live.bookworms.rules.Bookcase
import live.bookworms.rules.WebLinks

/** What a book of yours offers wherever it stands: when it's held, and behind its ⋯. Null where there's nobody to do it. */
val LocalBookMenu = staticCompositionLocalOf<BookMenu?> { null }

/** What a menu asks before anything is changed. */
private enum class Asks { Log, FinishDate, NewShelf, Remove }

private data class Asking(val what: Asks, val shelfId: String) : Serializable

/** The choices for a book of yours (BookMenuItems on the iPhone). */
class BookMenu internal constructor(
    private val log: (ShelfRow) -> Unit, private val finishToday: (ShelfRow) -> Unit, private val finishEarlier: (ShelfRow) -> Unit,
    private val move: (ShelfRow, status: String) -> Unit, private val share: (ShelfRow) -> Unit, private val takeOut: (ShelfRow) -> Unit,
    internal val shelves: ShelfMoves,
) {
    fun choices(row: ShelfRow): List<Choice> = buildList {
        if (row.status == "finished") {
            add(Choice("Change finish date…", R.drawable.calendar) { finishEarlier(row) })
        } else {
            add(Choice("Log progress", R.drawable.plus) { log(row) })
            add(Choice("Finished it today", R.drawable.check) { finishToday(row) })
        }
        Bookcase.statuses.filter { it != row.status }.forEachIndexed { i, status ->
            val apart = i == 0
            // When you read it is asked first.
            add(if (status == "finished") Choice("Read…", apart = apart, under = MOVE.takeIf { apart }) { finishEarlier(row) } else Choice(Bookcase.title(status), apart = apart, under = MOVE.takeIf { apart }) { move(row, status) })
        }
        shelves.choice(row)?.let(::add)
        add(Choice("Share", R.drawable.share, apart = true) { share(row) })
        add(Choice("Remove from library", R.drawable.remove, danger = true, apart = true) { takeOut(row) })
    }

    private companion object {
        const val MOVE = "Move to"
    }
}

/**
 * Gives every book of yours in [content] its menu, and shows what that asks over all of it, so a
 * sheet stays when its book moves to another shelf or the page goes away. [owner] keeps what a sheet
 * knows when the phone turns.
 */
@Composable
fun BookMenus(shelf: ShelfModel, mine: MyShelves, actions: BookActions, timer: TimerModel, chapters: suspend (bookId: String) -> ChapterLists, owner: ViewModelStoreOwner, content: @Composable () -> Unit) {
    var asking by rememberSaveable { mutableStateOf<Asking?>(null) }
    var problem by rememberSaveable { mutableStateOf<String?>(null) }
    val scope = rememberCoroutineScope()
    val context = LocalContext.current
    val shelves = mine.all.collectAsStateWithLifecycle()
    val menu = remember(actions, scope, context, shelves) {
        fun run(change: suspend () -> Outcome) {
            scope.launch { (change() as? Outcome.Failed)?.let { problem = it.words } }
        }
        BookMenu(
            log = { asking = Asking(Asks.Log, it.id) },
            finishToday = { run { actions.finishToday(it) } },
            finishEarlier = { asking = Asking(Asks.FinishDate, it.id) },
            move = { row, status -> run { actions.setStatus(row, status) } },
            share = { if (!context.shareWords(WebLinks.book(it.bookId))) problem = NO_SHARING },
            takeOut = { asking = Asking(Asks.Remove, it.id) },
            shelves = ShelfMoves(
                shelves,
                set = { row, on, put, tell -> run { if (put) mine.put(on, listOf(row.id), tell) else mine.take(on, listOf(row.id), tell) } },
                put = { copyId, on -> mine.put(on, listOf(copyId), tell = true) },
                make = { asking = Asking(Asks.NewShelf, it.id) },
            ),
        )
    }
    CompositionLocalProvider(LocalBookMenu provides menu, content = content)

    asking?.let { (what, id) ->
        val books by shelf.books.collectAsStateWithLifecycle()
        // It may have been removed somewhere else.
        val row = books?.find { it.id == id } ?: return@let
        val close = { asking = null }
        when (what) {
            Asks.Log -> {
                // As it was when the sheet opened.
                val timed by rememberSaveable(id) { mutableStateOf(timer.now.value?.takeIf { it.shelfId == id }?.let { Timed(timer.minutes(id)) }) }
                CompositionLocalProvider(LocalViewModelStoreOwner provides owner) { LogSheet(row, { chapters(row.bookId) }, actions, close, timed) }
            }
            Asks.FinishDate -> FinishDateSheet(row, actions, close)
            Asks.NewShelf -> CompositionLocalProvider(LocalViewModelStoreOwner provides owner) {
                ShelfNameSheet(null, shelves.value.orEmpty().map { it.name }, mine.notes, close) { name, _ -> mine.make(name, with = listOf(id), tell = true) }
            }
            Asks.Remove -> Question(
                "Remove “${row.book.title}” from your library?", "Remove",
                {
                    scope.launch {
                        when (val outcome = actions.remove(row)) {
                            is Outcome.Failed -> problem = outcome.words
                            Outcome.Saved -> actions.notes.show("Removed ${row.book.title}")
                            Outcome.Busy -> {}
                        }
                    }
                },
                message = "Its progress history, rating and review go too.", close = close,
            )
        }
    }
    problem?.let { Problem(it) { problem = null } }
}

/** Gives [content] what holding it does, when the book is yours. */
@Composable
internal fun Held(row: ShelfRow?, modifier: Modifier = Modifier, content: @Composable (Hold?) -> Unit) = Box(modifier) {
    val menu = LocalBookMenu.current
    var open by remember { mutableStateOf(false) }
    content(if (row == null || menu == null) null else Hold("More options") { open = true })
    if (row != null && menu != null) ChoiceMenu(open, { open = false }, menu.choices(row))
}

/** The same menu for who doesn't know about holding. */
@Composable
internal fun MoreButton(row: ShelfRow, modifier: Modifier = Modifier) {
    val menu = LocalBookMenu.current ?: return
    var open by remember { mutableStateOf(false) }
    Box(modifier) {
        Box(
            Modifier.size(48.dp).clip(CircleShape).clickable(role = Role.Button) { open = true }.semantics { contentDescription = "More options for ${row.book.title}" },
            contentAlignment = Alignment.Center,
        ) { Icon(painterResource(R.drawable.more), null, Modifier.size(22.dp), tint = Theme.colors.inkMuted) }
        ChoiceMenu(open, { open = false }, menu.choices(row))
    }
}
