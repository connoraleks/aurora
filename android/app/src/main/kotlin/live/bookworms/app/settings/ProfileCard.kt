package live.bookworms.app.settings

import androidx.activity.compose.BackHandler
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.foundation.text.input.InputTransformation
import androidx.compose.foundation.text.input.maxLengthTrim
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Modifier
import androidx.compose.ui.autofill.ContentType
import androidx.compose.ui.semantics.contentType
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.input.ImeAction
import androidx.compose.ui.text.input.KeyboardCapitalization
import androidx.compose.ui.unit.dp
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import kotlinx.coroutines.launch
import live.bookworms.app.design.ActionRow
import live.bookworms.app.design.FormPart
import live.bookworms.app.design.GlassField
import live.bookworms.app.design.Question
import live.bookworms.app.design.SmallPill
import live.bookworms.app.design.TitledCard
import live.bookworms.app.library.Outcome

/** As much as the database takes. */
private val Bio = InputTransformation.maxLengthTrim(500)

/** What you say about yourself, as others see it. */
@Composable
internal fun ProfileCard(profile: ProfileModel, genres: () -> Unit) = TitledCard("Profile") {
    val picked by profile.genres.collectAsStateWithLifecycle()
    val problem by profile.problem.collectAsStateWithLifecycle()
    val scope = rememberCoroutineScope()
    FormPart("Your name, username, picture and bio are visible to people signed in to Book Worms. If you let anyone open your page, people without an account see your name, username and picture too.", problem) {
        Column(verticalArrangement = Arrangement.spacedBy(12.dp)) {
            GlassField(
                profile.name, "Name", Modifier.semantics { contentType = ContentType.PersonFullName },
                keyboard = KeyboardOptions(capitalization = KeyboardCapitalization.Words, imeAction = ImeAction.Done), onChange = profile::typed,
            )
            GlassField(
                profile.username, "username", name = "Username", before = "@",
                keyboard = KeyboardOptions(KeyboardCapitalization.None, autoCorrectEnabled = false, imeAction = ImeAction.Done), onChange = profile::typed,
                onSubmit = { scope.launch { profile.save() } },
            )
            GlassField(profile.bio, "Bio: what do you like to read?", name = "Bio", lines = 6, keyboard = KeyboardOptions(KeyboardCapitalization.Sentences), typed = Bio, onChange = profile::typed)
        }
        ActionRow(null, "Favorite genres", picked.orEmpty().joinToString().ifEmpty { "None" }, onClick = genres)
    }
}

/** Saves what doesn't save by itself, while something [waits]. */
@Composable
internal fun SaveProfile(waits: Boolean, save: suspend () -> Unit) {
    val scope = rememberCoroutineScope()
    var saving by remember { mutableStateOf(false) }
    if (waits) SmallPill("Save", {
        scope.launch {
            saving = true
            try {
                save()
            } finally {
                saving = false
            }
        }
    }, enabled = !saving, strong = true)
}

/** The way [back], which asks first while something waits to be saved. */
@Composable
internal fun leaving(profile: ProfileModel, back: () -> Unit): () -> Unit {
    val scope = rememberCoroutineScope()
    var asks by rememberSaveable { mutableStateOf(false) }
    BackHandler(profile.waits) { asks = true }
    if (asks) Question("Save your changes?", "Discard", {
        profile.discard()
        back()
    }, keep = "Keep editing", other = "Save" to { scope.launch { if (profile.save() is Outcome.Saved) back() } }, loses = false) { asks = false }
    return { if (profile.waits) asks = true else back() }
}
