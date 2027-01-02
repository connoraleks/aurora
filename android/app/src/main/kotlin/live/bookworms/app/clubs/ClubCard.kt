package live.bookworms.app.clubs

import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.combinedClickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.offset
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.clearAndSetSemantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import java.time.ZoneId
import live.bookworms.app.R
import live.bookworms.app.data.ClubCard
import live.bookworms.app.data.MyClub
import live.bookworms.app.data.ShelfRow
import live.bookworms.app.design.Beside
import live.bookworms.app.design.BookCover
import live.bookworms.app.design.Chevron
import live.bookworms.app.design.Choice
import live.bookworms.app.design.GlassPanel
import live.bookworms.app.design.Overline
import live.bookworms.app.design.ProgressLine
import live.bookworms.app.design.SmallPill
import live.bookworms.app.design.Theme
import live.bookworms.app.design.reaching
import live.bookworms.app.design.seen
import live.bookworms.app.home.PanelShape
import live.bookworms.app.library.BookMenu
import live.bookworms.app.library.HeldFor
import live.bookworms.app.library.LocalBookMenu
import live.bookworms.app.library.MoreButton
import live.bookworms.app.library.Outcome
import live.bookworms.rules.ClubRole
import live.bookworms.rules.ClubWords
import live.bookworms.rules.MeetingTimes
import live.bookworms.rules.SpaceBook

/** Where what's about a club leads. [club] and [people] take its id, [person] a username. [all] is every club of yours. [start] and [join] get you into one, [invite] others into this one, and [settings] look after it, or get you out. [reports] is what its members reported. [books] are all of its books, [choose] picks one to read now or next, and [past] adds what it read before. [talk] is what the club says about one of them, by its id there. [meetings] are all the times it meets, and [meeting] is one of them. [polls] is what it asks itself, [vote] how it picks its next book, [library] where its books stand, and [goal] what it reads toward this year. [decorate] is for its room, [card] is its picture to share, and [switches] are in its settings. [chat] is where everybody talks: its conversation, or without one whichever it turns out to be. [read] puts a book in your library, as one you're reading. */
class ClubDoors(
    val club: (String) -> Unit, val people: (String) -> Unit, val book: (String) -> Unit, val person: (String) -> Unit,
    val all: () -> Unit, val start: () -> Unit, val join: () -> Unit, val invite: (String) -> Unit, val settings: (String) -> Unit, val reports: (String) -> Unit,
    val books: (String) -> Unit, val choose: (clubId: String, now: Boolean) -> Unit, val past: (String) -> Unit, val talk: (clubId: String, clubBookId: String) -> Unit,
    val meetings: (String) -> Unit, val meeting: (clubId: String, meetingId: String) -> Unit,
    val wishlists: (String) -> Unit, val polls: (String) -> Unit, val vote: (String) -> Unit, val library: (String) -> Unit, val goal: (String) -> Unit, val decorate: (String) -> Unit, val card: (String) -> Unit, val switches: (String) -> Unit, val chat: (clubId: String, conversation: String?) -> Unit, val read: suspend (SpaceBook) -> Outcome,
)

/** Your copy of the club's book, and how far you are in it: your library says it once [books] is in, so a log moves the card at once. */
private class Yours(card: ClubCard?, books: List<ShelfRow>?) {
    val row = books?.find { it.bookId == card?.book?.id }

    /** Null when it isn't in your library. */
    val percent: Double? = if (books == null) card?.mine else row?.let { if (it.status == "finished") 100.0 else it.percent }
}

/**
 * A club of yours: what it reads, where you all are in it, and what's new (ClubCardView on the
 * iPhone). A tap opens it. [card] is null while nobody knows what it's up to, [books] while your
 * library isn't in.
 */
