package live.bookworms.app.clubs

import androidx.compose.foundation.ScrollState
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.combinedClickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.Icon
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberUpdatedState
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.hapticfeedback.HapticFeedbackType
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.platform.LocalHapticFeedback
import androidx.compose.ui.res.painterResource
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.clearAndSetSemantics
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.semantics.text
import androidx.compose.ui.text.AnnotatedString
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import live.bookworms.app.R
import live.bookworms.app.data.RoundDetail
import live.bookworms.app.data.RoundsBackend
import live.bookworms.app.design.Arranged
import live.bookworms.app.design.BookCover
import live.bookworms.app.design.EvenGrid
import live.bookworms.app.design.Hint
import live.bookworms.app.design.PillButton
import live.bookworms.app.design.PillKind
import live.bookworms.app.design.Theme
import live.bookworms.app.design.emptyPlace
import live.bookworms.app.discover.SmallPrint
import live.bookworms.app.finish.staysStill
import live.bookworms.app.library.Held
import live.bookworms.app.library.says
import live.bookworms.app.search.authors
import live.bookworms.rules.BookVote
import live.bookworms.rules.SpaceBook

/**
 * Your vote while it's open (BallotView on the iPhone): a tap on a book puts it next, and those in the
 * order are dragged. Nothing counts until it's [cast]. What moved is [said]. [keep] goes back to the vote that was sent before.
 */
@Composable
internal fun Ballot(
    open: RoundDetail, vote: KnownVote, voted: Boolean, scroll: ScrollState, busy: Boolean, book: (String) -> Unit, arrange: (List<String>) -> Unit, said: (String) -> Unit, cast: () -> Unit, keep: () -> Unit,
) {
    val byId = open.nominations.associateBy { it.id }
    val order by rememberUpdatedState(vote.order)
    val left = open.nominations.filter { it.id !in vote.order }
    val full = vote.order.size >= RoundsBackend.MOST_RANKED
    val feel = LocalHapticFeedback.current
    fun title(id: String) = byId[id]?.book?.title.orEmpty()
    fun placed(id: String, at: Int) = said("${title(id)}, place ${at + 1}")
    if (order.isNotEmpty()) Box(Modifier.fillMaxWidth().background(Theme.colors.surfaceSunken, RoundedCornerShape(14.dp)).border(1.dp, Theme.colors.line, RoundedCornerShape(14.dp))) {
        Arranged(
            { order }, ::title, scroll, arrange, enabled = !busy, open = { byId[it]?.let { one -> book(one.book.id) } }, moved = ::placed,
            end = { id ->
                Box(Modifier.size(48.dp).clip(CircleShape).clickable(!busy, role = Role.Button) {
                    arrange(order - id)
                    said("${title(id)} left out")
                }.semantics { contentDescription = "Leave out ${title(id)}" }, contentAlignment = Alignment.Center) { Icon(painterResource(R.drawable.close), null, Modifier.size(20.dp), tint = Theme.colors.inkMuted) }
            },
        ) { at, id -> byId[id]?.let { Ranked(at, it.book) } }
    }
    if (left.isNotEmpty()) {
        // What the next tap fills.
        if (full) Hint("A vote holds ${RoundsBackend.MOST_RANKED} books. Leave one out to add another.")
        else Row(Modifier.fillMaxWidth().padding(start = 16.dp).clearAndSetSemantics { text = AnnotatedString(BookVote.nextPlace(order.size)) }, horizontalArrangement = Arrangement.spacedBy(12.dp), verticalAlignment = Alignment.CenterVertically) {
            PlaceNumber(order.size)
            Box(Modifier.weight(1f).heightIn(min = 88.dp).emptyPlace(14.dp).padding(8.dp), contentAlignment = Alignment.Center) { Text(BookVote.nextPlace(order.size), color = Theme.colors.inkMuted, textAlign = TextAlign.Center, style = Theme.footnote) }
        }
        Text(BookVote.trayTitle(order.size), Modifier.semantics { heading() }, color = Theme.colors.inkMuted, style = Theme.footnote.copy(fontWeight = FontWeight.SemiBold))
        val least = if (Theme.largeText) 130.dp else 84.dp
        EvenGrid(left, { ((it + 14.dp) / (least + 14.dp)).toInt().coerceAtLeast(1) }, { it.id }, gap = 14.dp, under = 16.dp, most = least + 28.dp) { one ->
            Waits(one.book, order.size + 1, !busy && !full) {
                feel.performHapticFeedback(HapticFeedbackType.SegmentTick)
                placed(one.id, order.size)
                arrange(order + one.id)
            }
        }
    }
    Column(verticalArrangement = Arrangement.spacedBy(10.dp)) {
        PillButton(if (voted) "Save my new order" else "Cast my vote", cast, Modifier.fillMaxWidth(), enabled = !busy && order.isNotEmpty() && (!voted || vote.unsent))
        if (voted) PillButton("Keep my vote as it was", keep, Modifier.fillMaxWidth(), kind = PillKind.Secondary, enabled = !busy)
        if (vote.unsent) SmallPrint(BookVote.unsentLine(voted))
        if (!voted) SmallPrint("${BookVote.votedLine(open.votesIn, vote.everyone)} ${BookVote.CAN_CHANGE}")
    }
}

