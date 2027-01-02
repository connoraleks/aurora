package live.bookworms.app.book

import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.size
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.key
import androidx.compose.runtime.setValue
import androidx.compose.ui.Modifier
import androidx.compose.ui.semantics.LiveRegionMode
import androidx.compose.ui.semantics.liveRegion
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import kotlinx.serialization.Serializable
import live.bookworms.app.R
import live.bookworms.app.data.ChapterLists
import live.bookworms.app.data.ClubRead
import live.bookworms.app.data.SavedQuote
import live.bookworms.app.design.Beside
import live.bookworms.app.design.Choice
import live.bookworms.app.design.FoldRow
import live.bookworms.app.design.Overline
import live.bookworms.app.design.Question
import live.bookworms.app.design.RowDivider
import live.bookworms.app.design.SmallPill
import live.bookworms.app.design.TextButton
import live.bookworms.app.design.Theme
import live.bookworms.app.design.Waiting
import live.bookworms.app.library.Notes
import live.bookworms.app.library.Outcome
import live.bookworms.app.share.PictureStudio
import live.bookworms.app.share.SharePictureSheet
import live.bookworms.rules.Moment
import live.bookworms.rules.Quotes
import live.bookworms.rules.SpaceBook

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

/** What [bookId] is to a line that was saved from it. */
internal fun BookState.asSpaceBook(bookId: String) = SpaceBook(bookId, title, authors, coverUrl)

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
    val of = book.asSpaceBook(bookId)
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
            QuoteLine(quote, of, covers = false, moves.say, { moves.open(Quoting.Picture(quote)) }) {
                if (quote.percent != null) for (club in quotes.clubs) add(Choice("Post to ${club.clubName}", R.drawable.comment) { moves.open(Quoting.Post(quote, club)) })
                forYours(quote, { moves.open(Quoting.Edit(quote, pages)) }, { moves.pin(quote) }, { moves.open(Quoting.Delete(quote.id)) })
            }
        }
        // One of a book you're done with or haven't begun has no place yet.
        SmallPill("Add a quote", { moves.open(Quoting.New(pages, book.copy?.takeIf { it.status == "reading" }?.percent)) }, icon = R.drawable.plus)
        if (others.isNotEmpty() || quotes.locked != null) {
            RowDivider()
            Overline("From your friends and clubs")
            for (quote in others) key(quote.id) {
                QuoteLine(quote, of, quotes.covers, moves.say, { moves.open(Quoting.Picture(quote)) }) { add(Choice("Report", R.drawable.flag, apart = true) { moves.open(Quoting.Report(quote.id)) }) }
            }
            quotes.locked?.let { Text(it, color = Theme.colors.inkMuted, style = Theme.footnote) }
        }
    }
}

/** What [quoting] opened, about a line from [book]. [run] does a change, and says when it didn't happen, and [saved] comes after one was written. */
@Composable
internal fun QuotingSheet(
    quoting: Quoting, book: SpaceBook, quotes: () -> SavedQuotes, chapters: suspend () -> ChapterLists, studio: PictureStudio, notes: Notes, run: (suspend () -> Outcome) -> Unit, saved: () -> Unit = {}, close: () -> Unit,
) = when (quoting) {
    is Quoting.New -> QuoteSheet(null, book.title, quoting.pages, quoting.start, chapters, { new -> quotes().save(null, new).also { if (it == Outcome.Saved) saved() } }, notes::show, close)
    is Quoting.Edit -> QuoteSheet(quoting.quote, book.title, quoting.pages, null, chapters, { new -> quotes().save(quoting.quote.id, new).also { if (it == Outcome.Saved) saved() } }, notes::show, close)
    is Quoting.Picture -> SharePictureSheet(Moment.Quote(quoting.quote.body, book.title, book.authors.firstOrNull(), book.coverUrl, book.id), studio, close = close)
    is Quoting.Report -> ReportSheet("Report quote", { reason, details -> quotes().report(quoting.id, reason, details) }, close = close)
    is Quoting.Delete -> Question("Delete this quote?", "Delete", { run { quotes().delete(quoting.id) } }, close = close)
    is Quoting.Post -> {
        val place = Quotes.placeText(quoting.quote.percent, quoting.quote.placeLabel)?.let { " at $it" }.orEmpty()
        Question(
            "Post this quote to ${quoting.club.clubName}?", "Post",
            {
                run {
                    notes.show("Posting to ${quoting.club.clubName}…")
                    quotes().post(quoting.quote, quoting.club).also {
                        if (it == Outcome.Saved) notes.show("Posted to ${quoting.club.clubName}.") else if (it is Outcome.Failed) notes.clear()
                    }
                }
            },
            "It goes in the club's discussion$place, with your note. Members who haven't read that far won't see it.", danger = false, close = close,
        )
    }
}