@Composable
internal fun ClubPanel(club: MyClub, card: ClubCard?, books: List<ShelfRow>?, doors: ClubDoors, modifier: Modifier = Modifier) {
    val yours = Yours(card, books)
    val choices: BookMenu.() -> List<Choice> = { about(club, card, yours, doors) }
    val menu = LocalBookMenu.current
    HeldFor(menu?.let { { it.choices() } }, modifier) { hold ->
        GlassPanel(Modifier.fillMaxWidth().clip(PanelShape).combinedClickable(onClickLabel = "Open club", onLongClickLabel = hold?.says, onLongClick = hold?.act) { doors.club(club.id) }, padding = 18.dp) {
            val last = @Composable { line: @Composable () -> Unit ->
                // The ⋯ reaches into the space around the line.
                Row(Modifier.reaching(), verticalAlignment = Alignment.CenterVertically) {
                    Box(Modifier.weight(1f).seen()) { line() }
                    MoreButton("More options for ${club.name}", Modifier.offset(x = 12.dp), choices = choices)
                }
            }
            val book = card?.book
            if (book != null) Reading(club, card, book, yours.percent, doors, last) else NoBook(club, card, doors, last)
        }
    }
}

private fun BookMenu.about(club: MyClub, card: ClubCard?, yours: Yours, doors: ClubDoors) = buildList {
    val book = card?.book
    add(Choice("View club", R.drawable.groups) { doors.club(club.id) })
    if (book != null) add(Choice("View book", R.drawable.book) { doors.book(book.id) })
    card?.talk?.let { add(Choice("Discussion", R.drawable.comment) { doors.talk(club.id, it) }) }
    card?.round?.let { add(Choice(ClubWords.roundAction(it.voting), R.drawable.vote) { doors.vote(club.id) }) }
    card?.meeting?.let { add(Choice("Next meeting", R.drawable.calendar) { doors.meeting(club.id, it.id) }) }
    if (club.role.isAdmin) add(Choice("Invite people", R.drawable.person_add) { doors.invite(club.id) })
    if (book == null) return@buildList
    if (yours.percent == null) {
        add(Choice("Start reading", R.drawable.plus, apart = true) { does { doors.read(book) } })
    } else if (yours.percent < 100 && yours.row != null) {
        add(logging(yours.row, apart = true))
    }
}

/** The place in the club of the book that's being talked about. */
private val ClubCard.talk get() = clubBookId.takeIf { book != null }

@Composable
private fun Reading(club: MyClub, card: ClubCard, book: SpaceBook, mine: Double?, doors: ClubDoors, last: @Composable (@Composable () -> Unit) -> Unit) = Column(verticalArrangement = Arrangement.spacedBy(14.dp)) {
    val large = Theme.largeText
    // "Reading …" says its title.
    val cover = @Composable { Box(Modifier.clearAndSetSemantics {}) { BookCover(book.title, book.authors.firstOrNull(), book.coverUrl, Modifier.width(56.dp), small = true) } }
    val words = @Composable { room: Modifier ->
        Column(room, verticalArrangement = Arrangement.spacedBy(4.dp)) {
            Name(club)
            Text("Reading ${book.title}", color = Theme.colors.inkMuted, maxLines = if (large) 5 else 2, overflow = TextOverflow.Ellipsis, style = Theme.footnote)
            NextOne(card)
        }
    }
    if (large) {
        cover()
        words(Modifier)
    } else {
        Row(horizontalArrangement = Arrangement.spacedBy(14.dp)) {
            cover()
            words(Modifier.weight(1f))
        }
    }
    Column {
        Beside(Modifier.fillMaxWidth(), under = 2.dp) {
            Text(ClubWords.yours(mine), style = Theme.footnote.copy(fontWeight = FontWeight.Medium))
            ClubWords.average(card.average, card.readers)?.let { Text(it, color = Theme.colors.inkMuted, style = Theme.footnote) }
        }
        ProgressLine(mine ?: 0.0, Modifier.padding(top = 8.dp), height = 5.dp)
        Spacer(Modifier.height(14.dp))
        last {
            Beside(Modifier.fillMaxWidth(), under = 0.dp) {
                News(card.newComments)
                card.talk?.let { SmallPill("Discussion", { doors.talk(club.id, it) }) }
            }
        }
    }
}

