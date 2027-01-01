package live.bookworms.app.clubs

import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.runtime.Composable
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.ui.semantics.SemanticsActions
import androidx.compose.ui.test.SemanticsNodeInteraction
import androidx.compose.ui.test.performSemanticsAction
import androidx.compose.ui.unit.dp
import live.bookworms.app.data.BackendError
import live.bookworms.app.data.ME
import live.bookworms.app.shell.LocalPageRoom
import live.bookworms.rules.ClubRole

/** One of Tidewater's own pages, on a phone that is somewhere on UTC. */
abstract class OnTide : OnClubs() {
    protected val club by lazy { ClubModel(service, yourClubs, copies, ME, "tide") }
    protected val broken = BackendError(500, "XX000", "no")

    protected fun inRoom(content: @Composable () -> Unit) = onClubs { CompositionLocalProvider(LocalPageRoom provides PaddingValues(start = 20.dp, end = 20.dp, bottom = 100.dp), content = content) }

    protected fun role(role: ClubRole) {
        service.clubPages += "tide" to service.clubPages.getValue("tide").let { its -> its.copy(role = role, members = its.members.map { if (it.userId == ME) it.copy(role = role) else it }) }
        service.clubs = service.clubs.map { if (it.id == "tide") it.copy(role = role) else it }
    }

    protected fun fails(part: String, error: BackendError) { service.before = { if (it.startsWith(part)) throw error } }
    protected fun asked(part: String) = service.asked.filter { it.startsWith(part) }
    protected fun SemanticsNodeInteraction.press() = performSemanticsAction(SemanticsActions.OnClick)
}
