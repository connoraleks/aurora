package live.bookworms.app.search

import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.BoxWithConstraints
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.offset
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.material3.Icon
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.alpha
import androidx.compose.ui.draw.clip
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.res.painterResource
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.clearAndSetSemantics
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.unit.dp
import kotlinx.coroutines.launch
import live.bookworms.app.R
import live.bookworms.app.clubs.ClubEmblem
import live.bookworms.app.data.MyClub
import live.bookworms.app.data.ShelfRow
import live.bookworms.app.design.Avatar
import live.bookworms.app.design.BookCover
import live.bookworms.app.design.ChoiceMenu
import live.bookworms.app.design.Hold
import live.bookworms.app.design.NO_SHARING
import live.bookworms.app.design.OnCard
import live.bookworms.app.design.OpenRow
import live.bookworms.app.design.SeriesStack
import live.bookworms.app.design.SmallPill
import live.bookworms.app.design.TextIcon
import live.bookworms.app.design.Theme
import live.bookworms.app.design.shareWords
import live.bookworms.app.friends.NextStep
import live.bookworms.app.friends.PeopleMoves
import live.bookworms.app.friends.Standing
import live.bookworms.app.friends.noteOn
import live.bookworms.app.library.Adding
import live.bookworms.app.library.Held
import live.bookworms.app.library.MoreButton
import live.bookworms.app.library.Onto
import live.bookworms.app.library.key
import live.bookworms.rules.Author
import live.bookworms.rules.AuthorSearch
import live.bookworms.rules.BookSeries
import live.bookworms.rules.ClubWords
import live.bookworms.rules.ComicIssue
import live.bookworms.rules.ComicSeries
import live.bookworms.rules.Comics
import live.bookworms.rules.FoundBook
import live.bookworms.rules.Person
import live.bookworms.rules.SearchMatch
import live.bookworms.rules.SearchPlace
import live.bookworms.rules.SeriesSearch
import live.bookworms.rules.WebLinks

/** The pictures' column, as wide as a book's cover: every line's words start at one place. */
private val LEAD = 48.dp
private val GAP = 12.dp

/** A line's picture. The words say what it is. */
@Composable
private fun Lead(picture: @Composable () -> Unit) = Box(Modifier.width(LEAD).clearAndSetSemantics {}, contentAlignment = Alignment.Center) { picture() }

@Composable
internal fun Cover(title: String, authors: List<String>, url: String?) = Lead { BookCover(title, authors.firstOrNull(), url, Modifier.width(LEAD), small = true) }

/** A book of yours. It has its menu once this phone knows your copy, [row]. */
@Composable
internal fun LibraryLine(title: String, authors: List<String>, coverUrl: String?, facts: List<String>, row: ShelfRow?, name: String = title, under: @Composable () -> Unit = {}, open: () -> Unit) = Row(verticalAlignment = Alignment.CenterVertically) {
    Held(row, Modifier.weight(1f)) { hold -> OpenRow(name, facts, open, chevron = false, hold = hold, under = under) { Cover(title, authors, coverUrl) } }
    if (row != null) MoreButton(row, Modifier.offset(x = 10.dp))
}

/** What the rows of found books can do. [added] holds the ones added right here, by their key. */
internal class CatalogMoves(val added: Set<String>, val busy: Set<String>, val copy: (FoundBook) -> ShelfRow?, val open: (FoundBook) -> Unit, val share: (FoundBook) -> Unit, private val put: (FoundBook, status: String, onto: Onto?) -> Unit) {
    fun add(book: FoundBook, status: String, onto: Onto? = null) = put(book, status, onto)

    companion object {
        /** For shelves that miss nothing. */
        val None = CatalogMoves(emptySet(), emptySet(), { null }, {}, {}) { _, _, _ -> }
    }
}

