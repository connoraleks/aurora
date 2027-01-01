package live.bookworms.app.clubs

import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.ui.semantics.SemanticsActions
import androidx.compose.ui.test.SemanticsNodeInteraction
import androidx.compose.ui.test.performSemanticsAction
import androidx.compose.ui.unit.dp
import live.bookworms.app.data.BackendError
import live.bookworms.app.data.ME
import live.bookworms.app.data.ShelfRow
import live.bookworms.app.data.Talk
import live.bookworms.app.library.BookActions
import live.bookworms.app.share.PictureFiles
import live.bookworms.app.share.PictureStudio
import live.bookworms.app.shell.LocalPageRoom
import live.bookworms.rules.ClubRole
import live.bookworms.rules.Comment
import org.junit.Assert.assertTrue
import org.robolectric.RuntimeEnvironment

/** What Tidewater says about The Salt Road, which you're 41 percent into. */
abstract class OnDiscussion : OnClubs() {
    protected val club by lazy { ClubModel(service, yourClubs, copies, ME, "tide") }
    protected val model by lazy { DiscussionModel(service, club, yourClubs, yourBooks, store, "tide", "cb-salt", ME, notes) }
    private val studio by lazy { PictureStudio(service, PictureFiles(RuntimeEnvironment.getApplication()), copies, ME) }
    private val actions by lazy { BookActions(service, yourBooks, notes) }

    init {
        service.withTalk()
    }

    protected fun talk(change: (Talk) -> Talk) {
        service.talks = service.talks.mapValues { (_, talk) -> change(talk) }
    }

    protected fun saying(id: String, change: (Comment) -> Comment) = talk { talk -> talk.copy(comments = talk.comments.map { if (it.id == id) change(it) else it }) }

    protected fun role(role: ClubRole) {
        service.clubPages += "tide" to service.clubPages.getValue("tide").copy(role = role)
        service.clubs = service.clubs.map { if (it.id == "tide") it.copy(role = role) else it }
    }

    protected fun show(covers: Boolean = true) = onClubs {
        CompositionLocalProvider(LocalPageRoom provides PaddingValues(bottom = 100.dp)) {
            DiscussionPage(model, club, yourBooks, studio, ME, covers, clubDoors, { opened += "author $it" }, actions::setSpoilerShield) { opened += "back" }
        }
    }

    protected val broken = BackendError(500, "XX000", "no")
    protected val first = "That first line!"

    protected fun fails(part: String, error: BackendError) {
        service.before = { if (it.startsWith(part)) throw error }
    }

    protected fun there(words: String) {
        to(words)
        assertTrue(words, page.onNode(says(words)).fetchSemanticsNode().size.height > 0)
    }

    protected fun reads(change: (ShelfRow) -> ShelfRow) {
        service.books = service.books.map { if (it.bookId == ROAD.id) change(it) else it }
    }

    protected fun SemanticsNodeInteraction.press() = performSemanticsAction(SemanticsActions.OnClick)
    protected fun asked(part: String) = service.asked.filter { it.startsWith(part) }

    /** From a comment's own menu. */
    protected fun more(of: String, choice: String) {
        to("More for $of").press()
        pick(choice)
    }
}
