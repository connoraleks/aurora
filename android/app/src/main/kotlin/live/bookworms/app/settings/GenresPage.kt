package live.bookworms.app.settings

import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.FlowRow
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.foundation.text.input.clearText
import androidx.compose.foundation.text.input.rememberTextFieldState
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.DisposableEffect
import androidx.compose.runtime.getValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.semantics.LiveRegionMode
import androidx.compose.ui.semantics.liveRegion
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.input.ImeAction
import androidx.compose.ui.text.input.KeyboardCapitalization
import androidx.compose.ui.unit.dp
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import live.bookworms.app.design.FormPart
import live.bookworms.app.design.GlassField
import live.bookworms.app.design.GlassPanel
import live.bookworms.app.design.PickChip
import live.bookworms.app.design.PillButton
import live.bookworms.app.design.PillKind
import live.bookworms.app.design.Theme
import live.bookworms.app.shell.SubPage
import live.bookworms.rules.FavoriteGenres

/** The genres you like most (GenrePicker on the iPhone). They save by themselves. */
@Composable
internal fun GenresPage(settings: SettingsModel, profile: ProfileModel, back: () -> Unit) = SubPage(back, "Favorite genres", end = { SaveProfile(profile.genresWait) { profile.saveGenres() } }) {
    val genres by profile.genres.collectAsStateWithLifecycle()
    val problem by profile.problem.collectAsStateWithLifecycle()
    DisposableEffect(profile) { onDispose { profile.left() } }
    val picked = genres ?: return@SubPage NoSettings(settings)
    val full = picked.size >= FavoriteGenres.MOST
    fun has(genre: String, among: List<String>) = among.any { it.equals(genre, ignoreCase = true) }
    GlassPanel {
        FormPart("They show on your profile, and Discover looks for more like them.", problem.takeIf { profile.genresWait }) {
            Column(verticalArrangement = Arrangement.spacedBy(16.dp)) {
                FlowRow(horizontalArrangement = Arrangement.spacedBy(8.dp), verticalArrangement = Arrangement.spacedBy(8.dp)) {
                    for (genre in FavoriteGenres.SUGGESTED + picked.filterNot { has(it, FavoriteGenres.SUGGESTED) }) {
                        val on = has(genre, picked)
                        PickChip(genre, on, { profile.pick(genre) }, enabled = on || !full)
                    }
                }
                val own = rememberTextFieldState()
                fun add() {
                    if (profile.add(own.text.toString())) own.clearText()
                }
                val field = @Composable { modifier: Modifier ->
                    GlassField(own, "Add your own", modifier, keyboard = KeyboardOptions(KeyboardCapitalization.Sentences, imeAction = ImeAction.Done), onSubmit = ::add)
                }
                val button = @Composable { PillButton("Add", ::add, kind = PillKind.Secondary, enabled = !full && own.text.isNotBlank()) }
                // Side by side there's no room left to type at the largest text sizes.
                if (Theme.largeText) {
                    field(Modifier)
                    button()
                } else {
                    Row(horizontalArrangement = Arrangement.spacedBy(12.dp), verticalAlignment = Alignment.CenterVertically) {
                        field(Modifier.weight(1f))
                        button()
                    }
                }
                Text(
                    if (full) "That's all ${FavoriteGenres.MOST}. Tap one to take it off." else "${picked.size} of ${FavoriteGenres.MOST} picked",
                    Modifier.semantics { liveRegion = LiveRegionMode.Polite }, color = Theme.colors.inkMuted, style = Theme.footnote,
                )
            }
        }
    }
}
