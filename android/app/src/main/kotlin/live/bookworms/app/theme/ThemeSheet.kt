package live.bookworms.app.theme

import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.BoxWithConstraints
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.relocation.BringIntoViewRequester
import androidx.compose.foundation.relocation.bringIntoViewRequester
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.foundation.text.input.InputTransformation
import androidx.compose.foundation.text.input.TextFieldState
import androidx.compose.foundation.text.input.maxLengthTrim
import androidx.compose.foundation.text.input.rememberTextFieldState
import androidx.compose.foundation.text.input.setTextAndPlaceCursorAtEnd
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.Slider
import androidx.compose.material3.SliderDefaults
import androidx.compose.material3.SliderState
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.semantics.clearAndSetSemantics
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.semantics.stateDescription
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.input.KeyboardCapitalization
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import kotlin.math.roundToInt
import kotlinx.serialization.Serializable
import live.bookworms.app.data.GlowBook
import live.bookworms.app.data.Look
import live.bookworms.app.data.MyTheme
import live.bookworms.app.data.Worn
import live.bookworms.app.data.changes
import live.bookworms.app.design.ActionRow
import live.bookworms.app.design.AppSheet
import live.bookworms.app.design.BookCover
import live.bookworms.app.design.CardSwatch
import live.bookworms.app.design.Choices
import live.bookworms.app.design.ColorRow
import live.bookworms.app.design.ColorSheet
import live.bookworms.app.design.Dressed
import live.bookworms.app.design.FormPart
import live.bookworms.app.design.GlassField
import live.bookworms.app.design.GlowSwatch
import live.bookworms.app.design.Hint
import live.bookworms.app.design.ModeSwatch
import live.bookworms.app.design.OutlinedChoice
import live.bookworms.app.design.Part
import live.bookworms.app.design.ReadySwatch
import live.bookworms.app.design.SheetAction
import live.bookworms.app.design.SmallPill
import live.bookworms.app.design.SwitchRow
import live.bookworms.app.design.TextButton
import live.bookworms.app.design.Theme
import live.bookworms.app.design.ThemeSample
import live.bookworms.app.design.Waiting
import live.bookworms.app.design.headings
import live.bookworms.app.design.keptAsText
import live.bookworms.app.design.rememberGlow
import live.bookworms.app.design.rememberSaving
import live.bookworms.app.library.BookcaseLook
import live.bookworms.app.library.LibraryPicker
import live.bookworms.app.library.Notes
import live.bookworms.app.library.Outcome
import live.bookworms.app.library.ShelfLooks
import live.bookworms.app.library.ShelfModel
import live.bookworms.app.library.WhenSlow
import live.bookworms.app.library.label
import live.bookworms.app.library.words
import live.bookworms.app.usage.CountSheet
import live.bookworms.rules.AppTheme
import live.bookworms.rules.Mode
import live.bookworms.rules.PageTheme
import live.bookworms.rules.Screen
import live.bookworms.rules.ShelfLook
import live.bookworms.rules.ThemeChoices

/** What you're trying on. Colors of your own stay for when you come back to them from a ready-made theme. */
@Serializable
internal data class Trying(val had: MyTheme, val now: Worn, val backdrop: String, val accent: String, val card: String) {
    constructor(had: MyTheme) : this(
        had, had.worn, had.worn.theme.backdropColor ?: ThemeChoices.CUSTOM_BACKDROP, had.worn.theme.accentColor ?: ThemeChoices.CUSTOM_ACCENT, had.worn.theme.cardColor ?: ThemeChoices.CUSTOM_CARD,
    )

    val theme get() = now.theme

    /** What the theme glows with: its own book, or the first of your Top 8. */
    val lead: GlowBook? get() = now.book ?: had.top.firstOrNull()

    /** The color its backdrop's picker starts on. */
    val behind: String get() = theme.backdropColor ?: AppTheme.stops(theme)?.first() ?: backdrop

    fun wearing(theme: PageTheme) = copy(now = now.copy(theme = theme))
    fun looking(look: Look) = copy(now = now.copy(look = look))

