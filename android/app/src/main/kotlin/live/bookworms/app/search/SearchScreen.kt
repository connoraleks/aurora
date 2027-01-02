package live.bookworms.app.search

import androidx.compose.foundation.horizontalScroll
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.FlowRow
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.calculateEndPadding
import androidx.compose.foundation.layout.calculateStartPadding
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.imePadding
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.selection.selectableGroup
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.foundation.text.input.clearText
import androidx.compose.foundation.text.input.rememberTextFieldState
import androidx.compose.foundation.text.input.setTextAndPlaceCursorAtEnd
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.key
import androidx.compose.runtime.mutableStateListOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.saveable.listSaver
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.runtime.snapshotFlow
import androidx.compose.runtime.toMutableStateList
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.focus.FocusRequester
import androidx.compose.ui.focus.focusRequester
import androidx.compose.ui.input.key.type
import androidx.compose.ui.platform.LocalFocusManager
import androidx.compose.ui.platform.LocalLayoutDirection
import androidx.compose.ui.platform.LocalSoftwareKeyboardController
import androidx.compose.ui.platform.LocalWindowInfo
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.input.ImeAction
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.lifecycle.Lifecycle
import androidx.lifecycle.compose.LocalLifecycleOwner
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import androidx.lifecycle.repeatOnLifecycle
import kotlinx.coroutines.flow.map
import kotlinx.coroutines.launch
import live.bookworms.app.R
import live.bookworms.app.clubs.ClubStore
import live.bookworms.app.data.MyClub
import live.bookworms.app.data.ShelfRow
import live.bookworms.app.design.ActionRow
import live.bookworms.app.design.BookCover
import live.bookworms.app.design.CardAction
import live.bookworms.app.design.ClearButton
import live.bookworms.app.design.CoverTap
import live.bookworms.app.design.GlassField
import live.bookworms.app.design.GlassPanel
import live.bookworms.app.design.Hint
import live.bookworms.app.design.Lines
import live.bookworms.app.design.PickChip
import live.bookworms.app.design.Problem
import live.bookworms.app.design.RowDivider
import live.bookworms.app.design.SmallPill
import live.bookworms.app.design.TextIcon
import live.bookworms.app.design.Theme
import live.bookworms.app.design.TitledCard
import live.bookworms.app.design.Waiting
import live.bookworms.app.design.bleeds
import live.bookworms.app.friends.FriendLists
import live.bookworms.app.friends.FriendStore
import live.bookworms.app.friends.Invite
import live.bookworms.app.friends.NextStep
import live.bookworms.app.friends.NoAnswer
import live.bookworms.app.friends.NotLoaded
import live.bookworms.app.friends.PeopleDoors
import live.bookworms.app.friends.PeopleMoves
import live.bookworms.app.friends.PersonRow
import live.bookworms.app.friends.Shown
import live.bookworms.app.friends.Standing
import live.bookworms.app.friends.WithPeople
import live.bookworms.app.friends.asSpaceBook
import live.bookworms.app.friends.noteOn
import live.bookworms.app.library.AddByHand
import live.bookworms.app.library.Adding
import live.bookworms.app.library.Held
import live.bookworms.app.library.Notes
import live.bookworms.app.library.Old
import live.bookworms.app.library.Outcome
import live.bookworms.app.library.ShelfModel
import live.bookworms.app.library.counting
import live.bookworms.app.library.idOf
import live.bookworms.app.library.key
import live.bookworms.app.shell.LocalPageRoom
import live.bookworms.app.shell.Tab.Library
import live.bookworms.app.shell.Tab.Search
import live.bookworms.app.shell.TabTitle
import live.bookworms.app.usage.CountEmpty
import live.bookworms.rules.Author
import live.bookworms.rules.AuthorSearch
import live.bookworms.rules.BookSeries
import live.bookworms.rules.ComicIssue
import live.bookworms.rules.ComicSeries
import live.bookworms.rules.Comics
import live.bookworms.rules.FoundBook
import live.bookworms.rules.FriendBook
import live.bookworms.rules.Person
import live.bookworms.rules.SearchKind
import live.bookworms.rules.SearchMatch
import live.bookworms.rules.SearchPlace
import live.bookworms.rules.Words

/** Where a result leads. */
class SearchDoors(
    val book: (bookId: String) -> Unit,
    val author: (Author) -> Unit,
    val series: (BookSeries) -> Unit,
    val comic: (ComicSeries) -> Unit,
    val issue: (ComicIssue) -> Unit,
    val place: (SearchPlace) -> Unit,
    val club: (id: String) -> Unit,
)

