package live.bookworms.app.book

import androidx.compose.foundation.clickable
import androidx.compose.foundation.gestures.detectTapGestures
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.FlowRow
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.offset
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.material3.Icon
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.key
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.draw.drawBehind
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.hapticfeedback.HapticFeedbackType
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.LocalHapticFeedback
import androidx.compose.ui.res.painterResource
import androidx.compose.ui.semantics.LiveRegionMode
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.liveRegion
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.em
import kotlinx.serialization.Serializable
import live.bookworms.app.R
import live.bookworms.app.data.ClubRead
import live.bookworms.app.data.SavedQuote
import live.bookworms.app.design.Avatar
import live.bookworms.app.design.Beside
import live.bookworms.app.design.Choice
import live.bookworms.app.design.ChoiceMenu
import live.bookworms.app.design.FoldRow
import live.bookworms.app.design.NO_SHARING
import live.bookworms.app.design.Overline
import live.bookworms.app.design.Question
import live.bookworms.app.design.RowDivider
import live.bookworms.app.design.SmallPill
import live.bookworms.app.design.TextButton
import live.bookworms.app.design.Theme
import live.bookworms.app.design.Waiting
import live.bookworms.app.design.copyWords
import live.bookworms.app.design.emptyPlace
import live.bookworms.app.design.shareWords
import live.bookworms.app.library.Notes
import live.bookworms.app.library.Outcome
import live.bookworms.app.share.PictureStudio
import live.bookworms.app.share.SharePictureSheet
import live.bookworms.rules.Moment
import live.bookworms.rules.Quotes
import live.bookworms.rules.WebLinks
import live.bookworms.rules.WordFilter

/** What a book's quotes have open over its page, with all it needs to be there again after Android closed the app. */
@Serializable
internal sealed interface Quoting {
    @Serializable data class New(val pages: Int?, val start: Double?) : Quoting
    @Serializable data class Edit(val quote: SavedQuote, val pages: Int?) : Quoting
    @Serializable data class Picture(val quote: SavedQuote) : Quoting
    @Serializable data class Post(val quote: SavedQuote, val club: ClubRead) : Quoting
    @Serializable data class Delete(val id: String) : Quoting
    @Serializable data class Report(val id: String) : Quoting
}

/** What the row does: ask for them [again], [pin] one or take it off, [say] what didn't work, and [open] something over the page. */
internal class QuoteMoves(val again: () -> Unit, val pin: (SavedQuote) -> Unit, val say: (String) -> Unit, val open: (Quoting) -> Unit)

/**
 * The lines saved from a book: yours, then what friends and clubmates saved up to where you are
 * (BookQuotesRow on the iPhone). What they saved further on is counted, never shown.
 */
@Composable
internal fun QuotesRow(book: BookState, bookId: String, quotes: QuotesState, moves: QuoteMoves) {
    val mine = quotes.mine
    val others = quotes.others
    // Your own copy's pages, or else the catalog's.
    val pages = book.copy?.totalPages ?: book.details?.pageCount
    val value = when {
        !quotes.known -> null
        mine.isNotEmpty() -> "${mine.size} saved"
        others.isNotEmpty() -> "${others.size} from friends"
        else -> "Save a line you love"
    }
    FoldRow(R.drawable.quote, "Quotes", value) {
        if (quotes.failed) Beside(Modifier.fillMaxWidth()) {
            Text("Couldn't load the quotes.", Modifier.semantics { liveRegion = LiveRegionMode.Polite }, color = Theme.colors.inkMuted, style = Theme.callout)
            TextButton("Try again", moves.again, color = Theme.colors.accent, style = Theme.callout.copy(fontWeight = FontWeight.SemiBold))
        } else if (!quotes.known) Waiting("Loading the quotes")
        if (quotes.known && mine.isEmpty()) Text("Keep the lines you love, from any copy. Type, paste or scan one here.", color = Theme.colors.inkMuted, style = Theme.footnote)
        for (quote in mine) key(quote.id) {
            Quote(quote, book, bookId, moves, covers = false) {
                if (quote.percent != null) for (club in quotes.clubs) add(Choice("Post to ${club.clubName}", R.drawable.comment) { moves.open(Quoting.Post(quote, club)) })
                add(Choice("Edit", R.drawable.edit) { moves.open(Quoting.Edit(quote, pages)) })
                if (!quote.onlyMe) add(Choice(if (quote.pinned) "Unpin" else "Pin to profile", if (quote.pinned) R.drawable.unpin else R.drawable.pin) { moves.pin(quote) })
                add(Choice("Delete", R.drawable.remove, danger = true, apart = true) { moves.open(Quoting.Delete(quote.id)) })
            }
        }
        // One of a book you're done with or haven't begun has no place yet.
        SmallPill("Add a quote", { moves.open(Quoting.New(pages, book.copy?.takeIf { it.status == "reading" }?.percent)) }, icon = R.drawable.plus)
        if (others.isNotEmpty() || quotes.locked != null) {
            RowDivider()
            Overline("From your friends and clubs")
            for (quote in others) key(quote.id) {
                Quote(quote, book, bookId, moves, quotes.covers) { add(Choice("Report", R.drawable.flag, apart = true) { moves.open(Quoting.Report(quote.id)) }) }
            }
            quotes.locked?.let { Text(it, color = Theme.colors.inkMuted, style = Theme.footnote) }
        }
    }
}

