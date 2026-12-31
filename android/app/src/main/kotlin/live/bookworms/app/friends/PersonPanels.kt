package live.bookworms.app.friends

import androidx.compose.runtime.Composable
import androidx.compose.ui.unit.Dp
import live.bookworms.app.data.Someone
import live.bookworms.app.data.TheirReading
import live.bookworms.app.library.Layout
import live.bookworms.rules.FavoriteBooks
import live.bookworms.rules.NumbersTeaser
import live.bookworms.rules.Panel
import live.bookworms.rules.StackRef
import live.bookworms.rules.Trophy
import live.bookworms.rules.Words

/** One thing that stands on a page. It's told how wide the page is. */
internal class PagePart(val key: String, val content: @Composable (width: Dp) -> Unit)

/**
 * What somebody put on their page, in their order: [before] their [bookcase] and [after] it. What they
 * hid isn't here, and neither is a panel with nothing in it. [mine] is there on your own page: what's on it can be changed where it stands, an empty Top 8 and
 * empty favorites say what they're for, and you can [share] your portrait. A [stamp] of theirs is shown up close. There's a [guestbook] when it's for you to see. [showShelf] opens one of their shelves in the bookcase.
 */
internal class PersonPanels(
    private val who: Someone, private val reading: TheirReading?, private val books: FavoriteBooks, private val numbers: NumbersTeaser?, private val trophies: List<Trophy>?, private val covers: Boolean, private val photos: AuthorPhotos,
    private val doors: PersonDoors, private val layout: Layout, private val quoting: PageQuoteMoves, private val mine: OwnPage?, private val report: () -> Unit, private val share: () -> Unit, private val stamp: (Trophy) -> Unit, private val guestbook: (@Composable () -> Unit)?, private val showShelf: (id: String) -> Unit,
) {
    private val visible = who.space.panels.visible
    val bookcase = Panel.Bookcase in visible

    private val parts = visible.associateWith(::part)
    val before = visible.takeWhile { it != Panel.Bookcase }.mapNotNull(parts::get)
    val after = visible.dropWhile { it != Panel.Bookcase }.mapNotNull(parts::get)

    /** Whether a shelf or a series can be opened among their books further down. */
    private val leads get() = who.seesShelf && bookcase

    private fun part(panel: Panel): PagePart? {
        val space = who.space
        val yours = mine != null
        val change = { step: PageStep -> mine?.let { { it.change(step) } } }
        val first = Words.firstName(who.person.displayName)
        val whose = if (yours) "Your" else Words.possessive(first)
        val content: (@Composable (Dp) -> Unit)? = when (panel) {
            Panel.ThemeBook -> space.themeBook?.let { { _ -> ThemeBookCard(it, covers, doors.book, mine?.themeBook) } }
            Panel.TopBooks -> space.topBooks.takeIf { it.isNotEmpty() || yours }?.let { { _ -> TopEight(it, whose, doors.book, change(PageStep.Top)) } }
            Panel.Favorites -> if (space.favorites.authors.isEmpty() && space.favorites.series.isEmpty() && who.genres.isEmpty() && !yours) null else ({
                FavoritesCard(books, who.genres, covers, photos, doors.author, if (leads) ({ doors.stack(StackRef.OfSeries(it), null, layout) }) else null, change(PageStep.Favorites))
            })
            Panel.Prompts -> space.prompts.takeIf { it.isNotEmpty() }?.let { { width -> Answers(it, covers, wide = width >= PageWide && it.size > 1) } }
            Panel.Reading -> if (reading?.goal == null && reading?.summary == null && numbers == null && !yours) null else ({
                ReadingCard(first.takeIf { !yours }, reading, numbers, mine) { doors.numbers(if (yours) null else NumbersReader(who.person.id, first)) }
            })
            Panel.Portrait -> reading?.portrait?.takeIf { it.ready || yours }?.let { { _ -> PortraitCard(it, if (yours) share else null) } }
            Panel.Review -> space.review?.let { { _ -> FeaturedReviewCard(it, covers, doors.book, report.takeIf { !yours }, change(PageStep.Featured)) } }
            Panel.Shelf -> space.shelf?.let { shelf ->
                val opens = leads && reading?.shelves?.any { it.id == shelf.id } == true
                { _ -> FeaturedShelfPart(shelf, covers, doors.book, if (opens) ({ showShelf(shelf.id) }) else null, change(PageStep.Featured)) }
            }
            Panel.Quotes -> reading?.quotes?.takeIf { it.show(yours) }?.let { { _ -> PageQuotes(it, "$whose quotes", yours, covers, quoting, doors.book) } }
            Panel.Guestbook -> guestbook?.let { { _ -> it() } }
            Panel.Achievements -> trophies?.takeIf { it.isNotEmpty() }?.let { { _ -> TrophyCase(it, first.takeIf { !yours }, stamp) } }
            // It's more than one part.
            Panel.Bookcase -> null
        }
        return content?.let { PagePart(panel.key, it) }
    }
}