/** So many of one kind show in its own scope. */
private const val MOST = 12

/**
 * One box for everything (SearchView on the iPhone). Top Results has the best of every kind in one
 * list, and a pill has one kind. Yours show as you type; what the catalogs have comes after. A tap on the open tab brings the
 * page [toTop], and from there the box is ready to type. [ready] when the Library asked for a book
 * to add, or for these words, and [began] once that's taken. [me] is your username, for the link to
 * send somebody who isn't here yet.
 */
@Composable
fun SearchScreen(model: SearchModel, shelf: ShelfModel, adding: Adding, notes: Notes, doors: SearchDoors, friends: FriendStore, people: PeopleDoors, clubs: ClubStore, me: String?, toTop: Int = 0, ready: String? = null, began: () -> Unit = {}) {
    val text = rememberTextFieldState()
    var scope by rememberSaveable { mutableStateOf(SearchScope.Top) }
    var byHand by rememberSaveable { mutableStateOf<String?>(null) }
    var problem by rememberSaveable { mutableStateOf<String?>(null) }
    val found by model.found.collectAsStateWithLifecycle()
    val recent by model.recent.collectAsStateWithLifecycle()
    val lists by friends.lists.collectAsStateWithLifecycle()
    val yourClubs by clubs.lists.collectAsStateWithLifecycle()
    val clubsLost by clubs.trouble.collectAsStateWithLifecycle()
    val books by shelf.books.collectAsStateWithLifecycle()
    val busy by adding.busy.collectAsStateWithLifecycle()
    val known by adding.known.collectAsStateWithLifecycle()
    val added = rememberSaveable(saver = listSaver({ it.toList() }, { it.toMutableStateList() })) { mutableStateListOf<String>() }
    val page = rememberScrollState()
    val focus = remember { FocusRequester() }
    val keys = LocalSoftwareKeyboardController.current
    val away = LocalFocusManager.current
    val work = rememberCoroutineScope()

    // Your own books are searched here.
    val life = LocalLifecycleOwner.current
    LaunchedEffect(shelf, life) { life.repeatOnLifecycle(Lifecycle.State.RESUMED) { shelf.load() } }
    Shown(friends)
    Shown { clubs.load() }
    LaunchedEffect(model) { snapshotFlow { text.text.toString() to scope }.collect { (words, where) -> model.look(words, where) } }
    // Results for other words, or of another kind, start at their top.
    var atTopFor by rememberSaveable { mutableStateOf("") }
    LaunchedEffect(text.text.toString(), scope) {
        val now = "$scope ${text.text}"
        if (now == atTopFor) return@LaunchedEffect // You're back from one of them.
        atTopFor = now
        page.scrollTo(0)
    }
    LaunchedEffect(page.isScrollInProgress) { if (page.isScrollInProgress) away.clearFocus() }
    val seen = remember { intArrayOf(toTop) }
    LaunchedEffect(toTop) {
        if (toTop == seen[0]) return@LaunchedEffect
        seen[0] = toTop
        if (page.value == 0) focus.requestFocus() else page.animateScrollTo(0)
    }
    LaunchedEffect(ready) {
        if (ready == null) return@LaunchedEffect
        text.setTextAndPlaceCursorAtEnd(ready)
        scope = SearchScope.Top
        // With words there are results to look at first.
        if (ready.isEmpty()) focus.requestFocus()
        began()
    }

    val typed = text.text.trim().toString()
    fun leave(open: () -> Unit) {
        model.remember(typed)
        away.clearFocus()
        open()
    }

    val searching = typed.length >= SearchMatch.MIN_QUERY
    // The words just typed may not have reached the catalogs' side yet.
    val now = (if (found.query == typed) found else found.on(typed).copy(booksAre = Looking.Loading, bookSeriesAre = Looking.Loading, authorsAre = Looking.Loading, comicsAre = Looking.Loading, peopleAre = Looking.Loading)).let { all -> all.copy(people = all.people.filter { lists?.standing(it.id) != Standing.Blocked }) }
    CountEmpty(SearchKind.Book, searching && (scope == SearchScope.Top || scope == SearchScope.Books) && now.booksAre == Looking.Done && now.books.isEmpty())
    CountEmpty(SearchKind.People, searching && scope == SearchScope.People && now.peopleAre == Looking.Done && people(typed, lists?.friends.orEmpty(), now.people).isEmpty())
    CountEmpty(SearchKind.Comic, searching && scope == SearchScope.Comics && now.comicsAre == Looking.Done && now.comics.isEmpty() && now.issues.isEmpty())

    val moves = CatalogMoves(
        added.toSet(), busy, copy = { book -> known.idOf(book)?.let { id -> books?.find { it.bookId == id } } },
        open = { book ->
            work.launch { adding.open(book) { problem = it }?.let { id -> leave { doors.book(id) } } }
        },
        share = sharing(adding) { problem = it },
        put = { book, status, onto ->
            work.launch {
                when (val outcome = added.counting(book) { adding.add(book, status, onto = onto) }) {
                    is Outcome.Failed -> problem = outcome.words
                    Outcome.Saved -> model.remember(typed)
                    Outcome.Busy -> {}
                }
            }
        },
    )

    val room = LocalPageRoom.current
    val direction = LocalLayoutDirection.current
    val start = room.calculateStartPadding(direction)
    val end = room.calculateEndPadding(direction)
    Column(Modifier.fillMaxSize().padding(top = room.calculateTopPadding() + 12.dp).imePadding(), horizontalAlignment = Alignment.CenterHorizontally) {
        Column(Modifier.widthIn(max = COLUMN + start + end).fillMaxWidth().padding(bottom = 8.dp), verticalArrangement = Arrangement.spacedBy(10.dp)) {
            // On a phone on its side the results need the room.
            if (LocalWindowInfo.current.containerDpSize.height >= 480.dp) TabTitle("Search", Modifier.padding(start = start, end = end))
            GlassField(
                text, "Books, series, comics, people", Modifier.focusRequester(focus), name = "Search",
                keyboard = KeyboardOptions(autoCorrectEnabled = false, imeAction = ImeAction.Search),
                onSubmit = {
                    model.remember(typed)
                    model.again()
                    keys?.hide()
                },
                start = { TextIcon(R.drawable.tab_search, 22.dp, Theme.colors.inkMuted, Modifier.padding(end = 2.dp)) },
                end = {
                    if (text.text.isNotEmpty()) {
                        ClearButton {
                            text.clearText()
                            focus.requestFocus()
                        }
                    }
                },
                around = Modifier.padding(start = start, end = end),
            )
            Row(Modifier.fillMaxWidth().horizontalScroll(rememberScrollState()).padding(start = start, end = end).semantics { contentDescription = "What to search" }.selectableGroup(), horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                for (one in SearchScope.entries) PickChip(one.title, one == scope, { scope = one })
            }
        }
        Column(
            Modifier.weight(1f).fillMaxWidth().verticalScroll(page).padding(start = start, end = end, top = 8.dp, bottom = room.calculateBottomPadding() + 24.dp),
            verticalArrangement = Arrangement.spacedBy(16.dp), horizontalAlignment = Alignment.CenterHorizontally,
        ) {
            Column(Modifier.widthIn(max = COLUMN).fillMaxWidth(), verticalArrangement = Arrangement.spacedBy(16.dp)) {
                val hand = { byHand = typed }
                if (!searching) {
                    BeforeTyping(scope, recent, model::forgetRecent, { text.setTextAndPlaceCursorAtEnd(it) }, { doors.place(SearchPlace.Import) }, hand) {
                        val theirs = remember(lists) { lists?.booksTheyreIn(FRIENDS_BOOKS).orEmpty() }
                        if (theirs.isNotEmpty()) FriendsBooks(theirs, books.orEmpty(), doors.book)
                    }
                } else {
                    val kept = now.books.filter { it.key in added }.mapNotNull(known::idOf).toSet()
                    WithPeople(friends, PeopleDoors({ leave { people.person(it) } }, people.book, people.people, people.review, people.guestbook, people.trophy, people.buddyRead, people.lending, people.shelf, people.messages)) { with ->
                        Results(typed, scope, now, books.orEmpty(), kept, known, moves, doors, ::leave, hand, lists, with, { FoundClubs(typed, yourClubs?.clubs, clubsLost, { clubs.load(force = true) }) { leave { doors.club(it) } } }, yourClubs?.clubs.orEmpty(), me, model::again)
                    }
                }
            }
        }
    }
    byHand?.let { AddByHand(it, adding, notes) { byHand = null } }
    problem?.let { Problem(it) { problem = null } }
}

