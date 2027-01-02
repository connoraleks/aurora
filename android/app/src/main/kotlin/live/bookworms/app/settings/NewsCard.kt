package live.bookworms.app.settings

import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.padding
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.ui.Modifier
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import kotlinx.serialization.json.JsonElement
import live.bookworms.app.design.SwitchRow
import live.bookworms.app.design.Theme
import live.bookworms.rules.NotifyCategory
import live.bookworms.rules.NotifyChannel
import live.bookworms.rules.NotifyPrefs

/** Which news comes by email too (NotificationSettingsSection on the iPhone): what's [stored]. [problem]: the choice that couldn't be saved, and why. */
@Composable
internal fun NewsCard(stored: JsonElement, problem: Pair<Pick, String>?, set: (Pick, Boolean) -> Unit) {
    val prefs = NotifyPrefs(stored)
    val rows = NotifyCategory.entries.filter { it.emailed }.map<NotifyCategory, @Composable () -> Unit> { news ->
        {
            val pick = NewsPick(news, NotifyChannel.Email)
            Column(Modifier.padding(top = 8.dp)) {
                Column(verticalArrangement = Arrangement.spacedBy(2.dp)) {
                    Text(news.label, color = Theme.colors.ink, style = Theme.callout.copy(fontWeight = FontWeight.SemiBold))
                    Text(news.hint, color = Theme.colors.inkMuted, style = Theme.footnote)
                }
                // Eight of them have the same word, so each also says which it is.
                SwitchRow("Email", null, prefs[news, NotifyChannel.Email], { set(pick, it) }, Modifier.semantics { contentDescription = "${news.label}, Email" })
                Under(null, problem?.takeIf { it.first == pick }?.second)
            }
        }
    }
    SettingsCard("Notifications", *rows.toTypedArray(), note = "Everything shows in the app (New for you on Home, and the bell). Club posts never include anything past where you are.")
}
