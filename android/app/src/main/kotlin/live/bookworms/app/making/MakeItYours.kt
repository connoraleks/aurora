package live.bookworms.app.making

import androidx.lifecycle.ViewModel
import androidx.lifecycle.viewModelScope
import kotlinx.coroutines.Job
import kotlinx.coroutines.async
import kotlinx.coroutines.coroutineScope
import kotlinx.coroutines.delay
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.SharingStarted
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.flow.combine
import kotlinx.coroutines.flow.stateIn
import kotlinx.coroutines.flow.update
import kotlinx.coroutines.launch
import kotlinx.coroutines.sync.Mutex
import kotlinx.coroutines.sync.withLock
import live.bookworms.app.data.GlowBook
import live.bookworms.app.data.MyTheme
import live.bookworms.app.data.Worn
import live.bookworms.app.friends.YourPage
import live.bookworms.app.library.BookActions
import live.bookworms.app.library.Outcome
import live.bookworms.app.library.ShelfLooks
import live.bookworms.app.theme.ThemeModel
import live.bookworms.rules.ShelfLook
import live.bookworms.rules.SpaceBook

/** What Make it yours lets you pick itself. The rest of it opens sheets that save on their own. */
data class Picks(val genres: List<String>, val top: List<SpaceBook>, val worn: Worn, val shelf: ShelfLook)

/**
 * Make it yours: what your account has, with what you picked just now on top. A pick shows at once and is
 * saved a moment later, each part of it through the model that has it, so another sheet's changes show here
 * and the other way around. One that can't be saved stays picked until you try again or [drop] it.
 */
class MakeItYours(private val your: YourPage, private val dress: ThemeModel, private val looks: ShelfLooks) : ViewModel() {
    /** What isn't saved yet. */
    private class Waiting(val genres: List<String>? = null, val top: List<SpaceBook>? = null, val worn: Worn? = null, val shelf: ShelfLook? = null)

    private val waiting = MutableStateFlow(Waiting())
    private val theme = MutableStateFlow<MyTheme?>(null)

    /** Null until all of it is known. */
    val picks: StateFlow<Picks?> = combine(theme, your.page, dress.account, looks.look, waiting) { _, _, _, _, _ -> current() }.stateIn(viewModelScope, SharingStarted.Eagerly, null)

    private val said = MutableStateFlow<String?>(null)

    /** Why the last pick isn't saved. */
    val wrong: StateFlow<String?> = said.asStateFlow()

    /** Something you picked isn't saved. */
    val waits: Boolean get() = waiting.value.run { genres != null || top != null || worn != null || shelf != null }

    private var soon: Job? = null
    private val turn = Mutex()

    private fun current(): Picks? {
        if (theme.value == null) return null
        val page = your.page.value ?: return null
        val worn = dress.account.value ?: return null
        val picked = waiting.value
        val built = looks.look.value
        return Picks(picked.genres ?: page.genres, picked.top ?: page.top, picked.worn ?: worn, picked.shelf?.let { built.copy(style = it.style, back = it.back, edge = it.edge) } ?: built)
    }

    /** Whether all of it could be asked. What's known already stays while it can't. */
    suspend fun load(): Boolean = coroutineScope {
        val page = async { your.load() }
        val shelf = async { looks.load() }
        val worn = dress.load()
        val all = page.await() && shelf.await() && worn != null
        if (all) theme.value = worn
        all
    }

    /** What you pick, from what's picked by now. */
    fun change(to: (Picks) -> Picks) {
        val had = current() ?: return
        val next = to(had)
        waiting.update {
            Waiting(next.genres.takeIf { new -> new != had.genres } ?: it.genres, next.top.takeIf { new -> new != had.top } ?: it.top, next.worn.takeIf { new -> new != had.worn } ?: it.worn, next.shelf.takeIf { new -> new != had.shelf } ?: it.shelf)
        }
        said.value = null
        soon?.cancel()
        soon = viewModelScope.launch {
            delay(PAUSE_MS)
            soon = null
            save()
        }
    }

    /** Without waiting for the next pick, or for how it goes. */
    fun saveNow() {
        if (waits) viewModelScope.launch { save() }
    }

    /** Saves what you picked now, and what you pick meanwhile. It goes on when who asked goes away. False when some of it couldn't be. */
    suspend fun save(): Boolean {
        soon?.cancel()
        soon = null
        return viewModelScope.async { turn.withLock { all() } }.await()
    }

    private suspend fun all(): Boolean {
        while (true) {
            val now = waiting.value
            val failed = listOfNotNull(
                if (now.genres == null && now.top == null) null else your.save { it.copy(genres = now.genres ?: it.genres, top = now.top ?: it.top) }.failed {
                    Waiting(it.genres.unless(now.genres), it.top.unless(now.top), it.worn, it.shelf)
                },
                now.worn?.let { worn -> dress.save(dressed() ?: return false, worn).failed { Waiting(it.genres, it.top, it.worn.unless(worn), it.shelf) } },
                now.shelf?.let { shelf -> looks.save(looks.look.value.copy(style = shelf.style, back = shelf.back, edge = shelf.edge)).failed { Waiting(it.genres, it.top, it.worn, it.shelf.unless(shelf)) } },
            )
            if (failed.isNotEmpty()) {
                said.value = failed.first()
                return false
            }
            if (!waits) break
        }
        said.value = null
        return true
    }

    /** Your theme as it was asked, with the Top 8 you have by now: the app can glow with it. */
    private fun dressed(): MyTheme? = theme.value?.copy(top = your.page.value?.top.orEmpty().map { GlowBook(it.id, it.title, it.coverUrl) })

    /** Why it isn't saved. When it is, [then] says what still waits. */
    private fun Outcome.failed(then: (Waiting) -> Waiting): String? {
        if (this == Outcome.Saved) waiting.update(then)
        return when (this) {
            Outcome.Saved -> null
            is Outcome.Failed -> words
            else -> BookActions.DIDNT_SAVE
        }
    }

    /** What was picked, if it's another one than what's [saved] by now. */
    private fun <T : Any> T?.unless(saved: T?): T? = takeIf { it !== saved }

    /** Goes back to what your account has. */
    fun drop() {
        soon?.cancel()
        soon = null
        said.value = null
        waiting.value = Waiting()
    }

    private companion object {
        /** So trying a few colors is one save. */
        const val PAUSE_MS = 500L
    }
}