    fun ownBackdrop(color: String) = copy(backdrop = color).run { wearing(theme.copy(backdrop = ThemeChoices.OWN, backdropColor = color)) }
    fun ownAccent(color: String) = copy(accent = color).run { wearing(theme.copy(accent = ThemeChoices.OWN, accentColor = color)) }
    fun ownCards(color: String) = copy(card = color).run { wearing(with(ThemeChoices.OWN)) }

    /** Your theme with these cards. */
    fun with(cards: String): PageTheme = theme.copy(cards = cards, cardColor = card.takeIf { cards == ThemeChoices.OWN })
}

/** What opens over it. */
private enum class Over { Bookcase, Backdrop, Accent, Card, Book }

/**
 * How Book Worms looks, all in one place: Night or Paper, the theme on your page and across the
 * app, the glow, and the book that leads it (the Theme step on the iPhone). The sheet shows Night
 * or Paper as you pick it. The app wears nothing of it before it's saved. [atBook]: it opens where the theme book is picked.
 */
@Composable
internal fun ThemeSheet(model: ThemeModel, shelf: ShelfModel, looks: ShelfLooks, notes: Notes, atBook: Boolean = false, close: () -> Unit) {
    CountSheet(Screen.CustomizePage)
    val account by model.account.collectAsStateWithLifecycle()
    val shown by model.shown.collectAsStateWithLifecycle()
    val saving = rememberSaving("theme")
    // Null until it's loaded. After that it's yours to change, also when Android closed the app meanwhile.
    var trying by rememberSaveable(stateSaver = keptAsText<Trying?>()) { mutableStateOf(null) }
    val note = rememberTextFieldState()
    var over by rememberSaveable { mutableStateOf<Over?>(null) }
    var tries by remember { mutableIntStateOf(0) }
    var failed by remember { mutableStateOf(false) }
    LaunchedEffect(tries) {
        if (trying != null) return@LaunchedEffect
        failed = false
        val mine = model.load()
        failed = mine == null
        if (mine != null) {
            note.setTextAndPlaceCursorAtEnd(mine.worn.note)
            trying = Trying(mine)
        }
    }
    val now = trying
    val to = now?.now?.copy(note = note.text.toString())
    val before = account ?: now?.had?.worn
    val unsaved = to != null && before != null && (before.changes(to).isNotEmpty() || before.look != to.look)
    fun change(next: Trying) {
        trying = next
        saving.told()
    }
    fun save() {
        if (now != null && to != null) saving.run { model.save(now.had, to) }
    }
    Dressed(now?.now?.look ?: shown.look, shown.theme) {
        AppSheet(
            "Theme and colors",
            close = {
                saving.left(notes::show)
                close()
            },
            unsaved = unsaved, done = saving.done(unsaved), action = SheetAction("Save", saving.busy, enabled = now != null, run = ::save), save = ::save,
        ) {
            if (now == null) {
                if (failed) {
                    Hint("Couldn't load your page. Check your connection and try again.")
                    SmallPill("Try again", { tries++ })
                } else {
                    WhenSlow { Waiting("Loading your theme") }
                }
            } else {
                val still = !saving.busy
                Parts(now, now.now.look ?: shown.look, looks.look.collectAsStateWithLifecycle().value, (saving.answer as? Outcome.Failed)?.words, still, ::change) { over = it }
                val place = remember { BringIntoViewRequester() }
                // Once: after that you may have scrolled away.
                var there by rememberSaveable { mutableStateOf(!atBook) }
                LaunchedEffect(Unit) {
                    if (!there) place.bringIntoView()
                    there = true
                }
                ThemeBook(now.now.book, note, still, { change(now.copy(now = now.now.copy(book = null))) }, Modifier.bringIntoViewRequester(place)) { over = Over.Book }
            }
        }
        if (now != null) {
            val done = { over = null }
            val sample = @Composable { Sample(now, now.now.look ?: shown.look) }
            when (over) {
                null -> Unit
                Over.Bookcase -> BookcaseLook(looks, notes, done)
                Over.Backdrop -> ColorSheet("Backdrop", now.behind, { change(now.ownBackdrop(it)) }, done, sample)
                Over.Accent -> ColorSheet("Accent", AppTheme.accentTone(now.theme, Mode.Night), { change(now.ownAccent(it)) }, done, sample)
                Over.Card -> ColorSheet("Card color", now.card, { change(now.ownCards(it)) }, done, sample)
                // Your page hides a private one from others by itself.
                Over.Book -> LibraryPicker("Pick a theme book", shelf, emptySet(), { change(now.copy(now = now.now.copy(book = GlowBook(it.bookId, it.book.title, it.coverUrl)))) }, all = true, close = done)
            }
        }
    }
}

