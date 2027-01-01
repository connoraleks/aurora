package live.bookworms.app.clubs

import androidx.compose.ui.test.hasClickAction
import androidx.compose.ui.test.hasText
import live.bookworms.app.data.ME
import live.bookworms.app.data.Meeting
import live.bookworms.rules.Coming

/** When Tidewater meets. */
abstract class OnMeetings : OnTide() {
    protected val model by lazy { MeetingsModel(service, club, yourClubs, store, "tide", ME, notes) { time } }

    init {
        service.withMeetings()
    }

    protected fun all() = inRoom { MeetingsPage(model, club, ME, clubDoors) { opened += "back" } }
    protected fun one(id: String = "m-1") = inRoom { MeetingPage(model, club, id, ME, clubDoors) { opened += "back" } }

    protected fun meeting(id: String = "m-1", change: (Meeting) -> Meeting) {
        service.meetings = service.meetings.map { if (it.id == id) change(it) else it }
    }

    protected fun yours(id: String = "m-1"): Coming? = service.meetings.first { it.id == id }.answerOf(ME)
    protected fun row(title: String) = page.onNode(hasText(title) and hasClickAction())

    /** As it's written, where a line doesn't break within a day or a time. */
    protected fun day(words: String) = words.split(", ").joinToString(", ") { it.replace(' ', '\u00A0') }
}
