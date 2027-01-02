package live.bookworms.app.library

import androidx.compose.foundation.layout.Box
import androidx.compose.runtime.Composable
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.State
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.rememberUpdatedState
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.runtime.staticCompositionLocalOf
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalContext
import androidx.lifecycle.Lifecycle
import androidx.lifecycle.ViewModelStoreOwner
import androidx.lifecycle.compose.LocalLifecycleOwner
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import androidx.lifecycle.repeatOnLifecycle
import androidx.lifecycle.viewmodel.compose.LocalViewModelStoreOwner
import java.io.Serializable
import kotlinx.coroutines.launch
import live.bookworms.app.R
import live.bookworms.app.book.CoverSheet
import live.bookworms.app.book.FinishDateSheet
import live.bookworms.app.data.ChapterLists
import live.bookworms.app.data.ShelfRow
import live.bookworms.app.design.Choice
import live.bookworms.app.design.ChoiceMenu
import live.bookworms.app.design.Hold
import live.bookworms.app.design.MenuButton
import live.bookworms.app.design.NO_SHARING
import live.bookworms.app.design.Problem
import live.bookworms.app.design.Question
import live.bookworms.app.design.shareWords
import live.bookworms.app.friends.KnownLoans
import live.bookworms.app.friends.LendSheet
import live.bookworms.app.friends.LendingHere
import live.bookworms.app.friends.SharedBook
import live.bookworms.app.friends.found
import live.bookworms.app.friends.shared
import live.bookworms.app.log.LogSheet
import live.bookworms.app.log.Timed
import live.bookworms.app.search.CatalogMoves
import live.bookworms.app.search.addingChoices
import live.bookworms.app.search.sharing
import live.bookworms.app.search.yours
import live.bookworms.app.timer.TimerModel
import live.bookworms.rules.Bookcase
import live.bookworms.rules.FoundBook
import live.bookworms.rules.Lending
import live.bookworms.rules.SpaceBook
import live.bookworms.rules.WebLinks

/** What a book of yours offers wherever it stands: when it's held, and behind its ⋯. Null where there's nobody to do it. */
val LocalBookMenu = staticCompositionLocalOf<BookMenu?> { null }

/** Set where the books and stacks that stand there are somebody else's: then a book has the menu of your [own] copy of it, or without one what gets you the book, and a stack has none. */
val LocalTheirs = staticCompositionLocalOf<Theirs?> { null }

class Theirs(/** What one of their books offers besides. */ val extra: (ShelfRow) -> BookExtra? = { null }, val own: (bookId: String) -> ShelfRow?)

/** One more [choice] in a book's menu. It can change while the menu is open, and [opened] is when to find out what it says. */
class BookExtra(val opened: () -> Unit, val choice: () -> Choice)

/** What a menu asks before anything is changed. */
private enum class Asks { Log, FinishDate, Cover, NewShelf, Lend, Remove, RenameStack, Unstack }

/** [id] is the copy's, or the stack's. */
private data class Asking(val what: Asks, val id: String, /** To start from. */ val day: String? = null) : Serializable

