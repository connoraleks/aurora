package live.bookworms.app.making

import androidx.compose.foundation.ScrollState
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.text.input.clearText
import androidx.compose.foundation.text.input.rememberTextFieldState
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.key
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.alpha
import androidx.compose.ui.draw.clip
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.LocalFocusManager
import androidx.compose.ui.semantics.LiveRegionMode
import androidx.compose.ui.semantics.clearAndSetSemantics
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.semantics.liveRegion
import androidx.compose.ui.semantics.paneTitle
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.unit.dp
import androidx.lifecycle.Lifecycle
import androidx.lifecycle.compose.LifecycleEventEffect
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import androidx.lifecycle.viewmodel.compose.viewModel
import java.time.LocalDate
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.launch
import live.bookworms.app.data.GlowBook
import live.bookworms.app.data.Me
import live.bookworms.app.data.MyTheme
import live.bookworms.app.design.AppSheet
import live.bookworms.app.design.Before
import live.bookworms.app.design.Beside
import live.bookworms.app.design.ColorSheet
import live.bookworms.app.design.Drawings
import live.bookworms.app.design.Dressed
import live.bookworms.app.design.GlassPanel
import live.bookworms.app.design.Hint
import live.bookworms.app.design.PillButton
import live.bookworms.app.design.PillKind
import live.bookworms.app.design.SmallPill
import live.bookworms.app.design.Theme
import live.bookworms.app.design.Waiting
import live.bookworms.app.design.dress
import live.bookworms.app.finish.FinishOverlay
import live.bookworms.app.finish.FinishStyle
import live.bookworms.app.friends.CustomizeSheet
import live.bookworms.app.friends.FindFavorites
import live.bookworms.app.friends.FindingFavorites
import live.bookworms.app.friends.PageParts
import live.bookworms.app.home.ArrangeHome
import live.bookworms.app.home.HomeCards
import live.bookworms.app.library.BookcaseLook
import live.bookworms.app.library.LibraryModel
import live.bookworms.app.library.WhenSlow
import live.bookworms.app.library.to
import live.bookworms.app.settings.FinishCard
import live.bookworms.app.settings.PictureChooser
import live.bookworms.app.settings.ProfilePictureSheet
import live.bookworms.app.theme.Sample
import live.bookworms.app.theme.Trying
import live.bookworms.app.usage.CountSheet
import live.bookworms.rules.AppTheme
import live.bookworms.rules.FavoriteGenres
import live.bookworms.rules.MakeItYoursStep
import live.bookworms.rules.Mode
import live.bookworms.rules.Screen
import live.bookworms.rules.ThemeChoices

/** All that Make it yours shows and opens. */
class MakingParts(
    val page: PageParts, val library: LibraryModel, val home: HomeCards, val finish: FinishStyle, val picture: PictureChooser, /** You, as far as it's known. */ val me: StateFlow<Me?>, val today: () -> LocalDate,
)

/** What opens over it, to be saved there. */
private enum class Over { Backdrop, Accent, Picture, Page, Keepsakes, Home, Finish }

/**
 * Make it yours: one step at a time, each pick saved as it's made (MakeItYoursView on the iPhone). It can be
 * closed on any step, and what isn't saved by then is saved first. [byItself]: nobody asked for it, so the
 * first step says why it's here.
 */
