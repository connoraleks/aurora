package live.bookworms.app.friends

import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Modifier
import androidx.compose.ui.unit.dp
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import java.time.Instant
import java.time.ZoneId
import kotlinx.coroutines.coroutineScope
import kotlinx.coroutines.launch
import live.bookworms.app.data.MyPage
import live.bookworms.app.data.ShelfRow
import live.bookworms.app.design.ActionRow
import live.bookworms.app.design.AppSheet
import live.bookworms.app.design.GlassPanel
import live.bookworms.app.design.Hint
import live.bookworms.app.design.Lines
import live.bookworms.app.design.SmallPill
import live.bookworms.app.design.Waiting
import live.bookworms.app.library.MyShelves
import live.bookworms.app.library.Notes
import live.bookworms.app.library.Old
import live.bookworms.app.library.OutOfDate
import live.bookworms.app.library.ShelfLooks
import live.bookworms.app.library.ShelfModel
import live.bookworms.app.library.WhenSlow
import live.bookworms.app.library.words
import live.bookworms.app.search.SearchModel
import live.bookworms.app.shell.SubPage
import live.bookworms.app.theme.ThemeModel
import live.bookworms.app.usage.CountSheet
import live.bookworms.rules.Days
import live.bookworms.rules.FoundBook
import live.bookworms.rules.Screen
import live.bookworms.rules.StatusLine
import live.bookworms.rules.ThemeChoices
import live.bookworms.rules.TopBooks

/** What there is to change on your page, in the order Customize your page has it. */
enum class PageStep(val title: String) {
    Status("Status line"), Bookplate("Bookplate"), Theme("Theme"), Look("Bookcase look"), Top("Top 8"), Favorites("Favorites"), Questions("Questions"), Featured("Featured"), Arrange("Arrange your page")
}

/** Whose they are: all that's yours and can stand on your page. */
class PageParts(
    val your: YourPage, val dress: ThemeModel, val looks: ShelfLooks, val shelf: ShelfModel, val mine: MyShelves,
    /** Finds a favorite. Its own, so Search doesn't bring up what was looked for here. */
    val finder: SearchModel,
    /** The id of a book that was found, which Book Worms has from then on. */
    val catalog: suspend (FoundBook) -> String,
    val notes: Notes, val now: () -> Instant,
)

/** Everything on your page in one list, each with what's chosen now (CustomizePageSheet on the iPhone). A step opens as a sheet, and is saved there. */
@Composable
internal fun CustomizePage(parts: PageParts, open: (PageStep) -> Unit, back: () -> Unit) {
    val asking = rememberSpoken(parts)
    SubPage(back, CUSTOMIZE, again = { asking.load() }) { Steps(parts, asking, open) }
}

/** The same over whatever is open, with its steps over it. */
@Composable
internal fun CustomizeSheet(parts: PageParts, close: () -> Unit) {
    CountSheet(Screen.CustomizePage)
    var step by rememberSaveable { mutableStateOf<PageStep?>(null) }
    AppSheet(CUSTOMIZE, close, way = "Close", full = true) { Steps(parts, rememberSpoken(parts)) { step = it } }
    step?.let { PageSteps(it, parts) { step = null } }
}

private const val CUSTOMIZE = "Customize your page"

/** Asks for your page and what it wears. */
private class Spoken(private val parts: PageParts) {
    var failed by mutableStateOf(false)
        private set

    /** Goes up for another try. */
    var tries by mutableIntStateOf(0)

    suspend fun load() = coroutineScope {
        launch { parts.dress.load() }
        failed = !parts.your.load()
    }

    suspend fun afresh() {
        failed = false
        load()
    }
}

@Composable
private fun rememberSpoken(parts: PageParts): Spoken {
    val asking = remember(parts) { Spoken(parts) }
    LaunchedEffect(asking, asking.tries) { asking.afresh() }
    return asking
}

@Composable
private fun Steps(parts: PageParts, asking: Spoken, open: (PageStep) -> Unit) {
    val now = parts.your.page.collectAsStateWithLifecycle().value
    if (now == null) {
        if (asking.failed) NoPage { asking.tries++ } else WhenSlow { Waiting("Loading your page") }
        return
    }
    if (asking.failed) OutOfDate(Old.Failed, what = "page")
    val values = values(now, parts)
    GlassPanel(Modifier.fillMaxWidth()) {
        Lines(PageStep.entries, { it }) { step -> ActionRow(null, step.title, values[step]) { open(step) } }
    }
}

/** Nothing can be changed without it: a page that didn't load would be saved as an empty one. */
@Composable
internal fun NoPage(again: () -> Unit) = Column(verticalArrangement = Arrangement.spacedBy(12.dp)) {
    Hint("Couldn't load your page. Check your connection and try again.")
    SmallPill("Try again", again)
}

/** What's chosen in each step. One whose answer isn't known yet says nothing. */
@Composable
private fun values(page: MyPage, parts: PageParts): Map<PageStep, String?> {
    val worn by parts.dress.account.collectAsStateWithLifecycle()
    val shown by parts.dress.shown.collectAsStateWithLifecycle()
    val look by parts.looks.look.collectAsStateWithLifecycle()
    val books by parts.shelf.books.collectAsStateWithLifecycle()
    val shelves by parts.mine.all.collectAsStateWithLifecycle()
    val picked = page.favorites.run { authors.size + series.size } + page.genres.size
    val featured = listOfNotNull(page.reviewId?.let { id -> books?.reviewed()?.find { it.id == id }?.book?.title }, page.shelfId?.let { id -> shelves?.find { it.id == id }?.name })
    val unknown = (page.reviewId != null && books == null) || (page.shelfId != null && shelves == null)
    return mapOf(
        PageStep.Status to when {
            page.status.isEmpty() -> NONE
            !page.pinned && StatusLine.stopped(page.statusAt, parts.now(), ZoneId.systemDefault()) != null -> "Not showing anymore"
            else -> page.status
        },
        PageStep.Bookplate to if (page.bookplate == null) NONE else "On",
        PageStep.Theme to worn?.let { listOfNotNull(ThemeChoices.name((it.look ?: shown.look).theme, it.theme), it.book?.title).joinToString(", ") },
        PageStep.Look to look.words,
        PageStep.Top to if (page.top.isEmpty()) NONE else "${page.top.size} of ${TopBooks.MOST}",
        PageStep.Favorites to if (picked == 0) NONE else "$picked picked",
        PageStep.Questions to if (page.answers.isEmpty()) NONE else "${page.answers.size} answered",
        PageStep.Featured to if (featured.isNotEmpty()) featured.joinToString(", ") else NONE.takeUnless { unknown },
        PageStep.Arrange to page.panels.run { "${visible.size} of ${order.size} showing" },
    )
}

private const val NONE = "None"

/** Your copies you wrote a review of, the newest first. */
internal fun List<ShelfRow>.reviewed(): List<ShelfRow> = filter { !it.review.isNullOrBlank() }.sortedByDescending { Days.instant(it.updatedAt) }
