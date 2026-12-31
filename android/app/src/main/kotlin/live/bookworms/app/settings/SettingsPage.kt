package live.bookworms.app.settings

import androidx.compose.foundation.layout.widthIn
import androidx.compose.runtime.Composable
import androidx.compose.runtime.DisposableEffect
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.ui.Modifier
import androidx.compose.ui.unit.dp
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import java.time.LocalDate
import kotlinx.serialization.json.JsonNull
import kotlinx.serialization.json.JsonPrimitive
import live.bookworms.app.design.ActionRow
import live.bookworms.app.design.EmptyNote
import live.bookworms.app.design.PillButton
import live.bookworms.app.design.SwitchRow
import live.bookworms.app.design.Waiting
import live.bookworms.app.finish.FinishStyle
import live.bookworms.app.library.Old
import live.bookworms.app.library.OutOfDate
import live.bookworms.app.library.WhenSlow
import live.bookworms.app.news.NewVersion
import live.bookworms.app.shell.AudibleKey
import live.bookworms.app.shell.GenresKey
import live.bookworms.app.shell.ImportKey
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
class SettingsDoors(val open: (OpenedPage) -> Unit, val signOut: () -> Unit, val update: () -> Unit, val theme: () -> Unit)

/** Settings (SettingsView on the iPhone), a card for each of its sections. The app wears [theme]. A [newer] version is out, or null. */
@Composable
fun SettingsPage(
    model: SettingsModel, profile: ProfileModel, finish: FinishStyle, account: AccountModel, theme: String, today: () -> LocalDate, doors: SettingsDoors, newer: NewVersion?, back: () -> Unit,
) = SubPage(leaving(profile, back), "Settings", end = { SaveProfile(profile.waits) { profile.save() } }) {
    val mine by model.now.collectAsStateWithLifecycle()
    val trouble by model.trouble.collectAsStateWithLifecycle()
    val problem by model.problem.collectAsStateWithLifecycle()
    val moment by finish.known.collectAsStateWithLifecycle()
    LaunchedEffect(model) { model.load() }
    // With the rest once there's an answer again, if it's still unknown.
    LaunchedEffect(finish, mine) { if (!finish.known.value) finish.load() }
    DisposableEffect(model, profile, finish) {
        onDispose {
            model.left()
            profile.left()
            finish.left()
        }
    }
    fun wrong(vararg of: Setting) = problem?.takeIf { it.first in of }?.second
    when (val known = mine) {
        null -> NoSettings(model)
        else -> {
            trouble?.let { OutOfDate(it, what = "settings") }
            val settings = known.settings
            ProfileCard(profile) { doors.open(GenresKey) }
            SettingsCard("Appearance", { ActionRow(null, "Theme and colors", theme, onClick = doors.theme) }, {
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
            SettingsCard(
                "Privacy",
                { PickRow("Who can see my reading", sees, WhoSees.entries, sees.hint, wrong(Setting.WhoSees)) { model.set(Setting.WhoSees, it) } },
                { PickRow("Friend requests and club invites from", RequestsFrom.of(settings.friendRequestsFrom), RequestsFrom.entries, null, wrong(Setting.Requests)) { model.set(Setting.Requests, it) } },
                { PickRow("Who can message me", MessagesFrom.of(settings.messagesFrom), MessagesFrom.entries, MessagesFrom.HINT, wrong(Setting.Messages)) { model.set(Setting.Messages, it) } },
                {
                    SettingSwitch(
                        "Show when I'm reading", "People who can see your reading get a green ring on your picture while you read in the app or just after you log, and see when you were last active.",
                        settings.showReadingNow, wrong(Setting.Reading),
                    ) { model.set(Setting.Reading, it) }
                },
                { SettingSwitch("Picked for you each week", WEEKLY_PICKS_HINT, settings.weeklyPicks, wrong(Setting.Picks)) { model.set(Setting.Picks, it) } },
            )
        }
    }
    // You can leave without a connection, and ask for help.
    AccountCard(account, mine?.profile?.username, today, doors)
    HelpCard(account, mine?.settings?.shareUsageStats, wrong(Setting.Stats)) { model.set(Setting.Stats, it) }
    AboutCard(account, newer, doors)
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

private fun SettingsModel.set(setting: Setting, on: Boolean) = set(setting, JsonPrimitive(on))

@Composable
internal fun SettingSwitch(label: String, note: String?, on: Boolean, wrong: String?, change: (Boolean) -> Unit) {
    SwitchRow(label, note, on, change)
    Under(null, wrong)
}
