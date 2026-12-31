package live.bookworms.app.design

import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.serialization.Serializable
import live.bookworms.app.data.Backend
import live.bookworms.app.data.BackendError
import live.bookworms.app.data.GlowBook
import live.bookworms.app.data.Look
import live.bookworms.app.data.MyTheme
import live.bookworms.app.data.SavedCopies
import live.bookworms.app.data.SavedTheme
import live.bookworms.app.data.page
import live.bookworms.app.data.saved
import live.bookworms.rules.AppTheme
import live.bookworms.rules.PageTheme

/** What the app wears. [theme] is null for its own look, and [glow] holds the books that light it. */
data class Shown(val look: Look = Look(), val theme: PageTheme? = null, val glow: List<GlowBook> = emptyList())

/**
 * Your look across the app: Night or Paper, the glow, and the theme on your page unless you keep it
 * there. Kept on the phone, so the app opens in it before anything answers.
 */
class AppThemeStore(private val backend: Backend, private val copies: SavedCopies) {
    @Serializable
    private data class Kept(val look: Look = Look(), val theme: SavedTheme? = null, val books: List<GlowBook> = emptyList())

    private val now = MutableStateFlow(Shown())
    val shown: StateFlow<Shown> = now.asStateFlow()

    private var kept = Kept()

    /** Goes up with every change of person and every load, so an answer that comes too late is dropped. */
    private var turn = 0

    /** What this phone last saw for [userId], and nothing of anybody before. */
    suspend fun restore(userId: String) {
        val mine = start(Kept())
        val saved = copies.read(userId, COPY, Kept.serializer()) ?: return
        if (mine == turn) show(saved)
    }

    /** Asks the service. What doesn't answer stays as it was. */
    suspend fun refresh(userId: String) {
        val mine = ++turn
        val before = kept
        val look = answer { backend.look() } ?: before.look
        // Never having picked a theme is an answer too, not a failure.
        val theme = answer { listOf(backend.pageTheme()) } ?: listOf(before.theme)
        val glows = theme.first()?.worn()?.glows == true
        val books = if (glows) answer { backend.glowBooks(userId) } ?: before.books else emptyList()
        if (mine != turn) return
        val next = Kept(look, theme.first(), books)
        show(next)
        copies.write(userId, COPY, Kept.serializer(), next)
    }

    /** What you just picked or your account just said, over any answer that's still on its way. */
    suspend fun wear(userId: String, mine: MyTheme) {
        turn++
        val worn = mine.worn
        val next = Kept(worn.look ?: kept.look, worn.theme.saved(worn.appWide), (listOfNotNull(worn.book) + mine.top).distinctBy { it.id })
        show(next)
        copies.write(userId, COPY, Kept.serializer(), next)
    }

    /** Signed out. The copies on the phone go with everybody else's (SavedCopies.clear). */
    fun clear() {
        start(Kept())
    }

    private fun start(with: Kept): Int {
        show(with)
        return ++turn
    }

    private fun show(next: Kept) {
        kept = next
        val theme = next.theme?.worn()
        now.value = Shown(next.look, theme, if (theme?.glows == true) next.books.take(MOST_BOOKS) else emptyList())
    }

    private suspend fun <T : Any> answer(ask: suspend () -> T): T? = try {
        ask()
    } catch (_: BackendError) {
        null
    }

    private companion object {
        const val COPY = "look"

        /** The one that leads, and six along the foot. */
        const val MOST_BOOKS = 7
    }
}

/** The theme as the app wears it, or null when it keeps its own look. */
private fun SavedTheme.worn(): PageTheme? = page.takeIf { appWide && AppTheme.isCustomized(it) }

/** Every backdrop but the app's own is lit by your books. */
private val PageTheme.glows: Boolean get() = backdrop != "glow"
