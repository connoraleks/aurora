package live.bookworms.app.goals

import androidx.compose.foundation.border
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.selection.toggleable
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.foundation.text.input.TextFieldState
import androidx.compose.foundation.text.input.rememberTextFieldState
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.clearAndSetSemantics
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.state.ToggleableState
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.input.ImeAction
import androidx.compose.ui.text.input.KeyboardCapitalization
import androidx.compose.ui.unit.dp
import live.bookworms.app.book.Day
import live.bookworms.app.book.Heading
import live.bookworms.app.book.PickDay
import live.bookworms.app.data.MyShelf
import live.bookworms.app.data.ShelfRow
import live.bookworms.app.design.AppSheet
import live.bookworms.app.design.BookCover
import live.bookworms.app.design.FormPart
import live.bookworms.app.design.GlassField
import live.bookworms.app.design.Hint
import live.bookworms.app.design.Lines
import live.bookworms.app.design.PickField
import live.bookworms.app.design.PickMark
import live.bookworms.app.design.RowWords
import live.bookworms.app.design.SheetAction
import live.bookworms.app.design.SwitchRow
import live.bookworms.app.design.TextButton
import live.bookworms.app.design.Theme
import live.bookworms.app.design.rememberSaving
import live.bookworms.app.library.Outcome
import live.bookworms.rules.Days
import live.bookworms.rules.FinishPlans
import live.bookworms.rules.OwnShelves
import live.bookworms.rules.SearchMatch
import live.bookworms.rules.ShelfGoal
import live.bookworms.rules.ShelfGoals
import live.bookworms.rules.ShelfName
import live.bookworms.rules.Words

/** With more books than this to pick from, there's a field to search them. */
private const val SEARCHED = 10

/** So many show at once. A search finds the others. */
private const val MOST = 60

/**
 * Which books, and by when (ShelfGoalSheet on the iPhone). A new goal has no [shelf] yet: its books
 * go on a new one, or it uses one of your [shelves] that isn't [taken] by a goal. Changing one
 * ticks books on and off its shelf.
 */
@Composable
internal fun ShelfGoalSheet(goal: ShelfGoal?, shelf: String?, shelves: List<MyShelf>, taken: Set<String>, books: List<ShelfRow>, today: String, goals: Goals, close: () -> Unit) {
    // As they were when the sheet opened, also once it's saved.
    val title = rememberSaveable { shelves.find { it.id == shelf }?.name ?: "Books to read" }
    val start by rememberSaveable { mutableStateOf(goal?.finishBy) }
    val original = rememberSaveable { ArrayList(shelves.find { it.id == shelf }?.books.orEmpty()) }
    val usable = remember { if (shelf == null) shelves.filter { it.books.isNotEmpty() && it.id !in taken } else emptyList() }
    var picked by rememberSaveable { mutableStateOf(ArrayList(original)) }
    var use by rememberSaveable { mutableStateOf<String?>(null) }
    val name = rememberTextFieldState()
    val search = rememberTextFieldState()
    var hasDay by rememberSaveable { mutableStateOf(start != null) }
    // A day that has passed starts over, where the calendar can show it.
    var day by rememberSaveable { mutableStateOf(start?.takeIf { it >= today } ?: Days.addDays(today, 30)) }
    var picking by rememberSaveable { mutableStateOf(false) }
    /** The name that couldn't be kept. It's told until you change it. */
    var tried by rememberSaveable { mutableStateOf<String?>(null) }
    var wrong by rememberSaveable { mutableStateOf<String?>(null) }
    val saving = rememberSaving("list $shelf")
    LaunchedEffect(saving.answer) { (saving.answer as? Outcome.Failed)?.let { wrong = it.words } }

    val used = usable.find { it.id == use }
    val finishBy = day.takeIf { hasDay }
    // Without one that left your library meanwhile.
    val on = books.filter { it.id in picked }
    val named = OwnShelves.name(name.text.toString(), shelves.filterNot(goals::mayBeMade).map { it.name })
    val wrongName = (named as? ShelfName.Wrong)?.words?.takeIf { tried == name.text.toString() }
    val touched = name.text.isNotEmpty() || picked.toSet() != original.toSet()

    fun save() {
        wrong = null
        val now = on.map { it.id }
        when {
            shelf != null -> saving.run { if (!touched && finishBy == start) Outcome.Saved else goals.changeShelf(shelf, now - original.toSet(), original - picked.toSet(), finishBy) }
            used != null -> saving.run { goals.useShelf(used.id, finishBy) }
            named is ShelfName.Fine -> saving.run { goals.makeShelf(named.name, now, finishBy) }
            else -> tried = name.text.toString()
        }
    }
    val ready = used != null || on.isNotEmpty()
    AppSheet(
        title,
        close = {
            saving.left(goals.notes::show)
            close()
        },
        unsaved = touched, done = saving.done(touched), action = SheetAction("Save", saving.busy, enabled = ready, run = ::save),
        save = ::save.takeIf { ready },
    ) {
        if (usable.isNotEmpty()) {
            PickField("Which books", listOf("Books I pick") + usable.map { "Everything on ${it.name}" }, usable.indexOf(used) + 1) { use = usable.getOrNull(it - 1)?.id }
        }
        if (shelf == null && used == null) {
            FormPart("It becomes a shelf in your library. Friends who can see your library see the shelf, but not your goal.", wrongName) {
                Heading("Name the list")
                GlassField(name, "Winter reading", name = "Name the list", wrong = wrongName != null, keyboard = KeyboardOptions(KeyboardCapitalization.Words, imeAction = ImeAction.Done))
            }
        }
        val statuses = if (used == null) on.map { it.status } else books.filter { it.id in used.books }.map { it.status }
        FormPart(ShelfGoals.pace(ShelfGoals.count(statuses), finishBy, today), wrong) {
            SwitchRow("Finish by a day", null, hasDay, { hasDay = it })
            if (hasDay) Day("Finish by", day) { picking = true }
        }
        if (used == null) Books(books, original, on, search) { id -> picked = ArrayList(if (id in picked) picked - id else picked + id) }
        if (shelf != null) {
            FormPart("The shelf and its books stay in your library.") {
                TextButton("Remove the goal", {
                    wrong = null
                    saving.run { goals.dropShelf(shelf) }
                }, enabled = !saving.busy, color = Theme.colors.danger, style = Theme.body.copy(fontWeight = FontWeight.SemiBold))
            }
        }
    }
    if (picking) PickDay(day, FinishPlans.latest(today), { picking = false }, first = today) { day = it }
}

