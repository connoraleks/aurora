package live.bookworms.app.clubs

import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.runtime.Composable
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.ui.semantics.SemanticsActions
import androidx.compose.ui.test.SemanticsNodeInteraction
import androidx.compose.ui.test.hasClickAction
import androidx.compose.ui.test.hasText
import androidx.compose.ui.test.performSemanticsAction
import androidx.compose.ui.unit.dp
import live.bookworms.app.data.BackendError
import live.bookworms.app.data.ME
import live.bookworms.app.data.Meeting
import live.bookworms.app.shell.LocalPageRoom
import live.bookworms.rules.ClubRole
import live.bookworms.rules.Coming

/** When Tidewater meets, and the phone is somewhere on UTC. */
abstract class OnMeetings : OnClubs() {
    protected val club by lazy { ClubModel(service, yourClubs, copies, ME, "tide") }
    protected val model by lazy { MeetingsModel(service, club, yourClubs, store, "tide", ME, notes) { time } }
    protected val broken = BackendError(500, "XX000", "no")

    init {
        service.withMeetings()
    }

    protected fun all() = inRoom { MeetingsPage(model, club, ME, clubDoors) { opened += "back" } }
    protected fun one(id: String = "m-1") = inRoom { MeetingPage(model, club, id, ME, clubDoors) { opened += "back" } }
    private fun inRoom(content: @Composable () -> Unit) = onClubs { CompositionLocalProvider(LocalPageRoom provides PaddingValues(start = 20.dp, end = 20.dp, bottom = 100.dp), content = content) }

    protected fun role(role: ClubRole) {
        service.clubPages += "tide" to service.clubPages.getValue("tide").copy(role = role)
        service.clubs = service.clubs.map { if (it.id == "tide") it.copy(role = role) else it }
    }

    protected fun meeting(id: String = "m-1", change: (Meeting) -> Meeting) {
        service.meetings = service.meetings.map { if (it.id == id) change(it) else it }
    }

    protected fun yours(id: String = "m-1"): Coming? = service.meetings.first { it.id == id }.answerOf(ME)
    protected fun fails(part: String, error: BackendError) { service.before = { if (it.startsWith(part)) throw error } }
    protected fun asked(part: String) = service.asked.filter { it.startsWith(part) }
    protected fun SemanticsNodeInteraction.press() = performSemanticsAction(SemanticsActions.OnClick)
    protected fun row(title: String) = page.onNode(hasText(title) and hasClickAction())

    /** As it's written, where a line doesn't break within a day or a time. */
    protected fun day(words: String) = words.split(", ").joinToString(", ") { it.replace(' ', '\u00A0') }
}
