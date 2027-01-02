package live.bookworms.app.settings

import androidx.compose.foundation.ScrollState
import androidx.compose.foundation.interaction.collectIsDraggedAsState
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.rememberScrollState
import androidx.compose.runtime.Composable
import androidx.compose.runtime.DisposableEffect
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.runtime.withFrameNanos
import androidx.compose.ui.Modifier
import androidx.compose.ui.layout.onGloballyPositioned
import androidx.compose.ui.layout.positionInRoot
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.unit.dp
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import java.time.LocalDate
import kotlin.math.roundToInt
import kotlinx.serialization.json.JsonNull
import kotlinx.serialization.json.JsonPrimitive
import live.bookworms.app.design.ActionRow
import live.bookworms.app.design.EmptyNote
import live.bookworms.app.design.PillButton
import live.bookworms.app.design.SwitchRow
import live.bookworms.app.design.Waiting
import live.bookworms.app.design.leaving
import live.bookworms.app.design.rememberSaving
import live.bookworms.app.finish.FinishStyle
import live.bookworms.app.friends.LeagueStore
import live.bookworms.app.friends.Shown
import live.bookworms.app.library.Old
import live.bookworms.app.library.OutOfDate
import live.bookworms.app.library.Outcome
import live.bookworms.app.library.WhenSlow
import live.bookworms.app.library.words
import live.bookworms.app.news.NewVersion
import live.bookworms.app.shell.AudibleKey
import live.bookworms.app.shell.GenresKey
import live.bookworms.app.shell.ImportKey
import live.bookworms.app.shell.LocalPageRoom
import live.bookworms.app.shell.OpenedPage
import live.bookworms.app.shell.SubPage
import live.bookworms.rules.AccountChoice
import live.bookworms.rules.IconSize
import live.bookworms.rules.MessagesFrom
import live.bookworms.rules.ProgressUnit
import live.bookworms.rules.RequestsFrom
import live.bookworms.rules.UsualFormat
import live.bookworms.rules.WEEKLY_PICKS_HINT
import live.bookworms.rules.WhoSees

/** Where Settings leads. */
class SettingsDoors(val open: (OpenedPage) -> Unit, val signOut: () -> Unit, val update: () -> Unit, val making: () -> Unit, val theme: () -> Unit)

/** Settings (SettingsView on the iPhone), a card for each of its sections. The app wears [theme]. A [newer] version is out, or null. With [atPrivacy] it opens at who may see what of yours. */
@Composable
fun SettingsPage(
    model: SettingsModel, profile: ProfileModel, picture: PictureChooser, finish: FinishStyle, account: AccountModel, theme: String, today: () -> LocalDate, doors: SettingsDoors, league: LeagueStore, newer: NewVersion?, atPrivacy: Boolean = false, back: () -> Unit,
) {
    val scroll = rememberScrollState()
    // Where it stands on the page, however far that's scrolled.
    var privacyAt by remember { mutableStateOf<Int?>(null) }
    SubPage(leaving(profile.waits, profile::save, profile::discard, back), "Settings", scroll = scroll, end = { SaveProfile(profile.waits) { profile.save() } }) {
    val mine by model.now.collectAsStateWithLifecycle()
    val trouble by model.trouble.collectAsStateWithLifecycle()
    val problem by model.problem.collectAsStateWithLifecycle()
    val moment by finish.known.collectAsStateWithLifecycle()
    LaunchedEffect(model) { model.load() }
    Shown { league.load() }
    val inLeague by league.known.collectAsStateWithLifecycle()
    if (atPrivacy) GoesTo(privacyAt, scroll, settled = moment)
    // With the rest once there's an answer again, if it's still unknown.
    LaunchedEffect(finish, mine) { if (!finish.known.value) finish.load() }
    DisposableEffect(model, profile, finish) {
        onDispose {
            model.left()
            profile.left()
            picture.away()
            finish.left()
        }
    }
    fun wrong(vararg of: Pick) = problem?.takeIf { it.first in of }?.second
    when (val known = mine) {
        null -> NoSettings(model)
        else -> {
            trouble?.let { OutOfDate(it, what = "settings") }
            val settings = known.settings
            ProfileCard(known.profile, profile, picture) { doors.open(GenresKey) }
            SettingsCard("Appearance", { ActionRow(null, "Theme and colors", theme, onClick = doors.theme) }, {
                ActionRow(null, "Make it yours", "A few quick picks: a theme, your picture, a bookcase, and where to find the rest.", onClick = doors.making)
            }, {
                PickRow("Icon size", IconSize.of(settings.iconSize), IconSize.entries, "Large makes the round buttons and the tabs bigger, and the website's buttons too.", wrong(Setting.Icons)) { model.set(Setting.Icons, it) }
            }, note = "Night or Paper, your colors, the glow and your bookcase's look are all in Theme and colors, and the website matches.")
            if (moment) FinishCard(finish, today)
            SettingsCard(
                "Reading",
                { PickRow("I usually read", UsualFormat.of(settings.defaultFormat), UsualFormat.entries, "New books in your library start with this format.", wrong(Setting.Format)) { model.set(Setting.Format, it) } },
                { PickRow("Log progress in", ProgressUnit.of(settings.progressUnit), ProgressUnit.entries, "How logging opens for a book you read on paper. You can switch there.", wrong(Setting.Progress)) { model.set(Setting.Progress, it) } },
                { SettingSwitch("Spoiler shield on new books", "The shield hides club discussion past where you are.", settings.spoilerShield, wrong(Setting.Shield)) { model.set(Setting.Shield, it) } },
                { SettingSwitch("Filter strong language", null, known.profile.filterProfanity, wrong(Setting.FilterWords)) { model.set(Setting.FilterWords, it) } },
                { ActionRow(null, "Import from Goodreads and more", onClick = { doors.open(ImportKey) }) },
                { ActionRow(null, "Log Audible from a screenshot", onClick = { doors.open(AudibleKey) }) },
            )
            val sees = WhoSees.of(settings.shelfVisibility)
            Box(Modifier.onGloballyPositioned { privacyAt = (scroll.value + it.positionInRoot().y).roundToInt() }) { SettingsCard(
                "Privacy",
                { PickRow("Who can see my reading", sees, WhoSees.entries, sees.hint, wrong(Setting.WhoSees)) { model.set(Setting.WhoSees, it) } },
                { PublicPageSwitch(settings, wrong(Setting.PublicPage)) { model.set(Setting.PublicPage, it) } },
                { PickRow("Friend requests and club invites from", RequestsFrom.of(settings.friendRequestsFrom), RequestsFrom.entries, null, wrong(Setting.Requests)) { model.set(Setting.Requests, it) } },
                { PickRow("Who can message me", MessagesFrom.of(settings.messagesFrom), MessagesFrom.entries, MessagesFrom.HINT, wrong(Setting.Messages)) { model.set(Setting.Messages, it) } },
                {
                    SettingSwitch(
                        "Show when I'm reading", "People who can see your reading get a green ring on your picture while you read in the app or just after you log, and see when you were last active.",
                        settings.showReadingNow, wrong(Setting.Reading),
                    ) { model.set(Setting.Reading, it) }
                },
                inLeague.joined?.let { { LeagueSwitch(league, it) } },
                { SettingSwitch("Picked for you each week", WEEKLY_PICKS_HINT, settings.weeklyPicks, wrong(Setting.Picks)) { model.set(Setting.Picks, it) } },
            ) }
            NewsCard(settings.notify, problem) { pick, on -> model.set(pick, on) }
        }
    }
    // You can leave without a connection, and ask for help.
    AccountCard(account, mine?.profile?.username, today, doors)
    HelpCard(account, mine?.settings?.shareUsageStats, wrong(Setting.Stats)) { model.set(Setting.Stats, it) }
    AboutCard(account, newer, doors)
    }
}