/** How your page looks in it. */
@Composable
internal fun Sample(now: Trying, look: Look) = ThemeSample(now.theme, now.had.status, look, rememberGlow(remember(now.lead) { listOfNotNull(now.lead) }))

@Composable
private fun Parts(now: Trying, look: Look, shelves: ShelfLook, wrong: String?, still: Boolean, change: (Trying) -> Unit, open: (Over) -> Unit) {
    val theme = now.theme
    val known = now.now.look
    ActionRow(null, "Bookcase look", shelves.words, enabled = still) { open(Over.Bookcase) }
    FormPart(wrong = wrong) { Sample(now, look) }
    Modes(now, still, change)
    ReadyThemes(now, still, change)
    Column(verticalArrangement = Arrangement.spacedBy(4.dp)) {
        ColorRow("Backdrop", now.behind, still, heading = true) { open(Over.Backdrop) }
        Hint(ThemeChoices.backdropNote(theme))
    }
    if (theme.backdrop != "glow" && look.backdropStyle != "plain") Hint(ThemeChoices.glowLine(now.lead?.title, now.now.appWide))
    Part("Cards") {
        // Four choices: two and two on a phone, not three and one.
        Tiles("Cards", ThemeChoices.cards, least = 125.dp) { cards, room ->
            OutlinedChoice(cards.label, cards.key == theme.cards, { change(now.wearing(now.with(cards.key))) }, room, still) { CardSwatch(now.with(cards.key)) }
        }
        ThemeChoices.cards.find { it.key == theme.cards }?.hint?.let { Hint(it) }
        if (theme.cards == ThemeChoices.OWN) ColorRow("Card color", now.card, still) { open(Over.Card) }
    }
    if (known != null) Glow(theme, known, still) { change(now.looking(it)) }
    Column(verticalArrangement = Arrangement.spacedBy(4.dp)) {
        ColorRow("Accent", AppTheme.accentTone(theme, Mode.Night), still, heading = true) { open(Over.Accent) }
        Hint(ThemeChoices.accentNote(theme))
    }
    Part("Heading font") {
        Tiles("Heading font", ThemeChoices.fonts) { font, room ->
            OutlinedChoice(font.label, font.key == theme.font, { change(now.wearing(theme.copy(font = font.key))) }, room, still) { Text("Aa", color = Theme.colors.ink, style = Theme.display(20, font = headings(font.key))) }
        }
    }
    SwitchRow(
        "Use these colors across the app", "Your Home, Library, Social and You take your backdrop, cards, accent and font too. Only you see them there; friends see them on your page.",
        now.now.appWide, { change(now.copy(now = now.now.copy(appWide = it))) }, enabled = still,
    )
    Hint("How Book Worms looks, all in one place. Friends see the backdrop, cards, accent and font on your page. Night or Paper and the cover glow are only for you.")
}

/** Night, Paper or as the phone is. Nothing as long as your look isn't known. */
@Composable
internal fun Modes(now: Trying, still: Boolean = true, change: (Trying) -> Unit) {
    val known = now.now.look ?: return
    Part("Night or Paper", "For your whole app, here, on the iPhone and on the website. Friends see your page in the one they use.") {
        Tiles("Night or Paper", ThemeChoices.modes) { mode, room ->
            OutlinedChoice(mode.label, mode.key == known.theme, { change(now.looking(known.copy(theme = mode.key))) }, room, still) { ModeSwatch(mode.key) }
        }
    }
}