/** How wide the results get. */
private val COLUMN = 720.dp

@Composable
private fun BeforeTyping(scope: SearchScope, recent: List<String>, forget: () -> Unit, pick: (String) -> Unit, import: () -> Unit, byHand: () -> Unit, friends: @Composable () -> Unit) = when (scope) {
    SearchScope.Books -> {
        Hint("Search by title, author or ISBN. Tap a book to see its page before you add it.")
        ByHand(byHand)
    }
    SearchScope.Series -> Hint("Search series by name. Tap one to see every book in order, yours marked.")
    SearchScope.Comics -> Hint("Search comics by series, or series and issue: Saga, Saga 12, Batman 2016.")
    SearchScope.Authors -> Hint("Search authors by name. Tap one to see their books, yours first.")
    SearchScope.Top, SearchScope.People, SearchScope.Clubs -> {
        if (recent.isNotEmpty()) {
            TitledCard("Recent", end = { CardAction("Clear", onClick = forget) }) {
                FlowRow(horizontalArrangement = Arrangement.spacedBy(8.dp), verticalArrangement = Arrangement.spacedBy(10.dp)) {
                    for (words in recent) SmallPill(words, { pick(words) }, says = "Search for $words again")
                }
            }
        }
        TitledCard("Add another way") {
            Column {
                ActionRow(R.drawable.download, "Import from Goodreads and more", "StoryGraph, Hardcover, Audible", onClick = import)
                RowDivider()
                ActionRow(R.drawable.edit, "Add a book by hand", onClick = byHand)
            }
        }
        friends()
    }
}