/** The choices for a book of yours (BookMenuItems on the iPhone). */
class BookMenu internal constructor(
    private val log: (ShelfRow) -> Unit, private val finishToday: (ShelfRow) -> Unit, private val finishEarlier: (ShelfRow, day: String?) -> Unit,
    private val move: (ShelfRow, status: String) -> Unit, private val cover: (ShelfRow) -> Unit, private val recommend: (ShelfRow) -> Unit, private val lend: (ShelfRow) -> Choice?,
    /** The same for one that isn't in your library. */ internal val recommendFound: (FoundBook) -> Unit, private val share: (ShelfRow) -> Unit, private val takeOut: (ShelfRow) -> Unit,
    internal val shelves: ShelfMoves, private val stacks: StackMoves,
    /** Your copy of a book that stands somewhere else. */ internal val yours: (bookId: String) -> ShelfRow?,
    /** Puts a book you don't have in your library. None until it's known what's there, or one of yours would pass for new. */ internal val catalog: () -> CatalogMoves?,
    /** Does it, and says when it didn't save. */ internal val does: (suspend () -> Outcome) -> Unit,
) {
    /** With one that puts it in [place] among the books it stands with, and an [extra] one. */
    fun choices(row: ShelfRow, place: Choice? = null, extra: Choice? = null): List<Choice> = buildList {
        if (row.status == "finished") {
            add(Choice("Change finish date…", R.drawable.calendar) { finishEarlier(row, null) })
        } else {
            add(logging(row))
            add(Choice("Finished it today", R.drawable.check) { finishToday(row) })
        }
        Bookcase.statuses.filter { it != row.status }.forEachIndexed { i, status ->
            val apart = i == 0
            // When you read it is asked first.
            add(if (status == "finished") Choice("Read…", apart = apart, under = MOVE.takeIf { apart }) { finishEarlier(row, null) } else Choice(Bookcase.title(status), apart = apart, under = MOVE.takeIf { apart }) { move(row, status) })
        }
        place?.let(::add)
        shelves.choice(row)?.let(::add)
        leaveStack(row)?.let(::add)
        add(Choice("Choose cover art", R.drawable.picture, apart = true) { cover(row) })
        add(recommending { recommend(row) })
        lend(row)?.let(::add)
        extra?.let(::add)
        add(Choice("Share", R.drawable.share) { share(row) })
        add(Choice("Remove from library", R.drawable.remove, danger = true, apart = true) { takeOut(row) })
    }

    /** Opens the sheet that logs where you are. */
    internal fun logging(row: ShelfRow, apart: Boolean = false) = Choice("Log progress", R.drawable.plus, apart = apart) { log(row) }

    /** Asks when it was finished, starting from [day]. */
    internal fun finishOn(row: ShelfRow, day: String) = finishEarlier(row, day)

    /** Out of the stack it's in, when it is in one. */
    internal fun leaveStack(row: ShelfRow): Choice? = stacks.leave(row)

    /** What a stack of yours offers. */
    fun choices(stackId: String): List<Choice> = stacks.choices(stackId)

    private companion object {
        const val MOVE = "Move to"
    }
}

/** Sends a book to friends, whether it's yours or not. */
internal fun recommending(apart: Boolean = false, go: () -> Unit) = Choice("Recommend to a friend", R.drawable.send, apart = apart, pick = go)

/** One tap lends it. Once it's on the shelf or out it says so, and [opens] how it's lent, as it does when nobody could say. */
private fun lending(row: ShelfRow, known: KnownLoans, opens: () -> Unit, lend: () -> Unit): Choice? {
    val now = Lending.menu(row.id, row.bookId, row.status, row.format, known.lending.orEmpty(), known.borrowing.orEmpty()) ?: return null
    val sure = now.on || known.lending != null && known.borrowing != null
    return Choice("Lend this copy", R.drawable.swap, note = now.value.takeIf { now.on }, pick = if (sure && !now.on) lend else opens)
}

/** What can be done with your stacks from a menu. */
internal class StackMoves(private val names: State<Map<String, String>?>, private val takeOut: (ShelfRow) -> Unit, private val rename: (stackId: String) -> Unit, private val takeApart: (stackId: String) -> Unit) {
    /** For a book in one. */
    fun leave(row: ShelfRow): Choice? = names.value?.get(row.stackId)?.let { name -> Choice("Take out of “$name”", R.drawable.unstack) { takeOut(row) } }

    fun choices(stackId: String): List<Choice> = listOf(
        Choice("Rename…", R.drawable.edit) { rename(stackId) },
        Choice("Unstack all", R.drawable.unstack, danger = true, apart = true) { takeApart(stackId) },
    )
}

/**
 * Gives every book and every stack of yours in [content] its menu, and shows what that asks over all of it, so a
 * sheet stays when its book moves to another shelf or the page goes away. [owner] keeps what a sheet
 * knows when the phone turns. [recommend] opens what sends a book to friends, and [lending] is what lends it to one.
 */