@Composable
internal fun MakeItYoursSheet(model: MakeItYours, parts: MakingParts, byItself: Boolean, first: MakeItYoursStep = MakeItYoursStep.Genres, close: () -> Unit) {
    CountSheet(Screen.MakeItYours)
    val picks by model.picks.collectAsStateWithLifecycle()
    val wrong by model.wrong.collectAsStateWithLifecycle()
    val shown by parts.page.dress.shown.collectAsStateWithLifecycle()
    val finding = viewModel(key = "make it yours") { FindingFavorites(parts.page.catalog) }
    val scope = rememberCoroutineScope()
    val focus = LocalFocusManager.current
    var step by rememberSaveable { mutableStateOf(first) }
    var over by rememberSaveable { mutableStateOf<Over?>(null) }
    var searching by rememberSaveable { mutableStateOf(false) }
    /** The drawing that was tapped. */
    var drawing by rememberSaveable { mutableStateOf<String?>(null) }
    // Colors of your own stay for when you come back to them from a ready-made theme.
    var backdrop by rememberSaveable { mutableStateOf<String?>(null) }
    var accent by rememberSaveable { mutableStateOf<String?>(null) }
    val genre = rememberTextFieldState()
    var leaving by remember { mutableStateOf(false) }
    var done by remember { mutableStateOf(false) }
    var tries by remember { mutableIntStateOf(0) }
    var failed by remember { mutableStateOf(false) }
    LaunchedEffect(tries) {
        failed = false
        failed = !model.load()
    }
    LifecycleEventEffect(Lifecycle.Event.ON_STOP) { model.saveNow() }

    /** A genre that was typed counts, added or not. */
    fun take() {
        model.change { now -> FavoriteGenres.adding(now.genres, genre.text.toString())?.let { now.copy(genres = it) } ?: now }
        genre.clearText()
    }
    fun go(to: Int) {
        take()
        focus.clearFocus()
        model.saveNow()
        step = MakeItYoursStep.entries[to]
    }
    suspend fun settle(): Boolean {
        leaving = true
        take()
        finding.settle()
        // One that was found and couldn't be added says so first.
        return (model.save() && finding.wrong == null).also { leaving = false }
    }
    fun finish() {
        if (!leaving) scope.launch { done = settle() }
    }

    /** What's here goes first: what opens reads it back. */
    fun open(place: Over) {
        if (!leaving) scope.launch { if (settle()) over = place }
    }

    val worn = picks?.worn
    val trying = picks?.let { now ->
        val theme = now.worn.theme
        val status = parts.page.your.page.collectAsStateWithLifecycle().value?.status.orEmpty()
        Trying(
            MyTheme(now.worn, status, now.top.map { GlowBook(it.id, it.title, it.coverUrl) }), now.worn, backdrop ?: theme.backdropColor ?: ThemeChoices.CUSTOM_BACKDROP, accent ?: theme.accentColor ?: ThemeChoices.CUSTOM_ACCENT,
            theme.cardColor ?: ThemeChoices.CUSTOM_CARD,
        )
    }
    fun wear(to: Trying) {
        backdrop = to.backdrop
        accent = to.accent
        model.change { it.copy(worn = to.now) }
    }
    Dressed(worn?.look ?: shown.look, if (worn?.appWide == true) worn.theme else shown.theme) {
        AppSheet(
            "Make it yours",
            close = {
                model.drop()
                finding.left()
                close()
            },
            unsaved = wrong != null, done = done, scroll = rememberSaveable(step, saver = ScrollState.Saver) { ScrollState(0) }, way = "Close", full = true, save = ::finish,
            foot = picks?.let {
                {
                    Column(verticalArrangement = Arrangement.spacedBy(12.dp)) {
                        wrong?.let { words -> Unsaved(words, !leaving, model::saveNow) }
                        Bar(step.ordinal, leaving, ::go, ::finish)
                    }
                }
            },
            before = Before({ model.waits || genre.text.isNotBlank() || finding.coming.isNotEmpty() }, ::settle),
        ) {
            val now = picks
            if (now == null || trying == null) {
                if (failed) {
                    Hint("Couldn't load your choices. Check your connection and try again.")
                    SmallPill("Try again", { tries++ })
                } else {
                    WhenSlow { Waiting("Loading your choices") }
                }
                return@AppSheet
            }
            key(step) {
                Column(Modifier.semantics { paneTitle = step.title }, Arrangement.spacedBy(20.dp)) {
                    Head(step, byItself, now.worn.appWide)
                    when (step) {
                        MakeItYoursStep.Genres -> GenresStep(now, genre, model)
                        MakeItYoursStep.Books -> BooksStep(now, finding, model) { searching = true }
                        MakeItYoursStep.Theme -> ThemeStep(trying, shown.look, ::wear, { over = Over.Backdrop }) { over = Over.Accent }
                        MakeItYoursStep.Picture -> PictureStep(parts) {
                            drawing = it
                            over = Over.Picture
                        }
                        MakeItYoursStep.Bookcase -> BookcaseStep(now, parts, model)
                        MakeItYoursStep.More -> MoreStep { open(it.over) }
                    }
                }
            }
        }
        picks?.let { now -> FindFavorites(finding, parts.page, now.top, searching, { to -> model.change { it.copy(top = to(it.top)) } }) { searching = false } }
        val gone = { over = null }
        val me by parts.me.collectAsStateWithLifecycle()
        val sample = @Composable { if (trying != null) Sample(trying, trying.now.look ?: shown.look) }
        when (over) {
            null -> Unit
            Over.Backdrop -> if (trying != null) ColorSheet("Backdrop", trying.behind, { wear(trying.ownBackdrop(it)) }, gone, sample)
            Over.Accent -> if (trying != null) ColorSheet("Accent", AppTheme.accentTone(trying.theme, Mode.Night), { wear(trying.ownAccent(it)) }, gone, sample)
            Over.Picture -> ProfilePictureSheet(parts.picture, me?.avatarUrl, me?.displayName.orEmpty(), Drawings.of(LocalContext.current).all.find { it.picture == drawing }, gone)
            Over.Page -> CustomizeSheet(parts.page, gone)
            Over.Keepsakes -> BookcaseLook(parts.page.looks, parts.page.notes, gone)
            Over.Home -> ArrangeHome(parts.home, gone)
            Over.Finish -> FinishSheet(parts, gone)
        }
    }
}

