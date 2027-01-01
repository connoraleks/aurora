package live.bookworms.app.home

import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.heightIn
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.clearAndSetSemantics
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.lifecycle.ViewModel
import java.time.ZoneId
import kotlinx.coroutines.async
import kotlinx.coroutines.coroutineScope
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.sync.Mutex
import kotlinx.coroutines.sync.withLock
import live.bookworms.app.clubs.RaceLine
import live.bookworms.app.clubs.RacingFace
import live.bookworms.app.clubs.YourClubs
import live.bookworms.app.clubs.withYours
import live.bookworms.app.data.Backend
import live.bookworms.app.data.BackendError
import live.bookworms.app.data.Me
import live.bookworms.app.data.ShelfRow
import live.bookworms.app.design.Theme
import live.bookworms.app.design.reaching
import live.bookworms.app.design.seen
import live.bookworms.rules.BookPerson
import live.bookworms.rules.ClubBooks
import live.bookworms.rules.ClubOn
import live.bookworms.rules.ClubPlace
import live.bookworms.rules.Race

/** What's known of a club's book: where everyone is, who they are by their ids, and the day it's to be finished by. [places] are null when they couldn't be asked. */
class BookClub(val clubBookId: String, val places: List<ClubPlace>?, val people: Map<String, BookPerson>, val finishBy: String?)

/** The club that reads the book on Home's first card, as far as that card tells of it. */
class CardClubs(private val backend: Backend, internal val userId: String) : ViewModel() {
    private val asked = MutableStateFlow<BookClub?>(null)
    val now: StateFlow<BookClub?> = asked.asStateFlow()

    /** One question at a time, so an older answer never comes in after a newer one. */
    private val turn = Mutex()

    /** What can't be asked stays as it was. */
    suspend fun load(on: ClubOn) = turn.withLock {
        val id = on.clubBookId ?: return@withLock
        val book = on.bookId ?: return@withLock
        val before = asked.value?.takeIf { it.clubBookId == id }
        asked.value = coroutineScope {
            val places = async { tried(before?.places) { backend.clubPlaces(id) } }
            val people = async { tried(before?.people) { backend.bookPeople(book).associateBy { it.id } } }
            // Only a club that doesn't meet goes by its day.
            val day = if (on.meetingAt == null) tried(before?.finishBy) { backend.clubFinishDay(id) } else null
            BookClub(id, places.await(), people.await().orEmpty(), day)
        }
    }

    private suspend fun <T> tried(before: T?, ask: suspend () -> T?): T? = try {
        ask()
    } catch (_: BackendError) {
        before
    }
}

/** The one of your clubs that's on this book now. */
internal fun YourClubs.on(bookId: String): ClubOn? =
    ClubBooks.reading(bookId, clubs.mapNotNull { cards[it.id] }.map { ClubOn(it.clubId, it.book?.id, it.clubBookId, it.meeting?.at, it.readers) })

/** Where everyone is in the book, with you as your copy [mine] says, and what the club is heading for (BookCardClubView on the iPhone). It leads to the club. */
@Composable
internal fun CardClub(on: ClubOn, name: String, known: BookClub, mine: ShelfRow, me: String, you: Me?, today: String, open: () -> Unit) {
    val line = ClubBooks.cardLine(name, on.meetingAt, known.finishBy, today, ZoneId.systemDefault())
    val rows = known.places?.withYours(me, mine).orEmpty().map { Race.Row(it.userId, it.percent, finished = it.finished) }.takeIf { it.size > 1 }
    val nameOf = { id: String -> if (id == me) "You" else known.people[id]?.name ?: "A clubmate" }
    val says = listOfNotNull(rows?.let { Race.spoken(it, me, nameOf) }, line).joinToString(". ")
    val large = Theme.largeText
    Box(
        Modifier.reaching().fillMaxWidth().clickable(onClickLabel = "Open the club", role = Role.Button, onClick = open).heightIn(min = 48.dp).semantics { contentDescription = says }, contentAlignment = Alignment.CenterStart,
    ) {
        Column(Modifier.seen().clearAndSetSemantics {}) {
            if (rows != null) RaceLine(rows, me, says, { id -> if (id == me) RacingFace(you?.avatarUrl, you?.displayName ?: "You", yours = true) else RacingFace(known.people[id]?.avatarUrl, known.people[id]?.name ?: "?", yours = false) }, /* Your own bar is right under it. */ filled = false)
            Text(line, color = Theme.colors.inkMuted, maxLines = if (large) 3 else 2, overflow = TextOverflow.Ellipsis, style = Theme.footnote)
        }
    }
}