/** Shares the address of a book that's in no library yet. The catalog has to know it first. */
@Composable
internal fun sharing(adding: Adding, say: (String) -> Unit): (FoundBook) -> Unit {
    val scope = rememberCoroutineScope()
    val context = LocalContext.current
    return { book -> scope.launch { adding.idTo("share", book, say)?.let { if (!context.shareWords(WebLinks.book(it))) say(NO_SHARING) } } }
}

/**
 * A book from the catalogs. It opens its page, so you can look before you add it, or goes straight
 * on Want to read. "Reading it now?" then takes that button's place, for one you've begun already.
 * Holding one that isn't yours has the other places. Its [title] here can have its number.
 */
@Composable
internal fun CatalogLine(book: FoundBook, moves: CatalogMoves, facts: List<String> = book.facts, title: String = book.title) = BoxWithConstraints(Modifier.fillMaxWidth()) {
    val large = Theme.largeText
    // From here "Want to read" fits beside a title in words. Else it's a plus, and the title has the room.
    val roomy = maxWidth >= 420.dp * LocalDensity.current.fontScale
    val copy = moves.copy(book)
    val status = copy?.status ?: "want_to_read"
    // Unless you took it out again.
    val added = book.key in moves.added && copy != null
    val asks = added && status == "want_to_read"
    val busy = book.key in moves.busy
    val free = !added && copy == null && book.shelf == null
    var menu by remember { mutableStateOf(false) }
    val line = @Composable { modifier: Modifier ->
        Held(copy, modifier) { own ->
            OpenRow(
                title, facts, { moves.open(book) }, enabled = !busy, chevron = false,
                strong = when {
                    added -> SearchMatch.statusLabel(status)?.let { if (status == "want_to_read" || status == "finished") "Added to $it" else it }
                    copy != null -> book.copy(shelf = copy.status).knownLabel
                    else -> book.knownLabel
                },
                hold = own ?: if (free) Hold("More ways to add") { menu = true } else null,
            ) { Cover(book.title, book.authors, book.coverUrl) }
            ChoiceMenu(menu, { menu = false }, addingChoices(book, moves))
        }
    }
    val button: (@Composable () -> Unit)? = when {
        asks -> ({ SmallPill("Reading it now?", { moves.add(book, "reading") }, says = "Reading it now? ${book.title}", enabled = !busy) })
        !free -> null
        roomy || large -> ({ SmallPill("Want to read", { moves.add(book, "want_to_read") }, says = "Want to read ${book.title}", enabled = !busy) })
        else -> ({ PlusPill("Want to read ${book.title}", !busy) { moves.add(book, "want_to_read") } })
    }
    when {
        button == null -> line(Modifier)
        large || asks && !roomy -> Column {
            line(Modifier)
            Box(Modifier.padding(start = if (large) 0.dp else LEAD + GAP, bottom = 10.dp)) { button() }
        }
        else -> Row(horizontalArrangement = Arrangement.spacedBy(GAP), verticalAlignment = Alignment.CenterVertically) {
            line(Modifier.weight(1f))
            button()
        }
    }
}

/** A small round plus, for a row that has no room for words. */
@Composable
private fun PlusPill(says: String, enabled: Boolean, onClick: () -> Unit) = Box(
    Modifier.size(48.dp).clip(CircleShape).clickable(enabled = enabled, role = Role.Button, onClick = onClick).semantics { contentDescription = says },
    contentAlignment = Alignment.Center,
) {
    OnCard {
        Box(Modifier.size(34.dp).background(Theme.card.surface, CircleShape).border(1.dp, Theme.card.line, CircleShape).alpha(if (enabled) 1f else 0.7f), contentAlignment = Alignment.Center) {
            Icon(painterResource(R.drawable.plus), null, Modifier.size(20.dp), tint = Theme.colors.ink)
        }
    }
}

/** Google asks for this line wherever its results show. */
@Composable
internal fun GoogleCredit(books: List<FoundBook>) {
    if (books.any { it.googleBooksId != null }) Text("Some results powered by Google.", color = Theme.colors.inkMuted, style = Theme.footnote)
}

