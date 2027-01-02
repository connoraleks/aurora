package live.bookworms.app.clubs

import androidx.compose.runtime.Composable
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.SemanticsActions
import androidx.compose.ui.semantics.SemanticsProperties
import androidx.compose.ui.test.SemanticsMatcher
import androidx.compose.ui.test.hasText
import androidx.compose.ui.test.performSemanticsAction
import androidx.lifecycle.lifecycleScope
import kotlinx.coroutines.launch
import live.bookworms.app.friends.OnPeople
import live.bookworms.app.library.LocalBookMenu
import live.bookworms.app.library.Outcome
import live.bookworms.app.library.pretendMenu
import live.bookworms.app.library.row
import live.bookworms.rules.ClubTab

/** A page about clubs, with the made-up ones. You're in The Salt Road at 41 percent, says your library too. */
abstract class OnClubs : OnPeople() {
    init {
        service.withClubs()
        service.books = listOf(row("The Salt Road", "reading", 41.0, "Ines Duarte", id = "salt").let { it.copy(book = it.book.copy(id = ROAD.id)) })
    }

    /** What didn't work is said among what was [opened]. */
    private val menu = pretendMenu({ change -> page.activity.lifecycleScope.launch { (change() as? Outcome.Failed)?.let { opened += it.words } } }) { opened += it }

    protected fun onClubs(content: @Composable () -> Unit) = shows { CompositionLocalProvider(LocalBookMenu provides menu, content = content) }

    protected fun tab(tab: ClubTab) = page.onNode(SemanticsMatcher.expectValue(SemanticsProperties.Role, Role.Tab) and hasText(tab.label))

    /** To another tab of a club's page. */
    protected fun turnTo(tab: ClubTab) {
        tab(tab).performSemanticsAction(SemanticsActions.OnClick)
        page.waitForIdle()
    }

    protected fun later(work: suspend () -> Unit) = page.runOnIdle { page.activity.lifecycleScope.launch { work() } }
}