/** The ready-made themes, and last one of your own colors. */
@Composable
internal fun ReadyThemes(now: Trying, still: Boolean = true, change: (Trying) -> Unit) {
    val theme = now.theme
    val ready = ThemeChoices.ready(theme)
    Part("Ready-made themes") {
        Tiles("Ready-made themes", ThemeChoices.ready + null) { one, room ->
            // The font comes with a ready-made theme. Your own keeps the one you have.
            val look = if (one == null) theme.copy(backdrop = ThemeChoices.OWN, backdropColor = now.backdrop, accent = ThemeChoices.OWN, accentColor = now.accent)
            else theme.copy(backdrop = one.backdrop, backdropColor = null, accent = one.accent, accentColor = null, font = one.font)
            OutlinedChoice(one?.label ?: "Your own", one == ready, { change(now.wearing(look)) }, room, still) { ReadySwatch(look) }
        }
    }
}

/** How much of your books' covers glows behind your app, and how strongly. */
@OptIn(ExperimentalMaterial3Api::class)
@Composable
private fun Glow(theme: PageTheme, look: Look, still: Boolean, change: (Look) -> Unit) = Part("Cover glow") {
    Tiles("Cover glow", ThemeChoices.glows) { glow, room ->
        OutlinedChoice(glow.label, glow.key == look.backdropStyle, { change(look.copy(backdropStyle = glow.key)) }, room, still) { GlowSwatch(theme, glow.key, look.backdropIntensity / 100f) }
    }
    ThemeChoices.glows.find { it.key == look.backdropStyle }?.let { Hint("${it.hint} ${ThemeChoices.GLOW_HINT}") }
    if (look.backdropStyle == "plain") return@Part
    val strength = "${look.backdropIntensity}%"
    Column {
        Row(Modifier.fillMaxWidth().clearAndSetSemantics {}, Arrangement.SpaceBetween) {
            Text("Glow strength", color = Theme.colors.ink, style = Theme.callout)
            Text(strength, color = Theme.colors.inkMuted, style = Theme.callout)
        }
        val at = remember { SliderState(look.backdropIntensity.toFloat(), STEPS, trackRange = 0f..MOST) }.also { it.value = look.backdropIntensity.toFloat() }
        Slider(
            at, { change(look.copy(backdropIntensity = (it / STEP).roundToInt() * STEP)) },
            Modifier.fillMaxWidth().semantics {
                contentDescription = "Glow strength"
                stateDescription = strength
            },
            still,
            colors = SliderDefaults.colors(
                thumbColor = Theme.colors.accent, activeTrackColor = Theme.colors.accent, inactiveTrackColor = Theme.colors.surfaceSunken,
                activeTickColor = Color.Transparent, inactiveTickColor = Color.Transparent,
            ),
        )
    }
}

private const val STEP = 10
private const val MOST = 150f
private const val STEPS = 14

@Composable
private fun ThemeBook(book: GlowBook?, note: TextFieldState, still: Boolean, remove: () -> Unit, modifier: Modifier, pick: () -> Unit) = Part("Theme book", ThemeChoices.BOOK_HINT, modifier) {
    if (book == null) {
        SmallPill("Pick from your library", pick, enabled = still)
    } else {
        Row(Modifier.fillMaxWidth(), Arrangement.spacedBy(12.dp), Alignment.CenterVertically) {
            BookCover(book.title, null, book.coverUrl, Modifier.width(48.dp).clearAndSetSemantics {}, small = true)
            Text(book.title, Modifier.weight(1f), color = Theme.colors.ink)
            TextButton("Remove", remove, enabled = still, color = Theme.colors.danger, style = Theme.callout.copy(fontWeight = FontWeight.SemiBold))
        }
        GlassField(
            note, "I reread it every winter", name = "A line about it", enabled = still, lines = 3, least = 1, typed = InputTransformation.maxLengthTrim(ThemeChoices.NOTE_MAX),
            keyboard = KeyboardOptions(KeyboardCapitalization.Sentences),
        )
    }
}

/** As many beside each other as fit when each is at least so wide, or one where the text is large. */
@Composable
private fun <T> Tiles(name: String, all: List<T>, least: Dp = 100.dp, tile: @Composable (T, Modifier) -> Unit) = BoxWithConstraints {
    val across = if (Theme.largeText) 1 else ((maxWidth + 8.dp) / (least + 8.dp)).toInt().coerceIn(1, all.size)
    Choices(name, all, across, choice = tile)
}