@Composable
internal fun AuthorLine(author: Author, kind: String? = null, open: () -> Unit) =
    OpenRow(author.name, listOfNotNull(kind, AuthorSearch.line(author)), open) { Lead { Avatar(author.photoUrl, author.name, Modifier.size(40.dp)) } }

/** A series of books, as a stack of its first covers. */
@Composable
internal fun SeriesLine(series: BookSeries, kind: String? = null, open: () -> Unit) =
    OpenRow(series.name, listOfNotNull(kind, SeriesSearch.line(series)), open) { Lead { SeriesStack(series.name, series.books, LEAD / 1.5f) } }

/** A comic's run. The comic database has no cover for it, so it gets one of its own. */
@Composable
internal fun ComicLine(series: ComicSeries, kind: String? = null, open: () -> Unit) =
    OpenRow(series.name, listOfNotNull(kind, Comics.seriesLine(series)), open) { Cover(series.name, emptyList(), null) }

@Composable
internal fun IssueLine(issue: ComicIssue, inTrade: String? = null, open: () -> Unit) =
    OpenRow(issue.title, issue.facts, open, strong = inTrade?.let { "In your $it" }) { Cover(issue.title, emptyList(), issue.coverUrl) }

/** Somebody on Book Worms, with where it [stands] between you and the next step. */
@Composable
internal fun PersonLine(person: Person, stands: Standing?, moves: PeopleMoves, open: () -> Unit) {
    val line = @Composable { modifier: Modifier -> OpenRow(person.displayName, listOf("Person", noteOn(person, stands)), open, modifier, chevron = false) { Lead { Avatar(person.avatarUrl, person.displayName, Modifier.size(40.dp)) } } }
    if (Theme.largeText) Column {
        line(Modifier)
        NextStep(person, stands, moves)
    } else Row(horizontalArrangement = Arrangement.spacedBy(GAP), verticalAlignment = Alignment.CenterVertically) {
        line(Modifier.weight(1f))
        NextStep(person, stands, moves)
    }
}

/** A club of yours. */
@Composable
internal fun ClubLine(club: MyClub, kind: String? = null, open: () -> Unit) =
    OpenRow(club.name, listOfNotNull(kind, ClubWords.members(club.members)), open) { Lead { ClubEmblem(club.look, 40.dp) } }

/** A page of the app. */
@Composable
internal fun PlaceLine(place: SearchPlace, open: () -> Unit) = OpenRow(place.title, listOf("In Book Worms"), open) {
    Lead { Box(Modifier.size(40.dp).background(Theme.colors.surfaceSunken, CircleShape), contentAlignment = Alignment.Center) { TextIcon(place.icon, 20.dp, Theme.colors.accent) } }
}

/** Who wrote it, and when it came out. */
internal val FoundBook.facts: List<String> get() = listOfNotNull(authors.joinToString(), publishedYear?.toString())

/** Its series, and when it came out. */
internal val ComicIssue.facts: List<String> get() = listOfNotNull(seriesName, storeDate ?: publishedYear?.toString())

internal val SearchPlace.icon: Int
    get() = when (this) {
        SearchPlace.Import -> R.drawable.download
        SearchPlace.Settings -> R.drawable.gear
        SearchPlace.Theme -> R.drawable.palette
        SearchPlace.MakeItYours -> R.drawable.sparkles
        SearchPlace.Discover -> R.drawable.discover
        SearchPlace.Awards -> R.drawable.trophy
        SearchPlace.Messages -> R.drawable.comment
        SearchPlace.Notifications -> R.drawable.bell
        SearchPlace.News -> R.drawable.sparkles
        SearchPlace.StartClub -> R.drawable.groups
        SearchPlace.Stats -> R.drawable.chart
        SearchPlace.Goals -> R.drawable.target
        SearchPlace.ClubGoals -> R.drawable.flag
        SearchPlace.Numbers -> R.drawable.numbers
    }