@Composable
fun BookMenus(shelf: ShelfModel, mine: MyShelves, stacks: StackStore, adding: Adding, actions: BookActions, timer: TimerModel, chapters: suspend (bookId: String) -> ChapterLists, recommend: (SharedBook) -> Unit, lending: LendingHere, owner: ViewModelStoreOwner, content: @Composable () -> Unit) {
    var asking by rememberSaveable { mutableStateOf<Asking?>(null) }
    var problem by rememberSaveable { mutableStateOf<String?>(null) }
    val scope = rememberCoroutineScope()
    val context = LocalContext.current
    val shelves = mine.all.collectAsStateWithLifecycle()
    val names = stacks.names.collectAsStateWithLifecycle()
    val recommends by rememberUpdatedState(recommend)
    val loans = lending.store.mine.collectAsStateWithLifecycle()
    val hidden by rememberUpdatedState(lending.hidden)
    val books = shelf.books.collectAsStateWithLifecycle()
    // Books stand on pages that don't ask for your library themselves.
    val life = LocalLifecycleOwner.current
    LaunchedEffect(shelf, life) { life.repeatOnLifecycle(Lifecycle.State.RESUMED) { shelf.load() } }
    val share by rememberUpdatedState(sharing(adding) { problem = it })
    val menu = remember(actions, adding, scope, context, shelves, names, books, lending.store, loans) {
        fun run(change: suspend () -> Outcome) {
            scope.launch { (change() as? Outcome.Failed)?.let { problem = it.words } }
        }
        // Nothing where it's held shows that it came in, so that's said.
        val catalog = CatalogMoves(emptySet(), emptySet(), adding::copy, {}, { share(it) }) { book, status, onto -> run { adding.add(book, status, tell = true, onto = onto) } }
        BookMenu(
            log = { asking = Asking(Asks.Log, it.id) },
            finishToday = { run { actions.finishToday(it) } },
            finishEarlier = { row, day -> asking = Asking(Asks.FinishDate, row.id, day) },
            move = { row, status -> run { actions.setStatus(row, status) } },
            cover = { asking = Asking(Asks.Cover, it.id) },
            recommend = { recommends(it.shared()) },
            lend = { row ->
                lending(row, loans.value, { asking = Asking(Asks.Lend, row.id) }) {
                    run {
                        lending.store.lend(row.id, true, Lending.REMIND_FIRST, null).also {
                            if (it == Outcome.Saved) actions.notes.show(if (hidden) Lending.LENT_HIDDEN else Lending.LENT_NOW) { run { lending.store.lend(row.id, false, null, null) } }
                        }
                    }
                }
            },
            recommendFound = { book -> scope.launch { adding.idTo("recommend", book) { problem = it }?.let { recommends(SharedBook(it, book.title)) } } },
            share = { if (!context.shareWords(WebLinks.book(it.bookId))) problem = NO_SHARING },
            takeOut = { asking = Asking(Asks.Remove, it.id) },
            shelves = ShelfMoves(
                shelves,
                set = { row, on, put, tell -> run { if (put) mine.put(on, listOf(row.id), tell) else mine.take(on, listOf(row.id), tell) } },
                put = { copyId, on -> mine.put(on, listOf(copyId), tell = true) },
                make = { asking = Asking(Asks.NewShelf, it.id) },
            ),
            stacks = StackMoves(names, { run { stacks.takeOut(listOf(it)) } }, { asking = Asking(Asks.RenameStack, it) }, { asking = Asking(Asks.Unstack, it) }),
            yours = { id -> books.value?.find { it.bookId == id } },
            catalog = { catalog.takeIf { books.value != null } },
            does = ::run,
        )
    }
    CompositionLocalProvider(LocalBookMenu provides menu, content = content)

    asking?.let { (what, id, day) ->
        val close = { asking = null }
        if (what == Asks.RenameStack || what == Asks.Unstack) {
            val all = names.value ?: return@let
            val name = all[id]
            LaunchedEffect(name == null) {
                // It went while this was open.
                if (name != null) return@LaunchedEffect
                if (what == Asks.RenameStack) problem = StackStore.GONE
                close()
            }
            if (name == null) return@let
            if (what == Asks.RenameStack) {
                CompositionLocalProvider(LocalViewModelStoreOwner provides owner) { StackNameSheet(id, name, stacks, close) }
            } else {
                Question("Unstack “$name”?", "Unstack all", { scope.launch { (stacks.takeApart(id) as? Outcome.Failed)?.let { problem = it.words } } }, "Every book stays in your library.", close = close)
            }
            return@let
        }
        val books by shelf.books.collectAsStateWithLifecycle()
        // It may have been removed somewhere else.
        val row = books?.find { it.id == id } ?: return@let
        when (what) {
            Asks.Log -> {
                // As it was when the sheet opened.
                val timed by rememberSaveable(id) { mutableStateOf(timer.now.value?.takeIf { it.shelfId == id }?.let { Timed(timer.minutes(id)) }) }
                CompositionLocalProvider(LocalViewModelStoreOwner provides owner) { LogSheet(row, { chapters(row.bookId) }, actions, close, timed) }
            }
            Asks.FinishDate -> FinishDateSheet(row, actions, day, close)
            Asks.Cover -> CompositionLocalProvider(LocalViewModelStoreOwner provides owner) { CoverSheet(row, actions, { menu.does { actions.chooseCover(row, it) } }, close) }
            Asks.NewShelf -> CompositionLocalProvider(LocalViewModelStoreOwner provides owner) {
                ShelfNameSheet(null, shelves.value.orEmpty().map { it.name }, mine.notes, close) { name, _ -> mine.make(name, with = listOf(id), tell = true) }
            }
            Asks.Lend -> CompositionLocalProvider(LocalViewModelStoreOwner provides owner) { LendSheet(row, lending, shelf.private.collectAsStateWithLifecycle().value?.contains(id) == true, close) }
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
            Asks.RenameStack, Asks.Unstack -> {}
        }
    }
    problem?.let { Problem(it) { problem = null } }
}