@Composable
private fun NoBook(club: MyClub, card: ClubCard?, doors: ClubDoors, last: @Composable (@Composable () -> Unit) -> Unit) = Column(verticalArrangement = Arrangement.spacedBy(6.dp)) {
    // Without an answer nobody knows whether it has one.
    if (card != null) Overline("No book yet")
    Name(club)
    val members = ClubWords.members(club.members)
    if (card == null) return@Column last { Text(members, color = Theme.colors.inkMuted, style = Theme.footnote) }
    Text(card.round?.let { ClubWords.round(it.voting, it.nominations) } ?: "Nothing picked yet. $members.", color = Theme.colors.inkMuted, style = Theme.footnote)
    last {
        Beside(Modifier.fillMaxWidth(), under = 0.dp) {
            NextOne(card)
            card.round?.let { SmallPill(ClubWords.roundAction(it.voting), { doors.vote(club.id) }, strong = true) }
        }
    }
}

/** With its emblem, small, and what you are in it. */
@Composable
private fun Name(club: MyClub) {
    val large = Theme.largeText
    val name = @Composable { room: Modifier ->
        Row(room, horizontalArrangement = Arrangement.spacedBy(8.dp), verticalAlignment = Alignment.CenterVertically) {
            ClubEmblem(club.look, (28.dp * LocalDensity.current.fontScale).coerceAtMost(40.dp))
            Text(club.name, maxLines = if (large) 4 else 2, overflow = TextOverflow.Ellipsis, style = Theme.display(20))
        }
    }
    if (large) {
        name(Modifier)
        RoleTag(club.role)
    } else {
        Row(horizontalArrangement = Arrangement.spacedBy(8.dp), verticalAlignment = Alignment.CenterVertically) {
            name(Modifier.weight(1f))
            RoleTag(club.role)
        }
    }
}

/** Over what's the club's: its name, and the way to its page. */
@Composable
internal fun ClubNameLink(name: String, open: () -> Unit) = Box(Modifier.reaching().clickable(onClickLabel = "Open club", role = Role.Button, onClick = open).heightIn(min = 48.dp), contentAlignment = Alignment.CenterStart) {
    Row(Modifier.seen(), horizontalArrangement = Arrangement.spacedBy(4.dp), verticalAlignment = Alignment.CenterVertically) {
        Box(Modifier.weight(1f, fill = false)) { Overline(name) }
        Chevron()
    }
}

/** What somebody is in a club, when they're more than a member. */
@Composable
internal fun RoleTag(role: ClubRole) = role.label?.let { ClubTag(it, strong = role == ClubRole.Owner) } ?: Unit

@Composable
internal fun ClubTag(label: String, strong: Boolean, lines: Int = 1) = Text(
    label, Modifier.background(if (strong) Theme.colors.accentSoft else Theme.colors.surfaceSunken, CircleShape).padding(horizontal = 9.dp, vertical = 3.dp),
    color = if (strong) Theme.colors.accent else Theme.colors.inkMuted, maxLines = lines, style = Theme.footnote.copy(fontWeight = FontWeight.Medium),
)

@Composable
private fun NextOne(card: ClubCard) = Text(card.meeting?.let { "Next meeting ${MeetingTimes.text(it.at, ZoneId.systemDefault().id)}" } ?: "No meeting scheduled", color = Theme.colors.inkMuted, style = Theme.footnote)

/** What was said since you were there last. */
@Composable
private fun News(comments: Int) = Row(horizontalArrangement = Arrangement.spacedBy(7.dp), verticalAlignment = Alignment.CenterVertically) {
    if (comments > 0) Box(Modifier.size(8.dp).background(Theme.colors.accent, CircleShape))
    Text(ClubWords.newComments(comments), color = if (comments > 0) Theme.colors.accent else Theme.colors.inkMuted, style = if (comments > 0) Theme.footnote.copy(fontWeight = FontWeight.SemiBold) else Theme.footnote)
}
