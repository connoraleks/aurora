package live.bookworms.app.shelves

import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.ui.semantics.SemanticsActions
import androidx.compose.ui.test.SemanticsMatcher
import androidx.compose.ui.test.SemanticsNodeInteraction
import androidx.compose.ui.test.hasSetTextAction
import androidx.compose.ui.test.hasText
import androidx.compose.ui.test.performSemanticsAction
import androidx.compose.ui.test.performTextReplacement
import androidx.compose.ui.unit.dp
import androidx.lifecycle.lifecycleScope
import kotlinx.coroutines.flow.merge
import kotlinx.coroutines.launch
import live.bookworms.app.data.BackendError
import live.bookworms.app.data.ME
import live.bookworms.app.friends.OnPeople
import live.bookworms.app.library.LocalBookMenu
import live.bookworms.app.library.MyShelves
import live.bookworms.app.library.Pickers
import live.bookworms.app.library.pretendMenu
import live.bookworms.app.search.SearchModel
import live.bookworms.app.shell.LocalPageRoom
import live.bookworms.rules.SharedShelf
import live.bookworms.rules.WhoSees
import org.junit.Before

/** A shelf's own page. */
abstract class OnShelf : OnPeople() {
    protected val mine by lazy { MyShelves(service, yourBooks.books, { yourBooks.refresh() }, copies, ME, notes) }
    private val models = HashMap<String, ShelfPageModel>()
    protected fun model(id: String) = models.getOrPut(id) { ShelfPageModel(service, activity, store, mine, yourBooks.books, merge(yourBooks.savedChanges, mine.savedChanges), { yourBooks.refresh() }, notes, id) }
    private val finder by lazy { SearchModel(service, copies, ME) }
    private val menu = pretendMenu { opened += it }

    /** Gone without a word, or for the reader to try again. */
    protected val broken = BackendError(500, "XX000", "no")
    protected val cut = BackendError(504, "timeout", "")

    @Before fun shares() { service.withShares() }

    protected fun there(id: String = "cozy") = service.shelfPages.first { it.id == id }
    protected fun becomes(id: String = "cozy", change: (SharedShelf) -> SharedShelf) { service.shelfPages = service.shelfPages.map { if (it.id == id) change(it) else it } }

    protected fun open(id: String = "cozy", atReplies: Boolean = false, covers: Boolean = true, library: WhoSees? = WhoSees.FriendsAndClubs) {
        later {
            store.load()
            yourBooks.refresh()
            mine.load()
        }
        shows {
            CompositionLocalProvider(LocalBookMenu provides menu, LocalPageRoom provides PaddingValues(start = 20.dp, end = 20.dp, bottom = 100.dp)) {
                ShelfPage(model(id), activity, mine, library, Pickers(yourBooks, finder, adding, service), store, covers, doors, atReplies, { time }) { opened += "back" }
            }
        }
    }

    protected fun later(work: suspend () -> Unit) { page.runOnIdle { page.activity.lifecycleScope.launch { work() } } }
    protected fun refuses(part: String, error: BackendError = broken) { service.before = { if (it.startsWith(part)) throw error } }

    /** It does what was asked, and the answer to that gets lost. */
    protected fun loses(part: String) { service.after = { if (it.startsWith(part)) throw cut } }
    protected fun asked(part: String) = service.asked.filter { it.startsWith(part) }
    protected fun SemanticsNodeInteraction.press() = performSemanticsAction(SemanticsActions.OnClick)
    protected fun field(name: String) = page.onNode(hasSetTextAction() and hasText(name, substring = true))
    protected fun write(name: String, words: String) = field(name).performTextReplacement(words)
    protected fun shows(what: SemanticsMatcher) = page.onAllNodes(what).fetchSemanticsNodes().isNotEmpty()
}
