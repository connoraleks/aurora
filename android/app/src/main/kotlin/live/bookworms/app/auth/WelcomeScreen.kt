package live.bookworms.app.auth

import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.FlowRow
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.safeDrawingPadding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.remember
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.autofill.ContentType
import androidx.compose.ui.focus.FocusRequester
import androidx.compose.ui.focus.focusRequester
import androidx.compose.ui.platform.LocalSoftwareKeyboardController
import androidx.compose.ui.semantics.clearAndSetSemantics
import androidx.compose.ui.semantics.contentType
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.input.ImeAction
import androidx.compose.ui.text.input.KeyboardCapitalization
import androidx.compose.ui.unit.dp
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import live.bookworms.app.design.Avatar
import live.bookworms.app.design.GlassField
import live.bookworms.app.design.PickChip
import live.bookworms.app.design.PictureView
import live.bookworms.app.design.PillButton
import live.bookworms.app.design.TextButton
import live.bookworms.app.design.Theme
import live.bookworms.app.design.Wordmark
import live.bookworms.app.design.page
import live.bookworms.rules.HeardFrom
import live.bookworms.rules.Usernames

/** "Set up your profile": WelcomeView on the iPhone, word for word. Choosing another picture comes with profiles. */
@Composable
fun WelcomeScreen(model: WelcomeModel, signOut: () -> Unit) {
    val state by model.state.collectAsStateWithLifecycle()
    Box(Modifier.page(), contentAlignment = Alignment.TopCenter) {
        Column(
            Modifier.fillMaxSize().safeDrawingPadding().verticalScroll(rememberScrollState()).padding(horizontal = 24.dp, vertical = 44.dp),
            horizontalAlignment = Alignment.CenterHorizontally,
        ) {
            Column(Modifier.widthIn(max = 472.dp).fillMaxWidth(), verticalArrangement = Arrangement.spacedBy(18.dp)) {
                Wordmark(mark = 18.dp, size = 20, modifier = Modifier.padding(bottom = 12.dp))
                Text("Set up your profile", Modifier.semantics { heading() }, style = Theme.display(34))
                Text("This is how your friends and clubs will see you, and how they find you.", color = Theme.colors.inkMuted)
                YourPicture(state, model.name.text.toString())
                Boxes(model, state.loaded)
                HowYouHeard(state.heardFrom, model::choose)
                Error(state.error)
                PillButton("Continue", model::save, Modifier.padding(top = 6.dp).fillMaxWidth(), enabled = state.loaded, working = state.saving)
                TextButton("Sign out", signOut, Modifier.align(Alignment.CenterHorizontally), enabled = !state.saving, style = Theme.footnote)
            }
        }
    }
}

@Composable
private fun YourPicture(state: WelcomeState, name: String) {
    Row(horizontalArrangement = Arrangement.spacedBy(16.dp), verticalAlignment = Alignment.CenterVertically) {
        if (state.pictureUrl == null) PictureView(state.starter, Modifier.size(80.dp)) else Avatar(state.pictureUrl, name, Modifier.size(80.dp))
        Label("Your picture")
    }
}

@Composable
private fun Boxes(model: WelcomeModel, loaded: Boolean) {
    val (name, username) = remember { FocusRequester.createRefs() }
    val keyboard = LocalSoftwareKeyboardController.current
    LaunchedEffect(loaded) {
        if (loaded) (if (model.name.text.isEmpty()) name else username).requestFocus()
    }
    Column(verticalArrangement = Arrangement.spacedBy(6.dp)) {
        BoxLabel("Your name")
        GlassField(
            model.name, "First and last name",
            Modifier.focusRequester(name).semantics { contentType = ContentType.PersonFullName }, name = "Your name",
            keyboard = KeyboardOptions(capitalization = KeyboardCapitalization.Words, imeAction = ImeAction.Next),
            onSubmit = { username.requestFocus() },
        )
    }
    Column(verticalArrangement = Arrangement.spacedBy(6.dp)) {
        BoxLabel("Username")
        // The phone isn't told what this box is for: what it has saved as a username is your address.
        GlassField(
            model.username, "username", Modifier.focusRequester(username), name = "Username", before = "@",
            keyboard = KeyboardOptions(KeyboardCapitalization.None, autoCorrectEnabled = false, imeAction = ImeAction.Done),
            onSubmit = {
                keyboard?.hide()
                model.save()
            },
        )
        Text(Usernames.HINT, color = Theme.colors.inkFaint, style = Theme.footnote)
    }
}

/** One tap, fine to skip. */
@Composable
private fun HowYouHeard(answer: HeardFrom?, choose: (HeardFrom) -> Unit) {
    Column(Modifier.padding(top = 4.dp), verticalArrangement = Arrangement.spacedBy(8.dp)) {
        Label("How did you hear about Book Worms?")
        Text("Optional. It helps us find more readers like you.", color = Theme.colors.inkFaint, style = Theme.footnote)
        FlowRow(horizontalArrangement = Arrangement.spacedBy(8.dp), verticalArrangement = Arrangement.spacedBy(8.dp)) {
            for (choice in HeardFrom.entries) PickChip(choice.label, picked = choice == answer, onClick = { choose(choice) })
        }
    }
}

@Composable
private fun Label(words: String, modifier: Modifier = Modifier) =
    Text(words, modifier, color = Theme.colors.inkMuted, style = Theme.footnote.copy(fontWeight = FontWeight.SemiBold))

/** The box under it says the same to TalkBack, so this doesn't. */
@Composable
private fun BoxLabel(words: String) = Label(words, Modifier.clearAndSetSemantics {})
