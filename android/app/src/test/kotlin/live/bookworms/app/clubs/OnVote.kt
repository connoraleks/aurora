package live.bookworms.app.clubs

import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import live.bookworms.app.data.ME
import live.bookworms.app.share.PictureFiles
import live.bookworms.app.share.PictureStudio
import org.robolectric.RuntimeEnvironment
import live.bookworms.app.data.RoundDetail
import live.bookworms.app.library.Adding
import live.bookworms.app.library.BookActions
import live.bookworms.app.library.Pickers
import live.bookworms.app.search.SearchModel
import live.bookworms.rules.VoteStatus

/** Tidewater's page to pick its next book. */
abstract class OnVote : OnTide() {
    protected val model by lazy { VoteModel(service, club, store, copies, "tide", ME, notes) }
    protected val reads by lazy { ClubReads(service, yourClubs, club, "tide", notes) { "2026-12-31" } }
    private val finder by lazy { SearchModel(service, copies, ME) }
    private val adding by lazy { Adding(service, yourBooks, BookActions(service, yourBooks, notes)) }

    protected val studio by lazy { PictureStudio(service, PictureFiles(RuntimeEnvironment.getApplication()), copies, ME) }

    /** False once you've gone somewhere else. */
    protected var onIt by mutableStateOf(true)
    protected val showing by lazy { ShowingModel(service, club, "tide") }

    /** What else is different about the open round. */
    protected var more: (RoundDetail) -> RoundDetail = { it }

    protected fun open(status: VoteStatus, ballot: List<String> = emptyList()) {
        service.withVote(status, ballot)
        change { more(it) }
        open()
    }

    protected fun open() {
        later { yourClubs.load() }
        inRoom { if (onIt) VotePage(model, club, showing, reads, yourBooks, studio, ME, clubDoors, Pickers(yourBooks, finder, adding, service), { time }) { opened += "back" } }
        appears("Pick the next book")
    }

    protected fun there() = service.votes.getValue("tide").find { it.round.status != VoteStatus.Closed }

    /** Somebody else changes the open round. */
    protected fun change(change: (RoundDetail) -> RoundDetail?) { service.votes += "tide" to service.votes.getValue("tide").mapNotNull { if (it.round.status != VoteStatus.Closed) change(it) else it } }
}
