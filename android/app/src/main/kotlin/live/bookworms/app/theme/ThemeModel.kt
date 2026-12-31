package live.bookworms.app.theme

import androidx.lifecycle.ViewModel
import androidx.lifecycle.viewModelScope
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.sync.Mutex
import kotlinx.coroutines.sync.withLock
import live.bookworms.app.data.BackendError
import live.bookworms.app.data.MyTheme
import live.bookworms.app.data.ThemeBackend
import live.bookworms.app.data.Worn
import live.bookworms.app.data.changes
import live.bookworms.app.data.line
import live.bookworms.app.design.AppThemeStore
import live.bookworms.app.design.Shown
import live.bookworms.app.library.BookActions
import live.bookworms.app.library.Notes
import live.bookworms.app.library.Outcome
import live.bookworms.app.library.outlasting

/**
 * Your theme, for Theme and colors. What you pick there is the sheet's own until it's saved. Your
 * page is saved first, then Night or Paper and the glow, which are your settings. The app wears
 * each as soon as it's saved.
 */
class ThemeModel(private val backend: ThemeBackend, private val themes: AppThemeStore, private val userId: String, private val notes: Notes) : ViewModel() {
    private val known = MutableStateFlow<Worn?>(null)

    /** What your account has, as far as the phone knows. Null before it was asked. */
    val account: StateFlow<Worn?> = known.asStateFlow()

    /** What the app wears now. */
    val shown: StateFlow<Shown> = themes.shown

    private val saves = MutableStateFlow(0)

    /** How often your page's part of it was saved: whoever shows your page asks for it again. */
    val saved: StateFlow<Int> = saves.asStateFlow()

    private val turn = Mutex()

    /** An answer got lost, and what your account has couldn't be asked since. */
    private var inDoubt = false

    /** Null when it can't be had. While something is still being saved, it's asked after that. */
    suspend fun load(): MyTheme? = try {
        turn.withLock { ask() }
    } catch (_: BackendError) {
        null
    }

    private suspend fun ask(): MyTheme = backend.myTheme(userId).also {
        inDoubt = false
        wear(it, it.worn)
    }

    /** From what you had when you began, [mine], or have saved since. */
    suspend fun save(mine: MyTheme, to: Worn): Outcome = viewModelScope.outlasting(notes) {
        turn.withLock {
            if (inDoubt) {
                try {
                    ask()
                } catch (e: BackendError) {
                    return@withLock Outcome.Failed(words(e))
                }
                // The rest came, but not whether it's Night or Paper.
                if (to.look != null && known.value?.look == null) {
                    inDoubt = true
                    return@withLock Outcome.Failed(BookActions.DIDNT_SAVE)
                }
            }
            val had = known.value ?: mine.worn
            val next = to.copy(note = to.line)
            sent(had.changes(next).keys, { backend.saveTheme(had, next) }) { it.changes(next).keys }?.let { return@withLock Outcome.Failed(words(it)) }
            val page = next.copy(look = had.look)
            wear(mine, page)
            if (had.changes(next).isNotEmpty()) saves.value++
            val look = next.look
            if (had.look != null && look != null) {
                sent(had.look.changes(look).keys, { backend.saveLook(had.look, look) }) { it.look?.changes(look)?.keys }?.let {
                    val saved = had.changes(next).isNotEmpty()
                    return@withLock Outcome.Failed(if (saved) "Your theme is saved, but Night or Paper and the glow aren't. ${if (it.isOffline) BookActions.OFFLINE else "Try again."}" else words(it))
                }
                wear(mine, next)
            }
            Outcome.Saved
        }
    }

    /** Null once it's saved. When the answer gets lost, what your account has now decides: [left] is what it still has different. */
    private suspend fun sent(changes: Set<String>, save: suspend () -> Unit, left: (Worn) -> Set<String>?): BackendError? {
        try {
            save()
        } catch (e: BackendError) {
            if (!e.isUnsure) return e
            val now = try {
                backend.myTheme(userId).worn
            } catch (_: BackendError) {
                inDoubt = true
                return e
            }
            val still = left(now)
            if (still == null) inDoubt = true
            if (still == null || changes.any { it in still }) return e
        }
        return null
    }

    private suspend fun wear(mine: MyTheme, worn: Worn) {
        known.value = worn
        themes.wear(userId, mine.copy(worn = worn))
    }

    private fun words(e: BackendError) = if (e.isOffline) BookActions.OFFLINE else BookActions.DIDNT_SAVE
}