private val Place.over get() = when (this) {
    Place.Page -> Over.Page
    Place.Keepsakes -> Over.Keepsakes
    Place.Home -> Over.Home
    Place.Finish -> Over.Finish
}

/** What the step is about. */
@Composable
private fun Head(step: MakeItYoursStep, byItself: Boolean, appWide: Boolean) = Column(verticalArrangement = Arrangement.spacedBy(6.dp)) {
    if (byItself && step.ordinal == 0) Text(if (Theme.largeText) MakeItYoursStep.INTRO_SHORT else MakeItYoursStep.INTRO, Modifier.padding(bottom = 14.dp), color = Theme.colors.ink)
    Text("Step ${step.ordinal + 1} of ${MakeItYoursStep.entries.size}", color = Theme.colors.inkMuted, style = Theme.footnote)
    Text(step.title, Modifier.semantics { heading() }, color = Theme.colors.ink, style = Theme.display(30))
    Text(if (step == MakeItYoursStep.Theme && !appWide) MakeItYoursStep.THEME_ON_PAGE_ONLY else step.detail, color = Theme.colors.inkMuted, style = Theme.callout)
}

/** Why the last pick isn't saved, always in sight. */
@Composable
private fun Unsaved(words: String, enabled: Boolean, again: () -> Unit) = GlassPanel(Modifier.fillMaxWidth(), padding = 14.dp) {
    Beside(Modifier.fillMaxWidth()) {
        Text(words, Modifier.semantics { liveRegion = LiveRegionMode.Assertive }, color = Theme.colors.danger, style = Theme.callout)
        SmallPill("Try again", again, enabled = enabled)
    }
}

/** Back, where you are, and on, in the same place on every step. */
@Composable
private fun Bar(at: Int, leaving: Boolean, go: (Int) -> Unit, finish: () -> Unit) {
    val shape = RoundedCornerShape(50)
    val last = MakeItYoursStep.entries.lastIndex
    // At the largest text sizes the buttons need the room, and the step is written above.
    val roomy = !Theme.largeText
    Row(Modifier.fillMaxWidth().clip(shape).background(Theme.card.surfaceRaised).border(1.dp, Theme.card.line, shape).padding(6.dp), Arrangement.SpaceBetween, Alignment.CenterVertically) {
        // On the first step it only keeps its place, so the dots don't jump on the second.
        if (at > 0) PillButton("Back", { go(at - 1) }, kind = PillKind.Secondary, enabled = !leaving)
        else if (roomy) PillButton("Back", {}, Modifier.alpha(0f).clearAndSetSemantics {}, PillKind.Secondary, enabled = false)
        else Spacer(Modifier)
        if (roomy) Row(Modifier.clearAndSetSemantics {}, Arrangement.spacedBy(7.dp)) {
            for (one in 0..last) Box(Modifier.size(if (one == at) 18.dp else 7.dp, 7.dp).background(if (one == at) Theme.colors.accent else Theme.colors.inkFaint, CircleShape))
        }
        PillButton(if (at == last) "Finish" else "Next", { if (at == last) finish() else go(at + 1) }, working = leaving)
    }
}

/** What plays when you finish a book. "See it again" plays over this. */
@Composable
private fun FinishSheet(parts: MakingParts, close: () -> Unit) {
    val buzzes by parts.finish.buzzes.collectAsStateWithLifecycle()
    AppSheet("When you finish a book", close, way = "Close", full = true, over = { FinishOverlay(parts.page.notes, buzzes, above = true) }) { FinishCard(parts.finish, parts.today) }
}
