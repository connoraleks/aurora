package live.bookworms.app.auth

import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.foundation.text.input.TextFieldState
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.ModalBottomSheet
import androidx.compose.material3.SheetValue
import androidx.compose.material3.Text
import androidx.compose.material3.rememberBottomSheetState
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.remember
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.autofill.ContentType
import androidx.compose.ui.platform.LocalAutofillManager
import androidx.compose.ui.semantics.contentType
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.input.ImeAction
import androidx.compose.ui.text.input.KeyboardType
import androidx.compose.ui.unit.dp
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import live.bookworms.app.design.GlassField
import live.bookworms.app.design.PillButton
import live.bookworms.app.design.TextButton
import live.bookworms.app.design.Theme
import live.bookworms.app.design.staysUnlessPulled

/** After signing in with a code: a password, so the next phone needs no code. */
@OptIn(ExperimentalMaterial3Api::class)
@Composable
fun SetPasswordSheet(model: AuthModel, email: String?) {
    val state by model.state.collectAsStateWithLifecycle()
    ModalBottomSheet(
        onDismissRequest = model::notNow,
        sheetState = rememberBottomSheetState(SheetValue.Hidden, enabledValues = setOf(SheetValue.Hidden, SheetValue.Expanded)),
        containerColor = Theme.card.surfaceRaised,
        contentColor = Theme.card.ink,
    ) {
        Column(
            Modifier.align(Alignment.CenterHorizontally).widthIn(max = 488.dp).fillMaxWidth().staysUnlessPulled().verticalScroll(rememberScrollState()).padding(horizontal = 24.dp).padding(bottom = 16.dp),
            verticalArrangement = Arrangement.spacedBy(14.dp),
        ) {
            Text("Add a password?", Modifier.semantics { heading() }, style = Theme.display(28))
            PasswordForm(email, model.newPassword, state.passwordError, state.working, model::savePassword)
            TextButton("Not now", model::notNow, Modifier.align(Alignment.CenterHorizontally), enabled = !state.working)
        }
    }
}

/** A new password for [email]'s account, and its Save. */
@Composable
internal fun PasswordForm(email: String?, password: TextFieldState, wrong: String?, working: Boolean, save: () -> Unit) {
    val autofill = LocalAutofillManager.current
    val ready = !working && password.text.length >= AuthModel.MIN_PASSWORD
    fun go() {
        if (!ready) return
        autofill?.commit()
        save()
    }
    Text("Sign in faster next time, on any device.", color = Theme.colors.inkMuted)
    // Tells the phone which account the new password belongs to.
    if (email != null) GlassField(remember(email) { TextFieldState(email) }, "Email", Modifier.semantics { contentType = ContentType.Username }, enabled = false)
    GlassField(
        password, "New password (at least ${AuthModel.MIN_PASSWORD} characters)",
        Modifier.takesFocus().semantics { contentType = ContentType.NewPassword }, secret = true,
        keyboard = KeyboardOptions(autoCorrectEnabled = false, keyboardType = KeyboardType.Password, imeAction = ImeAction.Done),
        onSubmit = ::go,
    )
    Error(wrong)
    PillButton("Save password", ::go, Modifier.fillMaxWidth(), enabled = ready, working = working)
}