/** So many of your friends' books show before you type. */
private const val FRIENDS_BOOKS = 8

/** What your friends are in, to have a look at. Held, one of [yours] has its menu, and another what gets you one. */
@Composable
private fun FriendsBooks(theirs: List<Pair<FriendBook, Person>>, yours: List<ShelfRow>, open: (bookId: String) -> Unit) = TitledCard("Your friends are reading") {
    Row(Modifier.bleeds(20.dp).horizontalScroll(rememberScrollState()).padding(horizontal = 20.dp), horizontalArrangement = Arrangement.spacedBy(12.dp)) {
        for ((book, who) in theirs) key(book.id) {
            Held(book.asSpaceBook(), Modifier.width(if (Theme.largeText) 132.dp else 84.dp), yours.find { it.bookId == book.id }) { hold ->
                CoverTap("${book.title}, ${who.displayName}", { open(book.id) }, hold = hold) {
                    BookCover(book.title, book.author, book.coverUrl, Modifier.fillMaxWidth())
                    Text(book.title, Modifier.padding(top = 6.dp), maxLines = 2, overflow = TextOverflow.Ellipsis, style = Theme.footnote.copy(fontWeight = FontWeight.Medium))
                    Text(who.displayName, color = Theme.colors.inkMuted, maxLines = 1, overflow = TextOverflow.Ellipsis, style = Theme.footnote)
                }
            }
        }
    }
}

@Composable
private fun ByHand(open: () -> Unit) = CardAction("Can't find it? Add it by hand", onClick = open)

/** Books added right here, [kept] by their ids, stay where they were. */
@Composable
private fun Results(
    typed: String, scope: SearchScope, found: FoundNow, shelf: List<ShelfRow>, kept: Set<String>, known: Map<String, String>,
    moves: CatalogMoves, doors: SearchDoors, leave: (() -> Unit) -> Unit, byHand: () -> Unit, lists: FriendLists?, people: PeopleMoves, foundClubs: @Composable () -> Unit, clubs: List<MyClub>, me: String?, again: () -> Unit,
) = when (scope) {
    SearchScope.Top -> TopResults(typed, found, shelf, kept, known, moves, doors, leave, byHand, lists, people, clubs)
    SearchScope.Clubs -> foundClubs()
    SearchScope.People -> FoundPeople(people(typed, lists?.friends.orEmpty(), found.people), found.peopleAre, lists, people, me, again)
    SearchScope.Books -> {
        val mine = remember(typed, shelf, kept) { yours(typed, shelf, kept) }
        if (mine.isNotEmpty()) {
            TitledCard("In your library", end = { Text(Words.formatCount(mine.size), color = Theme.colors.inkMuted, style = Theme.callout) }) {
                Lines(mine, { it.id }) { row -> LibraryLine(row.book.title, row.book.authors, row.coverUrl, listOfNotNull(row.book.authors.joinToString(), SearchMatch.statusLabel(row.status)), row) { leave { doors.book(row.bookId) } } }
            }
        }
        Books(found, remember(found.books, mine, known) { fresh(found.books, mine, known) }, moves, byHand)
    }
    SearchScope.Series -> {
        val all = remember(typed, shelf, found.bookSeries) { series(typed, shelf, found.bookSeries, MOST) }
        Kind(typed, "Series", all, { "${it.key} ${it.author}" }, found.bookSeriesAre, "No series match. Try the series' name, or look for one of its books.") { SeriesLine(it) { leave { doors.series(it) } } }
    }
    SearchScope.Authors -> {
        val all = remember(typed, shelf, found.authors) { authors(typed, shelf, found.authors, MOST) }
        Kind(typed, "Authors", all, { AuthorSearch.key(it.name) }, found.authorsAre, "No authors match. Try their last name.") { AuthorLine(it) { leave { doors.author(it) } } }
    }
    SearchScope.Comics -> FoundComics(found, { leave { doors.comic(it) } }) { leave { doors.issue(it) } }
}