/** One of them, with its note, whose it is and where it's from. [more] adds what else can be done with it. */
@Composable
private fun Quote(quote: SavedQuote, book: BookState, bookId: String, moves: QuoteMoves, covers: Boolean, more: MutableList<Choice>.() -> Unit) {
    var revealed by rememberSaveable { mutableStateOf(false) }
    if (quote.covered && !revealed) {
        Column(Modifier.fillMaxWidth().emptyPlace(14.dp).padding(12.dp), verticalArrangement = Arrangement.spacedBy(10.dp)) {
            Line {
                Whose(quote)
                Text(Quotes.COVERED, color = Theme.colors.inkMuted, style = Theme.footnote)
            }
            SmallPill("Tap to reveal", { revealed = true })
        }
        return
    }
    val context = LocalContext.current
    val touch = LocalHapticFeedback.current
    val accent = Theme.colors.accent
    var menu by remember { mutableStateOf(false) }
    // Holding it is a second way to its menu.
    Row(
        Modifier.fillMaxWidth().pointerInput(Unit) {
            detectTapGestures(onLongPress = {
                touch.performHapticFeedback(HapticFeedbackType.LongPress)
                menu = true
            })
        }.drawBehind { drawRect(accent, Offset.Zero, Size(2.dp.toPx(), size.height)) }.padding(start = 14.dp),
    ) {
        Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(8.dp)) {
            Text("“${WordFilter.shown(quote.body, covers)}”", color = Theme.colors.ink, style = Theme.display(17).copy(fontWeight = FontWeight.Normal, lineHeight = 1.4.em))
            quote.note?.takeIf { it.isNotBlank() }?.let { Text(WordFilter.shown(it, covers), color = Theme.colors.inkMuted, style = Theme.callout) }
            Line {
                if (!quote.mine) Whose(quote)
                Quotes.placeText(quote.percent, quote.placeLabel)?.let { Text(it, color = Theme.colors.inkMuted, style = Theme.footnote) }
                if (quote.pinned) Tag("Pinned")
                if (quote.onlyMe) Tag("Only me")
            }
        }
        // Its dots stand at the card's edge, beside the first line.
        Box(Modifier.offset(13.dp, (-11).dp)) {
            Box(
                Modifier.size(48.dp).clip(CircleShape).clickable(role = Role.Button) { menu = true }.semantics { contentDescription = "Quote options" },
                contentAlignment = Alignment.Center,
            ) { Icon(painterResource(R.drawable.more), null, Modifier.size(22.dp), tint = Theme.colors.inkMuted) }
            ChoiceMenu(menu, { menu = false }, buildList {
                add(Choice("Share", R.drawable.share) { if (!context.shareWords(Quotes.shareText(quote.body, book.title, book.authors, WebLinks.book(bookId)))) moves.say(NO_SHARING) })
                add(Choice("Share as picture", R.drawable.picture) { moves.open(Quoting.Picture(quote)) })
                add(Choice("Copy", R.drawable.copy) { context.copyWords(Quotes.shareText(quote.body, book.title, book.authors)) })
                more()
            })
        }
    }
}

/** Small things on a line, and on the next when they don't fit. */
@Composable
private fun Line(content: @Composable () -> Unit) = FlowRow(horizontalArrangement = Arrangement.spacedBy(8.dp), verticalArrangement = Arrangement.spacedBy(6.dp), itemVerticalAlignment = Alignment.CenterVertically) { content() }

@Composable
private fun Whose(quote: SavedQuote) {
    val name = quote.displayName ?: "A reader"
    Row(horizontalArrangement = Arrangement.spacedBy(6.dp), verticalAlignment = Alignment.CenterVertically) {
        Avatar(quote.avatarUrl, name, Modifier.size(20.dp))
        Text(name, color = Theme.colors.inkMuted, style = Theme.footnote.copy(fontWeight = FontWeight.SemiBold))
    }
}

/** What [quoting] opened. [run] does a change, and says when it didn't happen. */
@Composable
internal fun QuotingSheet(quoting: Quoting, model: BookModel, book: BookState, studio: PictureStudio, notes: Notes, run: (suspend () -> Outcome) -> Unit, close: () -> Unit) = when (quoting) {
    is Quoting.New -> QuoteSheet(null, book.title, quoting.pages, quoting.start, model::chapters, { model.quotes.save(null, it) }, notes::show, close)
    is Quoting.Edit -> QuoteSheet(quoting.quote, book.title, quoting.pages, null, model::chapters, { model.quotes.save(quoting.quote.id, it) }, notes::show, close)
    is Quoting.Picture -> SharePictureSheet(Moment.Quote(quoting.quote.body, book.title, book.authors.firstOrNull(), book.coverUrl, model.bookId), studio, close = close)
    is Quoting.Report -> ReportSheet("Report quote", { reason, details -> model.quotes.report(quoting.id, reason, details) }, close)
    is Quoting.Delete -> Question("Delete this quote?", "Delete", { run { model.quotes.delete(quoting.id) } }, close = close)
    is Quoting.Post -> {
        val place = Quotes.placeText(quoting.quote.percent, quoting.quote.placeLabel)?.let { " at $it" }.orEmpty()
        Question(
            "Post this quote to ${quoting.club.clubName}?", "Post",
            {
                run {
                    notes.show("Posting to ${quoting.club.clubName}…")
                    model.quotes.post(quoting.quote, quoting.club).also {
                        if (it == Outcome.Saved) notes.show("Posted to ${quoting.club.clubName}.") else if (it is Outcome.Failed) notes.clear()
                    }
                }
            },
            "It goes in the club's discussion$place, with your note. Members who haven't read that far won't see it.", danger = false, close = close,
        )
    }
}
