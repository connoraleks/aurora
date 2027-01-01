package live.bookworms.app.friends

import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.selection.selectableGroup
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Modifier
import androidx.compose.ui.semantics.LiveRegionMode
import androidx.compose.ui.semantics.liveRegion
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.unit.dp
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import live.bookworms.app.book.Heading
import live.bookworms.app.data.ShelfRow
import live.bookworms.app.design.AppSheet
import live.bookworms.app.design.FormPart
import live.bookworms.app.design.GlassPanel
import live.bookworms.app.design.Hint
import live.bookworms.app.design.PickField
import live.bookworms.app.design.PillButton
import live.bookworms.app.design.RadioRow
import live.bookworms.app.design.RowDivider
import live.bookworms.app.design.Segments
import live.bookworms.app.design.Theme
import live.bookworms.app.design.Waiting
import live.bookworms.app.design.rememberSaving
import live.bookworms.app.library.Old
import live.bookworms.app.library.Outcome
import live.bookworms.app.library.ShelfModel
import live.bookworms.app.library.ShelfState
import live.bookworms.app.library.WhenSlow
import live.bookworms.app.library.reading
import live.bookworms.app.library.upNext
import live.bookworms.rules.DuelMetric
import live.bookworms.rules.Duels

/** Asks a friend to a duel (ChallengeSheet on the iPhone), [first] when you came from their page: what decides it, and how long it takes or through which book. */
@Composable
internal fun ChallengeSheet(league: LeagueStore, store: FriendStore, shelf: ShelfModel, first: String?, close: () -> Unit) {
    val lists by store.lists.collectAsStateWithLifecycle()
    val trouble by store.trouble.collectAsStateWithLifecycle()
    val rows by shelf.books.collectAsStateWithLifecycle()
    val state by shelf.state.collectAsStateWithLifecycle()
    LaunchedEffect(store) { store.load() }
    LaunchedEffect(shelf) { shelf.load() }
    val friends = lists?.friends
    val books = rows?.let { all -> (all.reading() + all.upNext()).distinctBy { it.bookId } }
    // Somebody is picked from the start, and stays picked when the lists come in another order.
    var who by rememberSaveable { mutableStateOf(first) }
    LaunchedEffect(friends) { if (who == null) who = friends?.firstOrNull()?.id }
    var metric by rememberSaveable { mutableStateOf(DuelMetric.Pages) }
    var days by rememberSaveable { mutableIntStateOf(Duels.LENGTHS.first()) }
    var through by rememberSaveable { mutableStateOf<String?>(null) }
    LaunchedEffect(books == null) { if (through == null) through = books?.firstOrNull()?.bookId }
    val saving = rememberSaving("challenge")
    val sent = saving.answer == Outcome.Saved
    AppSheet("Challenge a friend", {
        saving.left(store.notes::show)
        close()
    }, way = if (sent) "Close" else "Cancel") {
        when {
            sent -> Column(Modifier.semantics { liveRegion = LiveRegionMode.Polite }, verticalArrangement = Arrangement.spacedBy(8.dp)) {
                Text("Challenge sent", style = Theme.display(24))
                Hint("The clock starts when they accept.")
            }
            friends == null -> trouble.let { if (it == null) WhenSlow { Waiting("Loading your friends") } else NotLoaded(it, "your friends") { store.load(force = true) } }
            friends.isEmpty() -> Hint("Add a friend first, then you can challenge them here.")
            else -> {
                val picked = friends.indexOfFirst { it.id == who }.takeIf { it >= 0 }
                val race = metric == DuelMetric.Finish
                val book = books?.indexOfFirst { it.bookId == through }?.takeIf { it >= 0 }
                FormPart {
                    Heading("Friend")
                    val twice = friends.groupingBy { it.displayName }.eachCount()
                    PickField("Friend", friends.map { if (twice.getValue(it.displayName) > 1) "${it.displayName} (@${it.username})" else it.displayName }, picked) { who = friends[it].id }
                }
                FormPart {
                    Heading("What decides it")
                    GlassPanel(padding = 0.dp) {
                        Column(Modifier.selectableGroup()) {
                            for (way in DuelMetric.entries) {
                                if (way != DuelMetric.entries.first()) RowDivider()
                                RadioRow(way.label, way == metric, way.hint) { metric = way }
                            }
                        }
                    }
                }
                if (race) FormPart {
                    Heading("Book")
                    when {
                        books == null -> (state as? ShelfState.Failed).let { if (it == null) WhenSlow { Waiting("Loading your library") } else NotLoaded(if (it.offline) Old.Offline else Old.Failed, "your library") { shelf.load(force = true) } }
                        books.isEmpty() -> Hint("Add the book to your library first, then pick it here.")
                        else -> PickField("Book", books.titles(), book) { through = books[it].bookId }
                    }
                } else FormPart {
                    Heading("How long")
                    Segments("How long", Duels.LENGTHS, days, { if (it == 7) "One week" else "Two weeks" }) { days = it }
                }
                FormPart(wrong = (saving.answer as? Outcome.Failed)?.words) {
                    PillButton("Send challenge", {
                        val opponent = picked?.let { friends[it].id }
                        if (opponent != null) saving.run { league.challenge(opponent, metric, days.takeIf { !race }, through.takeIf { race }) }
                    }, Modifier.fillMaxWidth(), enabled = picked != null && (!race || book != null), working = saving.busy)
                }
            }
        }
    }
}

/** With who wrote it where two have one title. */
private fun List<ShelfRow>.titles(): List<String> {
    val twice = groupingBy { it.book.title }.eachCount()
    return map { row -> row.book.authors.firstOrNull()?.takeIf { twice.getValue(row.book.title) > 1 }?.let { "${row.book.title} by $it" } ?: row.book.title }
}
