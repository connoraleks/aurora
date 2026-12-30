package live.bookworms.app.settings

import androidx.compose.runtime.Composable
import androidx.compose.runtime.staticCompositionLocalOf
import live.bookworms.app.R
import live.bookworms.app.design.RoundButton

/** Opens Settings from any tab's first page. */
val LocalSettingsDoor = staticCompositionLocalOf<(() -> Unit)?> { null }

/** Stands at the top right of every tab, as on the iPhone. */
@Composable
fun SettingsGear() {
    LocalSettingsDoor.current?.let { RoundButton(R.drawable.gear, "Settings", it) }
}
