package live.bookworms.app.clubs

import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.text.input.clearText
import androidx.compose.foundation.text.input.rememberTextFieldState
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Modifier
import androidx.compose.ui.unit.dp
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import live.bookworms.app.R
import live.bookworms.app.data.BackendError
import live.bookworms.app.design.AppSheet
import live.bookworms.app.design.FormPart
import live.bookworms.app.design.GlassPanel
import live.bookworms.app.design.Hint
import live.bookworms.app.design.Leaving
import live.bookworms.app.design.Lines
import live.bookworms.app.design.PillButton
import live.bookworms.app.design.Problem
import live.bookworms.app.design.SmallPill
import live.bookworms.app.design.Theme
import live.bookworms.app.design.TitledCard
import live.bookworms.app.design.keptAsText
import live.bookworms.app.design.rememberSaving
import live.bookworms.app.friends.found
import live.bookworms.app.library.FinderField
import live.bookworms.app.library.FinderSays
import live.bookworms.app.library.FoundRow
import live.bookworms.app.library.Outcome
import live.bookworms.app.library.Pickers
import live.bookworms.app.library.key
import live.bookworms.app.library.to
import live.bookworms.app.library.unlessOffline
import live.bookworms.app.search.GoogleCredit
import live.bookworms.app.search.Looking
import live.bookworms.app.search.authors
import live.bookworms.app.search.facts
import live.bookworms.app.usage.CountEmpty
import live.bookworms.app.usage.CountSheet
import live.bookworms.rules.ClubPastBooks
import live.bookworms.rules.FoundBook
import live.bookworms.rules.Screen
import live.bookworms.rules.SearchKind
import live.bookworms.rules.SearchMatch
import live.bookworms.rules.SpaceBook

/**
 * What the club read before it came here, or outside it, for who looks after it (PastBooksSheet on
 * the iPhone): finds one and picks it, as often as the club has books to remember. Each waits with
 * when the club read it, and one button adds them all. What several members have read comes first.
 */
@Composable
internal fun PastBooksSheet(clubId: String, model: ClubModel, reads: ClubReads, pickers: Pickers, today: String, close: () -> Unit) {
    CountSheet(Screen.FindABook)
    val known by model.page.collectAsStateWithLifecycle()
    val club = known.club
    var picked by rememberSaveable(stateSaver = keptAsText<List<PastPick>>()) { mutableStateOf(emptyList()) }
    var wrong by rememberSaveable { mutableStateOf<String?>(null) }
    var full by rememberSaveable { mutableStateOf(false) }
    val saving = rememberSaving("past books of $clubId")
    LaunchedEffect(saving.answer) { (saving.answer as? Outcome.Failed)?.let { wrong = it.words } }
    val text = rememberTextFieldState()
    val typed = text.text.trim().toString()
    val scroll = rememberScrollState()

    fun pick(book: FoundBook) {
        wrong = null
        if (picked.size >= ClubPastBooks.AT_ONCE) {
            full = true
            return
        }
        picked += PastPick(book)
        // Ready for the next one.
        text.clearText()
    }
    fun leaveOut(pick: PastPick) {
        wrong = null
        picked -= pick
    }
    AppSheet(
        "Add past books",
        close = {
            saving.left(reads.notes::show)
            close()
        },
        unsaved = picked.isNotEmpty() && !saving.busy, done = saving.done(picked.isNotEmpty()), scroll = scroll, full = true,
        leaving = Leaving("Leave without adding ${if (picked.size == 1) "this book" else "these books"}?", "Leave", "Keep picking"),
    ) {
        Hint("Books the club read before Book Worms, or outside it. They go on the club's shelf, and nobody gets an alert.")
        FinderField(text, "Title, author or ISBN", "Search for a book the club read", pickers.finder, scroll, begins = false)
        /** What can be done about one of them, or where it is already. */
        val end = @Composable { book: FoundBook ->
            val there = club?.place(book)
            val mine = picked.find { it.book.isSame(book) }
            when {
                there != null -> Text(there, color = Theme.colors.inkMuted, style = Theme.footnote)
                mine != null -> SmallPill("Picked", { leaveOut(mine) }, icon = R.drawable.check, says = "Leave out ${book.title}", enabled = !saving.busy, strong = true)
                else -> SmallPill("Pick", { pick(book) }, says = "Pick ${book.title}", enabled = !saving.busy)
            }
        }
        val searching = typed.length >= SearchMatch.MIN_QUERY
        if (searching) Found(typed, pickers, end)
        if (picked.isNotEmpty()) TitledCard("On their way to the shelf") {
            Hint("Say when the club read each one, if you remember.")
            Lines(picked, { it.book.key }) { pick ->
                Column(Modifier.padding(bottom = 12.dp), verticalArrangement = Arrangement.spacedBy(4.dp)) {
                    FoundRow(pick.book.title, pick.book.authors, pick.book.coverUrl, listOf(pick.book.authors.joinToString()), null) {
                        SmallPill("Leave out", { leaveOut(pick) }, says = "Leave out ${pick.book.title}", enabled = !saving.busy)
                    }
                    ReadWhenPick(pick.book.title, pick.read, today, enabled = !saving.busy) { read ->
                        picked = picked.map { if (it == pick) it.copy(read = read) else it }
                    }
                }
            }
            FormPart(wrong = wrong) {
                PillButton(ClubPastBooks.add(picked.size), {
                    wrong = null
                    val adding = picked
                    saving.run {
                        try {
                            reads.addPast(adding.map { it.book.run { SpaceBook(pickers.adding.inCatalog(this), title, authors, coverUrl) } to it.read })
                        } catch (e: BackendError) {
                            Outcome.Failed(ClubReads.NOT_ADDED.unlessOffline(e))
                        }
                    }
                }, Modifier.fillMaxWidth(), working = saving.busy)
            }
        }
        val ideas = remember(club, known.room) { ClubPastBooks.ideas(known.room?.shared.orEmpty(), club?.run { finished + listOfNotNull(current) }.orEmpty().map { it.book }) }
            .map { it to it.book.found }.filter { (_, book) -> picked.none { it.book.isSame(book) } }
        if (!searching && ideas.isNotEmpty()) TitledCard("Several of you have read these. Was it as a club?") {
            Lines(ideas, { (idea) -> idea.book.id }) { (idea, book) -> FoundRow(book.title, book.authors, book.coverUrl, listOf(book.authors.joinToString(), ClubPastBooks.readBy(idea.readers.size)), null) { end(book) } }
        }
    }
    if (full) Problem("That's ${ClubPastBooks.AT_ONCE} books. Add these first, then pick more.") { full = false }
}

/** What the catalogs have for what's [typed], also what's in your own library. */
@Composable
private fun Found(typed: String, pickers: Pickers, end: @Composable (FoundBook) -> Unit) {
    val found by pickers.finder.found.collectAsStateWithLifecycle()
    val now = found.to(typed)
    CountEmpty(SearchKind.Book, now.booksAre == Looking.Done && now.books.isEmpty())
    if (now.books.isNotEmpty()) GlassPanel(Modifier.fillMaxWidth()) {
        Column(verticalArrangement = Arrangement.spacedBy(12.dp)) {
            Lines(now.books, { it.key }) { book -> FoundRow(book.title, book.authors, book.coverUrl, book.facts, null) { end(book) } }
            GoogleCredit(now.books)
        }
    }
    FinderSays(now, now.books.isNotEmpty(), now.books.isNotEmpty())
}
