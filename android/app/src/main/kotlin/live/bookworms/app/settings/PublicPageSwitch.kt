package live.bookworms.app.settings

import androidx.compose.foundation.layout.Column
import androidx.compose.runtime.Composable
import androidx.compose.runtime.DisposableEffect
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import live.bookworms.app.data.AccountSettings
import live.bookworms.app.design.GlassPanel
import live.bookworms.app.design.SwitchRow
import live.bookworms.rules.PublicPageWords
import live.bookworms.rules.WhoSees

/** Opens your page to people without an account. While your reading is yours alone it's closed whatever you chose, and keeps that for later. */
@Composable
internal fun PublicPageSwitch(settings: AccountSettings, wrong: String?, change: (Boolean) -> Unit) = Column {
    val sees = WhoSees.of(settings.shelfVisibility)
    val can = sees != WhoSees.OnlyMe
    SwitchRow(PublicPageWords.SWITCH, PublicPageWords.hint(sees), settings.publicPage && can, change, enabled = can)
    Under(null, wrong)
}

/** The same on your library card, which leads to that page. There's none until your settings are known. */
@Composable
internal fun PublicPagePanel(model: SettingsModel) {
    val mine by model.now.collectAsStateWithLifecycle()
    val problem by model.problem.collectAsStateWithLifecycle()
    LaunchedEffect(model) { model.load() }
    DisposableEffect(model) { onDispose { model.left() } }
    mine?.let { known -> GlassPanel { PublicPageSwitch(known.settings, problem?.takeIf { it.first == Setting.PublicPage }?.second) { model.set(Setting.PublicPage, it) } } }
}
