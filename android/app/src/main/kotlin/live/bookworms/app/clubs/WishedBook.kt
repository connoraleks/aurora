package live.bookworms.app.clubs

import androidx.compose.foundation.combinedClickable
import androidx.compose.foundation.indication
import androidx.compose.foundation.interaction.MutableInteractionSource
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.BoxWithConstraints
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.Text
import androidx.compose.material3.ripple
import androidx.compose.runtime.Composable
import androidx.compose.runtime.remember
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.clearAndSetSemantics
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.semantics.text
import androidx.compose.ui.text.AnnotatedString
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.rememberTextMeasurer
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import live.bookworms.app.data.Club
import live.bookworms.app.data.Wish
import live.bookworms.app.design.BookCover
import live.bookworms.app.design.Theme
import live.bookworms.app.library.Held
import live.bookworms.rules.Words

private const val FACES = 5

/**
 * A book some of a club want, with who does (WishedBookRow on the iPhone), out of so many [lists].
 * [place] is its number in a list of them. Holding it is for a copy of yours. Where it can't be [open]ed it only says what it is.
 */
@Composable
internal fun WishedBook(wish: Wish, club: Club, lists: Int, modifier: Modifier = Modifier, place: Int? = null, open: ((bookId: String) -> Unit)?) = Held(wish.book.id, modifier) { hold ->
    val book = wish.book
    val touches = remember { MutableInteractionSource() }
    val tag = if (wish.inClub) "Club book" else if (wish.nominated) "Nominated" else null
    // A touch has round corners, and the cover's shadow isn't cut off by them.
    Box {
        Box(Modifier.matchParentSize().clip(RoundedCornerShape(12.dp)).indication(touches, ripple()))
        Row(
            Modifier.fillMaxWidth().then(
                if (open == null) Modifier.semantics(mergeDescendants = true) {} else Modifier.combinedClickable(touches, null, role = Role.Button, onLongClickLabel = hold?.says, onLongClick = hold?.act) { open(book.id) },
            ).heightIn(min = 48.dp).padding(vertical = 8.dp),
            horizontalArrangement = Arrangement.spacedBy(12.dp), verticalAlignment = Alignment.CenterVertically,
        ) {
            if (place != null) Text("$place", Modifier.widthIn(min = 18.dp), color = Theme.colors.inkMuted, style = Theme.footnote.copy(fontFeatureSettings = "tnum"))
            // The words beside it say what it is.
            Box(Modifier.clearAndSetSemantics {}) { BookCover(book.title, book.authors.firstOrNull(), book.coverUrl, Modifier.width(40.dp), small = true) }
            Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(4.dp)) {
                Text(book.title, maxLines = 2, overflow = TextOverflow.Ellipsis, style = Theme.callout.copy(fontWeight = FontWeight.SemiBold))
                if (book.authors.isNotEmpty()) Text(book.authors.joinToString(), color = Theme.colors.inkMuted, maxLines = 1, overflow = TextOverflow.Ellipsis, style = Theme.footnote)
                WhoWants(wish, club, lists)
                if (tag != null && Theme.largeText) ClubTag(tag, strong = !wish.inClub)
            }
            if (tag != null && !Theme.largeText) ClubTag(tag, strong = !wish.inClub)
        }
    }
}

/** "2 of 3 · Sam, Priya", by their first names so every row reads the same, and only how many where those don't fit: the faces say who. TalkBack hears their whole names. */
@Composable
private fun WhoWants(wish: Wish, club: Club, lists: Int) = Row(horizontalArrangement = Arrangement.spacedBy(6.dp), verticalAlignment = Alignment.CenterVertically) {
    val who = wish.wantedBy.mapNotNull { id -> club.members.find { it.userId == id } }
    // The lists couldn't be asked for, or are older than the books.
    val count = if (lists < who.size) Words.counted(who.size, "list") else "${who.size} of $lists"
    Faces(who.take(FACES), (-6).dp)
    BoxWithConstraints {
        val style = Theme.footnote
        val named = "$count · ${who.joinToString { Words.firstName(it.name) }}"
        val fits = rememberTextMeasurer().measure(named, style, maxLines = 1, softWrap = false).size.width <= constraints.maxWidth
        Text(if (fits) named else count, Modifier.clearAndSetSemantics { text = AnnotatedString("$count · ${who.joinToString { it.name }}") }, color = Theme.colors.inkMuted, maxLines = 1, style = style)
    }
}
