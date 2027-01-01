package live.bookworms.app.clubs

import androidx.lifecycle.ViewModel
import androidx.lifecycle.viewModelScope
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.flow.update
import kotlinx.coroutines.launch
import kotlinx.coroutines.sync.Mutex
import kotlinx.coroutines.sync.withLock
import live.bookworms.app.data.BackendError
import live.bookworms.app.data.ClubCareBackend
import live.bookworms.app.data.ClubReport
import live.bookworms.app.data.ReportStatus
import live.bookworms.app.library.Notes
import live.bookworms.app.library.Old
import live.bookworms.app.library.Outcome
import live.bookworms.app.library.outlasting
import live.bookworms.app.library.unlessOffline

/** What was reported in a club, null until it's known. [old] when the last try failed. */
data class ReportsHere(val all: List<ClubReport>? = null, val old: Old? = null)

/** What a club's members reported, for who runs it. None of it is kept on the phone. */
class ClubReports(private val backend: ClubCareBackend, val page: ClubModel, private val clubId: String, private val notes: Notes) : ViewModel() {
    private val now = MutableStateFlow(ReportsHere())
    val here: StateFlow<ReportsHere> = now.asStateFlow()

    private val going = MutableStateFlow<Set<String>>(emptySet())

    /** The reports being settled. */
    val settling: StateFlow<Set<String>> = going.asStateFlow()

    /** One question at a time, so an old answer never opens what was settled since. */
    private val turn = Mutex()

    suspend fun load() = viewModelScope.launch {
        page.load()
        ask()
    }.join()

    private suspend fun ask() = turn.withLock {
        // Others are given only what they reported themselves, which would read as all there is.
        if (page.page.value.club?.role?.isAdmin != true) {
            now.value = ReportsHere()
            return@withLock
        }
        now.value = try {
            ReportsHere(backend.clubReports(clubId))
        } catch (e: BackendError) {
            now.value.copy(old = if (e.isOffline) Old.Offline else Old.Failed)
        }
    }

    /** Hides what was said from everybody but who runs the club, and that settles its report. */
    suspend fun hide(report: ClubReport): Outcome = one(report) {
        try {
            if (report.isComment) backend.hideComment(checkNotNull(report.what).id) else backend.hideMessage(checkNotNull(report.what).id)
        } catch (e: BackendError) {
            if (!e.isUnsure) throw e
            load()
            if (find(report)?.what?.hidden != true) throw e
        }
        becomes(report) { it.copy(what = it.what?.copy(hidden = true)) }
        close(report, ReportStatus.Handled)
    }

    /** Settles it, and what was said stays as it is. */
    suspend fun settle(report: ClubReport, status: ReportStatus): Outcome = one(report) { close(report, status) }

    private suspend fun close(report: ClubReport, status: ReportStatus) {
        backend.closeReport(clubId, report.id, status)
        becomes(report) { it.copy(status = status) }
        ask()
    }

    private suspend fun becomes(report: ClubReport, change: (ClubReport) -> ClubReport) = turn.withLock { now.update { here -> here.copy(all = here.all?.map { if (it.id == report.id) change(it) else it }) } }

    private fun find(report: ClubReport) = now.value.all?.find { it.id == report.id }

    private suspend fun one(report: ClubReport, work: suspend () -> Unit): Outcome {
        if (report.id in going.value) return Outcome.Busy
        going.update { it + report.id }
        return viewModelScope.outlasting(notes) {
            try {
                work()
                Outcome.Saved
            } catch (e: BackendError) {
                load()
                // Somebody settled it meanwhile, or the answer got lost. Who may not anymore is told so by the page.
                if (find(report)?.status != ReportStatus.Open) Outcome.Saved else Outcome.Failed("Couldn't save. Try again.".unlessOffline(e))
            } finally {
                going.update { it - report.id }
            }
        }
    }
}