/** What this book offers, whosever it is. */
@Composable
private fun choicesFor(row: ShelfRow, place: Choice?, extra: BookExtra?): (() -> List<Choice>)? {
    val theirs = LocalTheirs.current
    return choicesFor(if (theirs == null) row else theirs.own(row.bookId), place, extra) { FoundBook(row.book.title, authors = row.book.authors, coverUrl = row.coverUrl, bookId = row.bookId) }
}

/** Of a book you have no copy of, what gets you [one]. Nothing as long as it isn't known whether you do (AnyBookMenu on the iPhone). */
@Composable
private fun choicesFor(yours: ShelfRow?, place: Choice?, extra: BookExtra?, one: () -> FoundBook): (() -> List<Choice>)? {
    val menu = LocalBookMenu.current ?: return null
    if (yours != null) return { menu.choices(yours, place, extra?.choice?.invoke()) }
    val catalog = menu.catalog() ?: return null
    // Every place these stand in leads to the book's page by itself.
    return { addingChoices(one(), catalog, menu, sees = false, extra = extra?.choice?.invoke()) }
}

@Composable
private fun extraOf(row: ShelfRow): BookExtra? = LocalTheirs.current?.extra?.invoke(row)

/** Gives [content] what holding it does: the menu of this book of yours, or where they're somebody else's the one it has for you. */
@Composable
internal fun Held(row: ShelfRow?, modifier: Modifier = Modifier, place: Choice? = null, content: @Composable (Hold?) -> Unit) {
    val extra = row?.let { extraOf(it) }
    HeldFor(row?.let { choicesFor(it, place, extra) }, modifier, { extra?.opened?.invoke() }, content)
}

/** The same for a book that stands somewhere else than in your library. [yours] is your copy of it. */
@Composable
internal fun Held(book: SpaceBook, modifier: Modifier = Modifier, yours: ShelfRow? = yoursOf(book.id), content: @Composable (Hold?) -> Unit) = HeldFor(choicesFor(yours, null, null) { book.found }, modifier, content = content)

@Composable
private fun yoursOf(bookId: String): ShelfRow? = (LocalTheirs.current?.own ?: LocalBookMenu.current?.yours)?.invoke(bookId)

/** The same for a stack of yours. */
@Composable
internal fun HeldStack(stackId: String?, modifier: Modifier = Modifier, content: @Composable (Hold?) -> Unit) {
    val menu = LocalBookMenu.current.takeIf { LocalTheirs.current == null }
    HeldFor(if (stackId == null || menu == null) null else ({ menu.choices(stackId) }), modifier, content = content)
}

/** The same for anything with [choices] of its own. Hears when they're [opened]. */
@Composable
internal fun HeldFor(choices: (() -> List<Choice>)?, modifier: Modifier = Modifier, opened: () -> Unit = {}, content: @Composable (Hold?) -> Unit) = Box(modifier) {
    var open by remember { mutableStateOf(false) }
    // The finger that held it moved on with it.
    val carrying = LocalBookDrag.current?.carried != null
    LaunchedEffect(carrying) { if (carrying) open = false }
    content(if (choices == null) null else Hold("More options") {
        open = true
        opened()
    })
    if (choices != null) ChoiceMenu(open && !carrying, { open = false }, choices())
}

/** The same menu for who doesn't know about holding. */
@Composable
internal fun MoreButton(row: ShelfRow, modifier: Modifier = Modifier, place: Choice? = null) {
    val extra = extraOf(row)
    val choices = choicesFor(row, place, extra) ?: return
    MoreButton("More options for ${row.book.title}", modifier, { extra?.opened?.invoke() }) { choices() }
}

@Composable
internal fun MoreButton(says: String, modifier: Modifier = Modifier, opened: () -> Unit = {}, choices: BookMenu.() -> List<Choice>) {
    val menu = LocalBookMenu.current ?: return
    var open by remember { mutableStateOf(false) }
    MenuButton(says, open, {
        open = it
        if (it) opened()
    }, modifier, menu.choices())
}
