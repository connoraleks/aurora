package live.bookworms.app.friends

import androidx.compose.foundation.ScrollState
import androidx.compose.foundation.layout.ColumnScope
import androidx.compose.foundation.rememberScrollState
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import kotlinx.serialization.Serializable
import live.bookworms.app.data.MyPage
import live.bookworms.app.design.AppSheet
import live.bookworms.app.design.SheetAction
import live.bookworms.app.design.Waiting
import live.bookworms.app.design.keptAsText
import live.bookworms.app.design.rememberSaving
import live.bookworms.app.library.BookcaseLook
import live.bookworms.app.library.Notes
import live.bookworms.app.library.Outcome
import live.bookworms.app.library.WhenSlow
import live.bookworms.app.theme.ThemeSheet
import live.bookworms.app.usage.CountSheet
import live.bookworms.rules.Screen

/** The [step] that's open, over whichever page led there. */
@Composable
internal fun PageSteps(step: PageStep, parts: PageParts, close: () -> Unit) = when (step) {
    PageStep.Status -> StatusStep(parts, close)
    PageStep.Bookplate -> BookplateStep(parts, close)
    PageStep.Theme -> ThemeSheet(parts.dress, parts.shelf, parts.looks, parts.notes, close = close)
    PageStep.Look -> BookcaseLook(parts.looks, parts.notes, close)
    PageStep.Questions -> QuestionsStep(parts, close)
    PageStep.Arrange -> ArrangeStep(parts, close)
    PageStep.Top -> TopStep(parts, close)
    PageStep.Favorites -> FavoritesStep(parts, close)
    PageStep.Featured -> FeaturedStep(parts, close)
}

/** [on] with what this step holds of [draft], and nothing else of it. */
private fun PageStep.taking(draft: MyPage, on: MyPage): MyPage = when (this) {
    PageStep.Status -> on.copy(status = draft.status, pinned = draft.pinned)
    PageStep.Bookplate -> on.copy(bookplate = draft.bookplate)
    PageStep.Top -> on.copy(top = draft.top)
    PageStep.Favorites -> on.copy(favorites = draft.favorites, genres = draft.genres)
    PageStep.Questions -> on.copy(answers = draft.answers)
    PageStep.Featured -> on.copy(reviewId = draft.reviewId, shelfId = draft.shelfId)
    PageStep.Arrange -> on.copy(panels = draft.panels)
    PageStep.Theme, PageStep.Look -> on
}

/** What you're changing, from what your page [had]. */
@Serializable
internal data class PageDraft(val had: MyPage, val now: MyPage)

/** What a step shows and changes. [now] is asked each time, as a drag changes it several times between two drawings. */
internal class Changing(private val draft: () -> MyPage, /** What your account has. */ val saved: MyPage, val still: Boolean, val wrong: String?, private val change: (MyPage) -> Unit) {
    val now: MyPage get() = draft()

    /** Not while it's being saved. */
    fun change(to: (MyPage) -> MyPage) {
        if (still) change(to(now))
    }
}

/**
 * The sheet of one step. It's there to change once your page is loaded, and its own part of it is saved by
 * itself, by [send]. [finish] puts in what's still in a field. While something [waits] to be put in, nothing is
 * saved, and neither is what's [unfit]. [more]: there's something to save besides what you change.
 */
@Composable
internal fun StepSheet(
    step: PageStep, your: YourPage, notes: Notes, close: () -> Unit, scroll: ScrollState = rememberScrollState(), waits: Boolean = false, finish: (MyPage) -> MyPage = { it },
    unfit: (MyPage) -> Boolean = { false }, more: Boolean = false, send: suspend ((MyPage) -> MyPage) -> Outcome = your::save, content: @Composable ColumnScope.(Changing) -> Unit,
) {
    CountSheet(Screen.CustomizePage)
    val known by your.page.collectAsStateWithLifecycle()
    val saving = rememberSaving("page ${step.name}")
    // Null until it's loaded. After that it's yours to change, also when Android closed the app meanwhile.
    var draft by rememberSaveable(stateSaver = keptAsText<PageDraft?>()) { mutableStateOf(null) }
    var tries by remember { mutableIntStateOf(0) }
    var failed by remember { mutableStateOf(false) }
    LaunchedEffect(tries) {
        if (draft != null) return@LaunchedEffect
        failed = false
        val mine = if (your.load()) your.page.value else null
        failed = mine == null
        if (mine != null) draft = PageDraft(mine, mine)
    }
    val here = draft
    val saved = known ?: here?.had
    val unsaved = here != null && saved != null && (more || step.taking(finish(here.now), saved).tidied() != saved.tidied())
    val fits = here != null && !unfit(here.now)
    fun save() {
        if (here != null && !waits && fits) saving.run { finish(here.now).let { mine -> send { step.taking(mine, it) } } }
    }
    AppSheet(
        step.title,
        close = {
            saving.left(notes::show)
            close()
        },
        unsaved = unsaved, done = saving.done(unsaved), action = SheetAction("Save", saving.busy, enabled = unsaved && !waits && fits, run = ::save), save = ::save.takeIf { fits }, scroll = scroll,
    ) {
        if (here == null || saved == null) {
            if (failed) NoPage { tries++ } else WhenSlow { Waiting("Loading your page") }
        } else {
            content(
                Changing({ draft?.now ?: here.now }, saved, !saving.busy, (saving.answer as? Outcome.Failed)?.words) {
                    draft = here.copy(now = it)
                    saving.told()
                },
            )
        }
    }
}
