package live.bookworms.app.settings

import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.foundation.text.input.rememberTextFieldState
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.text.input.ImeAction
import androidx.compose.ui.text.input.KeyboardCapitalization
import androidx.compose.ui.unit.dp
import live.bookworms.app.R
import live.bookworms.app.book.Heading
import live.bookworms.app.design.AppSheet
import live.bookworms.app.design.FormPart
import live.bookworms.app.design.GlassField
import live.bookworms.app.design.LinkText
import live.bookworms.app.design.PillButton
import live.bookworms.app.design.PillKind
import live.bookworms.app.design.TextIcon
import live.bookworms.app.design.Theme
import live.bookworms.app.design.openLink
import live.bookworms.app.design.rememberSaving
import live.bookworms.app.library.Outcome

/** What goes, what stays, and your [username] to type before it's done (DeleteAccountSheet on the iPhone). */
@Composable
internal fun DeleteAccountSheet(username: String, model: AccountModel, signOut: () -> Unit, close: () -> Unit) {
    val typed = rememberTextFieldState()
    val deleting = rememberSaving("delete account")
    val gone = deleting.answer == Outcome.Saved
    var apple by remember { mutableStateOf(false) }
    val app = LocalContext.current
    LaunchedEffect(model) { apple = model.joinedWithApple() }
    AppSheet("Delete account", close = {
        deleting.left { model.notes.show(it) }
        close()
    }) {
        Column(verticalArrangement = Arrangement.spacedBy(12.dp)) {
            Line(R.drawable.remove, "Your profile, library, progress, reviews, goals and settings are erased. This can't be undone.")
            Line(R.drawable.tab_social, "Clubs you own pass to the longest-standing admin or member. Clubs with nobody else are deleted.")
            Line(R.drawable.comment, "Your discussion comments stay in their clubs, shown as from a deleted account.")
            if (apple) LinkText("Signed in with Apple? Take Book Worms off your Apple Account yourself, under ", "Apple Account → Sign in with Apple.", Theme.callout) { app.openLink("https://account.apple.com/account/manage") }
        }
        FormPart(wrong = (deleting.answer as? Outcome.Failed)?.words) {
            Heading("Type $username to confirm")
            GlassField(typed, username, name = "Type $username to confirm", enabled = !deleting.busy && !gone, keyboard = KeyboardOptions(KeyboardCapitalization.None, autoCorrectEnabled = false, imeAction = ImeAction.Done))
        }
        val busy = deleting.busy || gone
        PillButton(
            if (busy) "Deleting…" else "Delete my account", { deleting.run { model.delete(signOut) } }, Modifier.fillMaxWidth(),
            enabled = !busy && AccountModel.means(typed.text, username), kind = PillKind.Secondary, ink = Theme.colors.danger,
        )
    }
}

@Composable
private fun Line(icon: Int, words: String) = Row(horizontalArrangement = Arrangement.spacedBy(12.dp)) {
    TextIcon(icon, 22.dp, Theme.colors.inkMuted)
    Text(words, Modifier.weight(1f).padding(top = 1.dp), color = Theme.colors.inkMuted, style = Theme.callout)
}
