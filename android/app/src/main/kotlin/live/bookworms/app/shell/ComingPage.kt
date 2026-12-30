package live.bookworms.app.shell

import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.staticCompositionLocalOf
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import live.bookworms.app.design.Theme
import live.bookworms.app.settings.SettingsGear

/** The room a tab's page leaves at its edges, for the phone's own bars and the app's tabs. A page scrolls under them. */
val LocalPageRoom = staticCompositionLocalOf { PaddingValues() }

/** The name at the top of a tab. */
@Composable
fun PageTitle(words: String, modifier: Modifier = Modifier) =
    Text(words, modifier.semantics { heading() }, style = TextStyle(fontSize = 33.sp, lineHeight = 40.sp, fontWeight = FontWeight.Bold))

/** With the way to Settings at its end. */
@Composable
fun TabTitle(words: String, modifier: Modifier = Modifier) = Row(modifier.fillMaxWidth(), horizontalArrangement = Arrangement.spacedBy(12.dp), verticalAlignment = Alignment.CenterVertically) {
    PageTitle(words, Modifier.weight(1f))
    SettingsGear()
}

/** A tab that isn't built yet says what will be there. [more] goes under it. */
@Composable
fun ComingPage(title: String, line: String, more: @Composable () -> Unit = {}) {
    Column(
        Modifier.fillMaxSize().verticalScroll(rememberScrollState()).padding(LocalPageRoom.current).padding(top = 20.dp, bottom = 24.dp),
        verticalArrangement = Arrangement.spacedBy(8.dp),
    ) {
        TabTitle(title)
        Text(line, Modifier.widthIn(max = 520.dp), color = Theme.colors.inkMuted)
        more()
    }
}
