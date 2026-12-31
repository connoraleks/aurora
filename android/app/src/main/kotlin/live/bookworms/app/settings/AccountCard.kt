package live.bookworms.app.settings

import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.text.selection.SelectionContainer
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Modifier
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import java.time.LocalDate
import live.bookworms.app.auth.PasswordForm
import live.bookworms.app.data.Session
import live.bookworms.app.design.ActionRow
import live.bookworms.app.design.AppSheet
import live.bookworms.app.design.Problem
import live.bookworms.app.design.Question
import live.bookworms.app.design.Theme
import live.bookworms.app.design.rememberSaving
import live.bookworms.app.library.BookActions
import live.bookworms.app.library.Outcome
import live.bookworms.app.shell.NewsKey

/** Who you are here, how you get in, your files, and the ways out. [username] is null until it's known. */
@Composable
internal fun AccountCard(model: AccountModel, username: String?, today: () -> LocalDate, doors: SettingsDoors) {
    val session by model.session.collectAsStateWithLifecycle()
    val signedIn = session as? Session.SignedIn
    val change = if (signedIn?.hasPassword == true) "Change password" else "Set a password"
    var newPassword by rememberSaveable { mutableStateOf(false) }
    var leaves by rememberSaveable { mutableStateOf(false) }
    var deletes by rememberSaveable { mutableStateOf(false) }
    SettingsCard(
        "Account",
        signedIn?.email?.let { email ->
            {
                Column(Modifier.padding(vertical = 8.dp), verticalArrangement = Arrangement.spacedBy(2.dp)) {
                    Text("Signed in as", color = Theme.colors.ink, style = Theme.callout.copy(fontWeight = FontWeight.SemiBold))
                    SelectionContainer { Text(email, color = Theme.colors.inkMuted, style = Theme.callout) }
                }
            }
        },
        {
            ActionRow(null, change) { newPassword = true }
            Under(if (signedIn?.hasPassword == true) "Sign in with your password or a code sent to your email." else "You sign in with a code sent to your email. Add a password to sign in without waiting for it.")
        },
        { ActionRow(null, "What's new") { doors.open(NewsKey) } },
        { SavedFileRow(model.data, today) },
        { SavedFileRow(model.library, today) },
        { ActionRow(null, "Sign out", lead = false) { leaves = true } },
        { ActionRow(null, "Delete account…", color = Theme.colors.danger) { deletes = true } },
    )
    if (newPassword) PasswordSheet(change, signedIn?.email, model) { newPassword = false }
    if (leaves) Question("Sign out of Book Worms?", "Sign out", doors.signOut) { leaves = false }
    if (deletes) {
        if (username == null) Problem(BookActions.OFFLINE) { deletes = false } else DeleteAccountSheet(username, model, doors.signOut) { deletes = false }
    }
}

@Composable
private fun PasswordSheet(title: String, email: String?, model: AccountModel, close: () -> Unit) {
    // What it's for stays while it goes, also when there's a password by then.
    val name by rememberSaveable { mutableStateOf(title) }
    val saving = rememberSaving("password")
    AppSheet(name, close = {
        saving.left { model.notes.show(it) }
        close()
    }, done = saving.answer == Outcome.Saved) {
        Column(verticalArrangement = Arrangement.spacedBy(14.dp)) {
            PasswordForm(email, model.password, (saving.answer as? Outcome.Failed)?.words, saving.busy) { saving.run { model.savePassword() } }
        }
    }
}
