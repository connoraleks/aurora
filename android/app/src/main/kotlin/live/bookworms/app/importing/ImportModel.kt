package live.bookworms.app.importing

import androidx.compose.foundation.layout.size
import androidx.lifecycle.ViewModel
import androidx.lifecycle.viewModelScope
import kotlinx.coroutines.delay
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.flow.update
import kotlinx.coroutines.launch
import kotlinx.serialization.json.JsonObject
import live.bookworms.app.data.Backend
import live.bookworms.app.data.BackendError
import live.bookworms.app.data.ImportCount
import live.bookworms.app.data.ImportSource
import live.bookworms.app.data.Imports
import live.bookworms.app.data.ReadExport
import live.bookworms.app.library.Notes
import live.bookworms.app.library.ShelfModel

/** How far an import has come. */
sealed interface ImportStage {
    data object Pick : ImportStage
    data object Reading : ImportStage
    data class Ready(val export: ReadExport, val fileName: String) : ImportStage
    data class Running(val done: Int, val total: Int, val count: ImportCount) : ImportStage

    /** The connection went. What's in stays in, and the rest can follow. */
    data class Stopped(val done: Int, val total: Int, val count: ImportCount) : ImportStage
    data class Done(val count: ImportCount) : ImportStage
}

data class ImportNow(
    val stage: ImportStage = ImportStage.Pick,
    /** Whose steps are showing. Any file is taken, whichever that is. */
    val from: ImportSource = ImportSource.Goodreads,
    val wantToRead: Boolean = true,
    val reviews: Boolean = true,
    val overview: Imports = Imports(),
    /** The match that's being settled, and the import that's being taken back. */
    val checking: String? = null,
    val undoing: String? = null,
    /** What didn't work, until you've [ImportModel.heard]. */
    val wrong: String? = null,
)

/**
 * Brings a reading history in from the file another app gives. The website reads and matches it;
 * the books go a few at a time. It lives as long as you're signed in, so it goes on while you look
 * at something else in the app.
 */
class ImportModel(private val backend: Backend, private val shelf: ShelfModel, private val notes: Notes, private val pause: Long = 2_000) : ViewModel() {
    private val now = MutableStateFlow(ImportNow())
    val state: StateFlow<ImportNow> = now.asStateFlow()

    /** What's on its way: its rows, and what the website calls it. */
    private class Run(val id: String, val rows: List<JsonObject>, val wantToRead: Boolean, val reviews: Boolean)

    private var run: Run? = null
    private var watching = false

    /** Your earlier imports, and the matches to check. */
    suspend fun look() {
        try {
            val overview = backend.imports()
            now.update { it.copy(overview = overview) }
        } catch (_: BackendError) {
            // They're beside the point of the page.
        }
    }

    /** Whether its page is on the screen. */
    fun watched(on: Boolean) {
        watching = on
    }

    fun heard() = now.update { it.copy(wrong = null) }
    fun from(source: ImportSource) = now.update { it.copy(from = source) }
    fun wantToRead(on: Boolean) = now.update { it.copy(wantToRead = on) }
    fun reviews(on: Boolean) = now.update { it.copy(reviews = on) }

    /** Another file. */
    fun again() = now.update { if (it.stage is ImportStage.Running) it else it.copy(stage = ImportStage.Pick) }

    /** [open] gives what's in the file, or null when the phone can't. */
    fun read(name: String, open: suspend () -> ByteArray?) {
        if (now.value.stage is ImportStage.Reading || now.value.stage is ImportStage.Running) return
        now.update { it.copy(stage = ImportStage.Reading, wrong = null) }
        viewModelScope.launch {
            val file = open()
            val wrong = when {
                file == null -> UNREADABLE
                file.size > MOST -> TOO_BIG
                else -> try {
                    val export = backend.readExport(name, file)
                    now.update { it.copy(stage = ImportStage.Ready(export, name), from = export.source, wantToRead = true, reviews = true) }
                    null
                } catch (e: BackendError) {
                    why(e, UNREADABLE)
                }
            }
            if (wrong != null) now.update { it.copy(stage = ImportStage.Pick, wrong = wrong) }
        }
    }

    fun start() {
        val ready = now.value.stage as? ImportStage.Ready ?: return
        val (wantToRead, reviews) = now.value.wantToRead to now.value.reviews
        val rows = ready.export.sent(wantToRead)
        if (rows.isEmpty()) return
        now.update { it.copy(stage = ImportStage.Running(0, rows.size, ImportCount()), wrong = null) }
        viewModelScope.launch {
            val id = try {
                backend.startImport(ready.export.source, ready.fileName, rows.size)
            } catch (e: BackendError) {
                now.update { it.copy(stage = ready, wrong = why(e, "Couldn't start the import. Try again.")) }
                return@launch
            }
            run = Run(id, rows, wantToRead, reviews)
            work(0, ImportCount())
        }
    }