/** What's on the list already, then what's still ahead: reading now, then want to read. */
@Composable
private fun Books(books: List<ShelfRow>, original: List<String>, on: List<ShelfRow>, search: TextFieldState, tap: (id: String) -> Unit) = Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
    val choices = remember(books) { books.filter { it.id in original || it.status == "reading" || it.status == "want_to_read" }.sortedBy { if (it.id in original) 0 else if (it.status == "reading") 1 else 2 } }
    Heading(if (on.isEmpty()) "Books" else "Books (${on.size})")
    if (choices.size > SEARCHED) GlassField(search, "Search your library", keyboard = KeyboardOptions(imeAction = ImeAction.Search))
    val typed = search.text.trim().toString()
    val found = if (typed.isEmpty()) choices else choices.filter { SearchMatch.score(typed, it.book.title, it.book.authors) > 0 }
    if (found.isEmpty()) Hint(if (typed.isEmpty()) "Add books to Want to read and they show up here." else "No matches in your library.")
    Lines(found.take(MOST), { it.id }) { Tick(it, it in on) { tap(it.id) } }
    if (found.size > MOST) Hint("Type a title or an author to find the others.")
}

@Composable
private fun Tick(book: ShelfRow, on: Boolean, tap: () -> Unit) {
    val detail = if (book.status == "finished") "Finished" else book.book.authors.joinToString(", ")
    Row(
        Modifier.fillMaxWidth().clip(RoundedCornerShape(12.dp)).toggleable(on, role = Role.Checkbox) { tap() }.clearAndSetSemantics { contentDescription = listOf(book.book.title, detail).filter { it.isNotEmpty() }.joinToString(", ") }.padding(vertical = 8.dp),
        horizontalArrangement = Arrangement.spacedBy(12.dp), verticalAlignment = Alignment.CenterVertically,
    ) {
        if (on) PickMark(ToggleableState.On) else Box(Modifier.size(24.dp).border(1.5.dp, Theme.colors.fieldEdge, CircleShape))
        BookCover(book.book.title, book.book.authors.firstOrNull(), book.coverUrl, Modifier.width(36.dp), small = true)
        RowWords(book.book.title, listOf(detail), null, Modifier.weight(1f))
    }
}
