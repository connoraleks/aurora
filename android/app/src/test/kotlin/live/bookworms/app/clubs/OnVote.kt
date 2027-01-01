package live.bookworms.app.clubs

import live.bookworms.app.data.ME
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

    /** What else is different about the open round. */
    protected var more: (RoundDetail) -> RoundDetail = { it }

    protected fun open(status: VoteStatus, ballot: List<String> = emptyList()) {
        service.withVote(status, ballot)
        change { more(it) }
        open()
    }

    protected fun open() {
        later { yourClubs.load() }
        inRoom { VotePage(model, club, reads, yourBooks, ME, clubDoors, Pickers(yourBooks, finder, adding, service), { time }) { opened += "back" } }
        appears("Pick the next book")
    }

    protected fun there() = service.votes.getValue("tide").find { it.round.status != VoteStatus.Closed }

    /** Somebody else changes the open round. */
    protected fun change(change: (RoundDetail) -> RoundDetail?) { service.votes += "tide" to service.votes.getValue("tide").mapNotNull { if (it.round.status != VoteStatus.Closed) change(it) else it } }
}
