package live.bookworms.app.clubs

import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Modifier
import androidx.compose.ui.unit.dp
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import live.bookworms.app.data.BackendError
import live.bookworms.app.data.Club
import live.bookworms.app.data.ClubBook
import live.bookworms.app.design.FormPart
import live.bookworms.app.design.Hint
import live.bookworms.app.design.PillButton
import live.bookworms.app.design.Question
import live.bookworms.app.design.Segments
import live.bookworms.app.design.rememberSaving
import live.bookworms.app.library.Adding
import live.bookworms.app.library.Outcome
import live.bookworms.app.library.PickBookSheet
import live.bookworms.app.library.Pickers
import live.bookworms.app.library.idOf
import live.bookworms.app.library.unlessOffline
import live.bookworms.app.search.Picked
import live.bookworms.app.search.PickedBook
import live.bookworms.rules.SpaceBook
import live.bookworms.rules.TopBooks

/**
 * The club's book, for who looks after it: what it reads [now], or up next. Another book ends what
 * the club reads, so that's asked, unless it was agreed to before this opened, and then only for that book.
 * A found one goes in the catalog once it's chosen.
 */
@Composable
internal fun ChooseClubBookSheet(clubId: String, now: Boolean, model: ClubModel, reads: ClubReads, pickers: Pickers, close: () -> Unit) {
    val club = model.page.collectAsStateWithLifecycle().value.club
    val ids by pickers.adding.known.collectAsStateWithLifecycle()
    var reading by rememberSaveable { mutableStateOf(now) }
    /** The club's id of the book that may be replaced. */
    var agreed by rememberSaveable { mutableStateOf(club?.current?.id?.takeIf { now }) }
    var asking by rememberSaveable { mutableStateOf(false) }
    var wrong by rememberSaveable { mutableStateOf<String?>(null) }
    val saving = rememberSaving("book for $clubId")
    LaunchedEffect(saving.answer) { (saving.answer as? Outcome.Failed)?.let { wrong = it.words } }
    PickBookSheet("Choose the club's book", "Search for the club's book", pickers, saving, reads.notes::show, close) { picked ->
        LaunchedEffect(picked) { if (!saving.busy) wrong = null }
        val there = club?.find(picked, ids)
        val current = club?.current
        val isCurrent = there != null && there.id == current?.id
        val waits = there != null && !isCurrent && club.upNext.any { it.id == there.id }
        fun choose() {
            wrong = null
            val (isNow, over) = reading to agreed
            saving.run {
                try {
                    reads.choose(there?.book ?: pickers.adding.inClub(picked), isNow, over)
                } catch (e: BackendError) {
                    Outcome.Failed("Couldn't save that book. Try again.".unlessOffline(e))
                }
            }
        }
        PickedBook(picked)
        if (isCurrent) return@PickBookSheet Hint("The club is reading this.")
        FormPart(wrong = wrong) {
            Segments("Where it goes", listOf(true, false), reading, { if (it) "Reading now" else "Up next" }, enabled = !saving.busy) {
                reading = it
                wrong = null
            }
            Column(verticalArrangement = Arrangement.spacedBy(4.dp)) {
                if (there != null && !waits) Hint("The club has read this.")
                if (reading) Hint("This becomes the club's current read${current?.let { ", and ${it.book.title} moves to finished books" }.orEmpty()}.")
                else if (waits) Hint("Already up next.")
            }
        }
        PillButton("Choose for the club", { if (reading && current != null && current.id != agreed) asking = true else choose() }, Modifier.fillMaxWidth(), enabled = reading || !waits, working = saving.busy)
        if (asking && current != null) Question(
            "Replace ${current.book.title}?", "Replace it", {
                agreed = current.id
                choose()
            }, "${current.book.title} moves to the club's finished books.",
            other = "Add to Up next instead" to {
                reading = false
                choose()
            }, danger = false,
        ) { asking = false }
    }
}

/** The one of the club's books that was [picked]. What a catalog found may not have an id yet. */
private fun Club.find(picked: Picked, ids: Map<String, String>): ClubBook? = (books + finished).let { all ->
    when (picked) {
        is Picked.Book -> ids.idOf(picked.book).let { id -> all.find { it.book.id == id } ?: if (id == null) all.find { TopBooks.same(it.book, picked.book.title, picked.book.authors) } else null }
        is Picked.Issue -> ids.idOf(picked.issue)?.let { id -> all.find { it.book.id == id } }
    }
}

/** What was [picked] as a book of a club's. One the catalog doesn't have goes in. */
internal suspend fun Adding.inClub(picked: Picked): SpaceBook = when (picked) {
    is Picked.Book -> picked.book.run { SpaceBook(inCatalog(this), title, authors, coverUrl) }
    is Picked.Issue -> picked.issue.run { SpaceBook(inCatalog(this), title, authors, coverUrl) }
}
