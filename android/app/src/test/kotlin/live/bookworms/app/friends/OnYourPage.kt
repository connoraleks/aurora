package live.bookworms.app.friends

import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import androidx.compose.ui.semantics.SemanticsActions
import androidx.compose.ui.semantics.SemanticsProperties
import androidx.compose.ui.test.SemanticsMatcher
import androidx.compose.ui.test.hasClickAction
import androidx.compose.ui.test.hasSetTextAction
import androidx.compose.ui.test.hasText
import androidx.compose.ui.test.isToggleable
import androidx.compose.ui.test.performClick
import androidx.compose.ui.test.performSemanticsAction
import androidx.compose.ui.test.performTextReplacement
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.launch
import live.bookworms.app.data.ME
import live.bookworms.app.design.AppThemeStore
import live.bookworms.app.library.MyShelves
import live.bookworms.app.library.ShelfLooks
import live.bookworms.app.library.ShelfModel
import live.bookworms.app.search.SearchModel
import live.bookworms.app.settings.MyPicture
import live.bookworms.app.theme.ThemeModel

/** Customize your page, with its steps opening over it. */
abstract class OnYourPage : OnPeople() {
    protected val shelf by lazy { ShelfModel(service, copies, ME) }
    private val mine by lazy { MyShelves(service, shelf.books, { shelf.refresh() }, copies, ME, notes) }
    protected val picture by lazy { MyPicture(service, { byteArrayOf(1) }, { byteArrayOf(2) }) { _, _ -> } }
    protected val your by lazy { YourPage(service, notes, picture) { time } }
    protected val parts by lazy { PageParts(your, ThemeModel(service, AppThemeStore(service, copies), ME, notes), ShelfLooks(service, copies, ME, notes), shelf, mine, SearchModel(service, copies, ME), service::addToCatalog, notes) { time } }

    /** The step that's open. */
    protected var step by mutableStateOf<PageStep?>(null)
    protected var backs = 0

    protected fun customize() {
        shows {
            CustomizePage(parts, { step = it }) { backs++ }
            step?.let { PageSteps(it, parts) { step = null } }
        }
        load()
    }

    /** What the app has already when you get here. */
    private fun load() = CoroutineScope(Dispatchers.Main).launch {
        shelf.refresh()
        mine.load()
        parts.looks.load()
    }

    /** One step by itself, once it has [first]. */
    protected fun open(step: PageStep, first: String) {
        this.step = step
        shows { this.step?.let { PageSteps(it, parts) { this.step = null } } }
        load()
        appears(first)
    }

    protected fun line(name: String) = page.onNode(hasClickAction() and hasText(name))
    protected fun field(name: String) = page.onNode(hasSetTextAction() and hasText(name))
    protected fun write(name: String, words: String) = field(name).performTextReplacement(words)
    protected fun toggle(name: String) = page.onNode(isToggleable() and says(name))
    protected fun tap(name: String) = button(name).performSemanticsAction(SemanticsActions.OnClick)

    /** The rows that can be moved, top to bottom. */
    protected fun moves() = page.onAllNodes(SemanticsMatcher.keyIsDefined(SemanticsActions.CustomActions)).fetchSemanticsNodes().sortedBy { it.boundsInRoot.top }
        .map { it.config[SemanticsProperties.Text].joinToString(" ") { words -> words.text } }

    protected val sent get() = service.asked.filter { it.startsWith("save") || it.startsWith("addToCatalog") }

    /** Saves, and the sheet goes. */
    protected fun save(): List<String> {
        button("Save").performClick()
        until { step == null }
        return sent
    }
}