    /** The rest of one that stopped. */
    fun goOn() {
        val at = now.value.stage as? ImportStage.Stopped ?: return
        now.update { it.copy(stage = ImportStage.Running(at.done, at.total, at.count)) }
        viewModelScope.launch { work(at.done, at.count) }
    }

    /** No more of one that stopped. */
    fun end() {
        val at = now.value.stage as? ImportStage.Stopped ?: return
        now.update { it.copy(stage = ImportStage.Running(at.done, at.total, at.count)) }
        viewModelScope.launch { finish(at.count) }
    }

    private suspend fun work(from: Int, before: ImportCount) {
        val run = run ?: return
        var done = from
        var count = before
        while (done < run.rows.size) {
            val batch = run.rows.subList(done, minOf(done + BATCH, run.rows.size))
            val added = try {
                send(run, batch)
            } catch (e: BackendError) {
                // Without a connection every one after it would fail too.
                if (e.isOffline) {
                    now.update { it.copy(stage = ImportStage.Stopped(done, run.rows.size, count)) }
                    if (!watching) notes.show("The import stopped at $done of ${run.rows.size}. Check your connection.")
                    shelf.refresh()
                    return
                }
                ImportCount(failed = batch.size)
            }
            done += batch.size
            count += added
            now.update { it.copy(stage = ImportStage.Running(done, run.rows.size, count)) }
        }
        finish(count)
    }

    /** Twice, because a connection can drop for a moment. A book that's in already isn't added again. */
    private suspend fun send(run: Run, batch: List<JsonObject>): ImportCount = try {
        backend.importRows(run.id, batch, run.wantToRead, run.reviews)
    } catch (_: BackendError) {
        delay(pause)
        backend.importRows(run.id, batch, run.wantToRead, run.reviews)
    }

    private suspend fun finish(count: ImportCount) {
        try {
            run?.let { backend.finishImport(it.id) }
        } catch (_: BackendError) {
            // The books are in. This only closes the list.
        }
        run = null
        look()
        shelf.refresh()
        now.update { it.copy(stage = ImportStage.Done(count)) }
        if (!watching) notes.show("Import finished. ${ImportWords.added(count)}")
        try {
            if (backend.refreshCovers() > 0) shelf.refresh()
        } catch (_: BackendError) {
            // The covers come another time.
        }
    }

    /** Whether an imported book is the one it was taken for. If not, it gets the details from your file. */
    fun resolve(id: String, keep: Boolean) {
        if (now.value.checking != null) return
        now.update { it.copy(checking = id, wrong = null) }
        viewModelScope.launch {
            try {
                backend.resolveCheck(id, keep)
                now.update { now -> now.copy(overview = now.overview.copy(checks = now.overview.checks.filter { it.id != id })) }
                if (!keep) shelf.refresh()
            } catch (e: BackendError) {
                if (e.isUnsure) look()
                if (now.value.overview.checks.any { it.id == id }) now.update { it.copy(wrong = why(e, "That didn't save. Try again.")) }
            }
            now.update { it.copy(checking = null) }
        }
    }

    fun undo(id: String) {
        if (now.value.undoing != null) return
        now.update { it.copy(undoing = id, wrong = null) }
        viewModelScope.launch {
            var failed: BackendError? = null
            try {
                backend.undoImport(id)
            } catch (e: BackendError) {
                failed = e
            }
            look()
            shelf.refresh()
            val back = now.value.overview.imports.any { it.id == id && it.undoneAt != null }
            now.update { it.copy(undoing = null, wrong = failed?.takeIf { !back }?.let { e -> why(e, "Couldn't undo that import. Try again.") }) }
        }
    }

    private fun why(error: BackendError, else_: String) = error.forReader ?: if (error.isOffline) OFFLINE else else_

    companion object {
        /** Matched and saved well inside the time a request has. */
        private const val BATCH = 20

        /** The website takes no more from a phone (imports/parse/route.ts). */
        const val MOST = 4_000_000
        private const val TOO_BIG = "That file is too big to import from the phone. Import it on bookworms.live instead."
        private const val UNREADABLE = "Couldn't read that file. Choose the file Goodreads, StoryGraph, Hardcover or Amazon gave you."
        private const val OFFLINE = "Couldn't reach Book Worms. Check your connection and try again."
    }
}