/** One list of everything, so nobody says first what they're looking for. Each catalog's own slot in as it answers. */
@Composable
private fun TopResults(
    typed: String, found: FoundNow, shelf: List<ShelfRow>, kept: Set<String>, known: Map<String, String>,
    moves: CatalogMoves, doors: SearchDoors, leave: (() -> Unit) -> Unit, byHand: () -> Unit, lists: FriendLists?, people: PeopleMoves, clubs: List<MyClub>,
) {
    val rows = remember(typed, found, shelf, kept, known, lists, clubs) { topRows(typed, shelf, found, kept, known, lists?.friends.orEmpty(), clubs) }
    val booksFailed = found.booksAre == Looking.Failed
    val booksCame = booksFailed || found.booksAre == Looking.Done
    val slow = listOf(found.authorsAre to "authors", found.bookSeriesAre to "series", found.comicsAre to "comics", found.peopleAre to "people")
    val settled = booksCame && slow.none { it.first == Looking.Loading }
    val silent = slow.filter { it.first == Looking.Failed }.map { it.second }
    if (rows.isNotEmpty()) {
        GlassPanel(Modifier.fillMaxWidth().semantics { contentDescription = SearchScope.Top.title }) {
            Column(verticalArrangement = Arrangement.spacedBy(14.dp)) {
                Lines(rows, { it.key }) { TopLine(it, moves, doors, leave, lists, people) }
                if (booksFailed) Hint("Book search isn't responding. Try again in a moment.")
                if (booksCame) ByHand(byHand)
                GoogleCredit(rows.mapNotNull { (it as? TopRow.Found)?.book })
            }
        }
    } else if (!settled) {
        Waiting("Looking")
    } else {
        Hint(if (booksFailed) "Book search isn't responding. Try again in a moment." else "Nothing matches “$typed”. Try fewer words, or add a book by hand.")
        GlassPanel(Modifier.fillMaxWidth(), padding = 12.dp) { ByHand(byHand) }
    }
    if (settled && silent.isNotEmpty()) Hint("Couldn't look for ${silent.dropLast(1).joinToString().let { if (it.isEmpty()) "" else "$it and " }}${silent.last()}. Pick one above to try again.")
}

@Composable
private fun TopLine(row: TopRow, moves: CatalogMoves, doors: SearchDoors, leave: (() -> Unit) -> Unit, lists: FriendLists?, people: PeopleMoves) = when (row) {
    is TopRow.Mine -> {
        val book = row.row.book
        LibraryLine(book.title, book.authors, row.row.coverUrl, listOf(if (book.comicKind == null) "Book" else "Comic", book.authors.joinToString(), "In your library"), row.row) { leave { doors.book(row.row.bookId) } }
    }
    is TopRow.Found -> CatalogLine(row.book, moves, listOf("Book") + row.book.facts)
    is TopRow.OfSeries -> SeriesLine(row.series, "Series") { leave { doors.series(row.series) } }
    is TopRow.By -> AuthorLine(row.author, "Author") { leave { doors.author(row.author) } }
    is TopRow.Comic -> ComicLine(row.series, "Comic") { leave { doors.comic(row.series) } }
    is TopRow.Somebody -> PersonLine(row.person, lists?.standing(row.person.id), people) { people.doors.person(row.person.username) }
    is TopRow.Club -> ClubLine(row.club, "Club") { leave { doors.club(row.club.id) } }
    is TopRow.Page -> PlaceLine(row.place) { leave { doors.place(row.place) } }
}