/** Scrolls to what stands at [place] once it's there, until all above it has [settled] or you scroll yourself. */
@Composable
private fun GoesTo(place: Int?, scroll: ScrollState, settled: Boolean) {
    var there by rememberSaveable { mutableStateOf(false) }
    val yours by scroll.interactionSource.collectIsDraggedAsState()
    val clear = with(LocalDensity.current) { (LocalPageRoom.current.calculateTopPadding() + 68.dp).roundToPx() }
    LaunchedEffect(yours) { if (yours) there = true }
    LaunchedEffect(place, settled, there) {
        if (place == null || there) return@LaunchedEffect
        // What just came above it moves it first.
        repeat(2) { withFrameNanos {} }
        scroll.scrollTo((place - clear).coerceAtLeast(0))
        if (settled) there = true
    }
}

/** Whether you're [in the league][joined], where your friends see some of your week. What you choose shows at once, and goes back when it can't be saved. */
@Composable
private fun LeagueSwitch(league: LeagueStore, joined: Boolean) {
    val saving = rememberSaving("league in Settings")
    var chosen by rememberSaveable { mutableStateOf(joined) }
    DisposableEffect(saving) {
        saving.shown()
        onDispose { saving.left(league.notes::show) }
    }
    SettingSwitch(
        "Join the weekly friend league", "In the league, friends who have joined see your pages, days read and finishes for the week, and you see theirs. If your reading is set to Only me, they won't see you.",
        if (saving.busy) chosen else joined, (saving.answer as? Outcome.Failed)?.words,
    ) {
        if (saving.busy) return@SettingSwitch
        chosen = it
        saving.run { league.join(it) }
    }
}

/** Until they're there, or while they can't be. */
@Composable
internal fun NoSettings(model: SettingsModel) {
    val trouble by model.trouble.collectAsStateWithLifecycle()
    trouble.let {
        if (it == null) WhenSlow { Waiting("Loading your settings") }
        else EmptyNote(if (it == Old.Offline) "You're not connected. Connect to see your settings." else "Couldn't load your settings.") { PillButton("Try again", model::load, Modifier.widthIn(min = 160.dp)) }
    }
}

private fun SettingsModel.set(setting: Setting, choice: AccountChoice) = set(setting, choice.key?.let(::JsonPrimitive) ?: JsonNull)

internal fun SettingsModel.set(pick: Pick, on: Boolean) = set(pick, JsonPrimitive(on))

@Composable
internal fun SettingSwitch(label: String, note: String?, on: Boolean?, wrong: String?, change: (Boolean) -> Unit) {
    SwitchRow(label, note, on, change)
    Under(null, wrong)
}
