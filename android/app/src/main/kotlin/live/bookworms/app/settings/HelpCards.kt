package live.bookworms.app.settings

import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.foundation.text.input.InputTransformation
import androidx.compose.foundation.text.input.maxLengthTrim
import androidx.compose.foundation.text.input.rememberTextFieldState
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.text.input.KeyboardCapitalization
import androidx.compose.ui.unit.dp
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import live.bookworms.app.BuildConfig
import live.bookworms.app.book.Heading
import live.bookworms.app.design.ActionRow
import live.bookworms.app.design.AppSheet
import live.bookworms.app.design.FormPart
import live.bookworms.app.design.GlassField
import live.bookworms.app.design.NO_BROWSER
import live.bookworms.app.design.PillButton
import live.bookworms.app.design.SUPPORT
import live.bookworms.app.design.copyWords
import live.bookworms.app.design.openLink
import live.bookworms.app.design.rememberSaving
import live.bookworms.app.design.writeTo
import live.bookworms.app.library.Outcome
import live.bookworms.app.news.NewVersion
import live.bookworms.app.news.UpdateRow
import live.bookworms.app.shell.AcknowledgementsKey
import live.bookworms.app.shell.CreditsKey
import live.bookworms.app.usage.CountSheet
import live.bookworms.rules.Screen

/** Telling us what's wrong or missing, and whether the app may. [shares] is null until it's known. */
@Composable
internal fun HelpCard(model: AccountModel, shares: Boolean?, wrong: String?, share: (Boolean) -> Unit) {
    var writes by rememberSaveable { mutableStateOf(false) }
    SettingsCard(
        "Help improve Book Worms",
        { ActionRow(null, "Send feedback") { writes = true } },
        shares?.let {
            {
                SettingSwitch(
                    "Share anonymous usage stats and crash reports",
                    "Counts like “someone opened Library” help us see what's hard to use, and crash reports help us fix what breaks. Never your name, books, clubs or anything you type. This switch covers the website and the app.",
                    it, wrong, share,
                )
            }
        },
    )
    if (writes) FeedbackSheet(model) { writes = false }
}

/** A note straight to the people who make Book Worms (FeedbackView on the iPhone). */
@Composable
private fun FeedbackSheet(model: AccountModel, close: () -> Unit) {
    CountSheet(Screen.SendFeedback)
    val words = rememberTextFieldState()
    val saving = rememberSaving("feedback")
    val done = saving.done(false)
    LaunchedEffect(done) { if (done) model.notes.show("Thanks! We read every note.") }
    AppSheet("Send feedback", close = {
        saving.left { model.notes.show(it) }
        close()
    }, unsaved = words.text.isNotBlank(), done = done) {
        Column(verticalArrangement = Arrangement.spacedBy(12.dp)) {
            Heading("What were you trying to do, and what happened?")
            FormPart(
                "Something confusing, broken, or missing? It goes straight to the people who make Book Worms, with your app version and phone model so we can find the problem.",
                (saving.answer as? Outcome.Failed)?.words,
            ) {
                GlassField(words, "", name = "Your feedback", lines = 10, least = 5, typed = Most, keyboard = KeyboardOptions(KeyboardCapitalization.Sentences))
                PillButton("Send", { saving.run { model.sendFeedback(words.text.trim().toString()) } }, Modifier.fillMaxWidth(), enabled = words.text.isNotBlank(), working = saving.busy)
            }
        }
    }
}

/** As much as the website takes (src/domain/feedback.ts). */
private val Most = InputTransformation.maxLengthTrim(2_000)

/** Where to ask, what's agreed, and whose work this is made with. */
@Composable
internal fun AboutCard(model: AccountModel, newer: NewVersion?, doors: SettingsDoors) {
    val reports by model.reports.collectAsStateWithLifecycle()
    LaunchedEffect(model) { model.lookForReports() }
    val app = LocalContext.current
    val say = { it: String -> model.notes.show(it) }
    @Composable fun Leads(label: String, to: String, value: String? = null) = ActionRow(null, label, value, lead = false) { if (!app.openLink(BuildConfig.WEBSITE + to)) say(NO_BROWSER) }
    SettingsCard(
        "About",
        newer?.let { { UpdateRow(it, doors.update) } },
        reports?.let { waiting -> { Leads("Reports inbox", "/reports", if (waiting == 0) "All clear" else "$waiting waiting") } },
        {
            ActionRow(null, "Contact support", SUPPORT, lead = false) {
                if (!app.writeTo(SUPPORT)) {
                    app.copyWords(SUPPORT)
                    say("There's no email app here. The address is copied.")
                }
            }
        },
        { Leads("Book Worms on the web", "") },
        { Leads("Help and support", "/support") },
        { Leads("How it's paid for", "/support#paid-for") },
        { Leads("Terms of Use", "/terms") },
        { Leads("Privacy Policy", "/privacy") },
        { ActionRow(null, "Book data credits") { doors.open(CreditsKey) } },
        { ActionRow(null, "Acknowledgements") { doors.open(AcknowledgementsKey) } },
        note = "Book Worms ${BuildConfig.VERSION_NAME}",
    )
}