@Composable
private fun Books(found: FoundNow, fresh: List<FoundBook>, moves: CatalogMoves, byHand: () -> Unit) {
    // No card when all that was found is listed above.
    if (found.booksAre == Looking.Done && fresh.isEmpty() && found.books.isNotEmpty()) return
    TitledCard("Books") {
        val some = fresh.take(MOST)
        if (some.isNotEmpty()) {
            Lines(some, { it.key }) { CatalogLine(it, moves) }
            GoogleCredit(some)
        }
        when (found.booksAre) {
            Looking.Failed -> Hint("Book search isn't responding. Try again in a moment.")
            Looking.Done -> if (some.isEmpty()) Hint("No books match. Try fewer words.")
            else -> if (some.isEmpty()) Waiting("Looking for books")
        }
        if (found.booksAre == Looking.Done || found.booksAre == Looking.Failed) ByHand(byHand)
    }
}

/** Series or authors: yours, then the catalog's, which waits for a third letter. */
@Composable
private fun <T> Kind(typed: String, title: String, all: List<T>, name: (T) -> Any, are: Looking, none: String, line: @Composable (T) -> Unit) {
    if (all.isNotEmpty()) TitledCard(title) { Lines(all, name, line) }
    val kind = title.lowercase()
    when {
        are == Looking.Failed -> Hint("${if (title == "Authors") "Author" else title} search isn't responding. Try again in a moment.")
        all.isNotEmpty() -> {}
        typed.length < SearchMatch.MIN_LOOKUP -> Hint("Type one more letter to look for $kind.")
        are == Looking.Done -> Hint(none)
        else -> Waiting("Looking for $kind")
    }
}

/** Your friends of that name and others, or your own link for somebody who isn't here yet. */
@Composable
private fun FoundPeople(all: List<Person>, are: Looking, lists: FriendLists?, people: PeopleMoves, me: String?, again: () -> Unit) {
    if (all.isNotEmpty()) TitledCard("People") {
        Lines(all, { it.id }) { person ->
            val stands = lists?.standing(person.id)
            PersonRow(person, { people.doors.person(person.username) }, noteOn(person, stands)) { NextStep(person, stands, people) }
        }
    }
    when {
        are == Looking.Failed -> NoAnswer(again)
        all.isNotEmpty() -> {}
        are == Looking.Done -> {
            Hint("Nobody by that name yet. Try their @username, or send them your profile link.")
            if (me != null) Invite(me, people)
        }
        else -> Waiting("Looking for people")
    }
}

/** [clubs] are null until it's known which you're in, and [lost] why it isn't. */
@Composable
private fun FoundClubs(typed: String, clubs: List<MyClub>?, lost: Old?, again: suspend () -> Unit, open: (id: String) -> Unit) {
    val found = remember(typed, clubs) { clubs(typed, clubs.orEmpty()) }
    when {
        found.isNotEmpty() -> TitledCard("Your clubs") { Lines(found, { it.id }) { ClubLine(it) { open(it.id) } } }
        clubs == null && lost != null -> NotLoaded(lost, "your clubs", again)
        clubs == null -> Waiting("Looking for clubs")
        else -> Hint("None of your clubs match. Clubs are private, so search shows only the ones you're in.")
    }
}

/** Comics, and the issue you named. [found] says how far the search for them is. */
@Composable
internal fun FoundComics(found: FoundNow, open: (ComicSeries) -> Unit, openIssue: (ComicIssue) -> Unit) {
    val (issues, comics) = found.issues to found.comics
    if (issues.isNotEmpty() || comics.isNotEmpty()) {
        TitledCard("Comics") {
            Column {
                Lines(issues, { it.metronId }) { IssueLine(it) { openIssue(it) } }
                if (issues.isNotEmpty() && comics.isNotEmpty()) RowDivider()
                Lines(comics, { it.metronSeriesId }) { ComicLine(it) { open(it) } }
            }
        }
    } else {
        when (found.comicsAre) {
            Looking.Failed -> Hint(found.comicsWhy ?: "Comic search isn't responding.")
            Looking.Done -> Hint("No series found. Try the series name alone, or look for collected editions under Books.")
            else -> Waiting("Looking for comics")
        }
    }
    Text("Comic details from Metron, the open comic database.", color = Theme.colors.inkMuted, style = Theme.footnote)
}
