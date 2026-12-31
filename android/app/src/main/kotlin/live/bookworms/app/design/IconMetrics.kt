package live.bookworms.app.design

import androidx.compose.runtime.staticCompositionLocalOf
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp

/** How big the app's own round buttons and tabs are drawn (IconMetrics.swift). Your account says which: Settings, "Icon size". */
class IconMetrics private constructor(val round: Dp, val glyph: Dp, val tab: Dp) {
    companion object {
        val Standard = IconMetrics(round = 48.dp, glyph = 24.dp, tab = 26.dp)
        val Large = IconMetrics(round = 54.dp, glyph = 28.dp, tab = 30.dp)
    }
}

val LocalIconMetrics = staticCompositionLocalOf { IconMetrics.Standard }