@Composable
private fun PlaceNumber(at: Int) = Text("${at + 1}", Modifier.widthIn(min = with(LocalDensity.current) { 16.sp.toDp() }), color = if (at == 0) Theme.colors.accent else Theme.colors.inkMuted, style = Theme.display(22))

@Composable
private fun Ranked(at: Int, book: SpaceBook) {
    val which = @Composable {
        PlaceNumber(at)
        Box(Modifier.clearAndSetSemantics {}) { BookCover(book.title, book.authors.firstOrNull(), book.coverUrl, Modifier.width(48.dp)) }
    }
    // Large words get the row's whole width.
    if (Theme.largeText) Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
        Row(horizontalArrangement = Arrangement.spacedBy(12.dp), verticalAlignment = Alignment.CenterVertically) { which() }
        TitleAndAuthor(book)
    } else Row(horizontalArrangement = Arrangement.spacedBy(12.dp), verticalAlignment = Alignment.CenterVertically) {
        which()
        TitleAndAuthor(book, Modifier.weight(1f))
    }
}

/** A book that isn't in the order. A tap puts it in this [place], and holding it is for a copy of yours. */
@Composable
private fun Waits(book: SpaceBook, place: Int, enabled: Boolean, put: () -> Unit) = Held(book.id) { hold ->
    Column(
        Modifier.combinedClickable(enabled, role = Role.Button, onLongClickLabel = hold?.says, onLongClick = hold?.act, onClick = put).semantics { contentDescription = "Put ${book.title} in place $place" },
        verticalArrangement = Arrangement.spacedBy(8.dp),
    ) {
        Box(Modifier.clearAndSetSemantics {}) { BookCover(book.title, book.authors.firstOrNull(), book.coverUrl, Modifier.fillMaxWidth()) }
        TitleAndAuthor(book)
    }
}

@Composable
private fun TitleAndAuthor(book: SpaceBook, modifier: Modifier = Modifier) = Column(modifier, verticalArrangement = Arrangement.spacedBy(2.dp)) {
    Text(book.title, maxLines = if (Theme.largeText) 4 else 2, overflow = TextOverflow.Ellipsis, style = Theme.callout.copy(fontWeight = FontWeight.SemiBold))
    if (book.authors.isNotEmpty()) Text(book.authors.joinToString(), color = Theme.colors.inkMuted, maxLines = if (Theme.largeText) 2 else 1, overflow = TextOverflow.Ellipsis, style = Theme.footnote)
}

/** When your vote turns from the ballot to what was sent, or back, the page starts from its top again. */
@Composable
internal fun Turned(isIn: Boolean, scroll: ScrollState, turned: () -> Unit) {
    var was by remember { mutableStateOf(isIn) }
    val still = staysStill()
    LaunchedEffect(isIn) {
        if (isIn == was) return@LaunchedEffect
        was = isIn
        turned()
        if (still) scroll.scrollTo(0) else scroll.animateScrollTo(0)
    }
}
