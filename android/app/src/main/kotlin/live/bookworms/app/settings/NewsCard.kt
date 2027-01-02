package live.bookworms.app.settings

import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.padding
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import kotlinx.serialization.json.JsonElement
import live.bookworms.app.R
import live.bookworms.app.design.ActionRow
import live.bookworms.app.design.SwitchRow
import live.bookworms.app.design.Theme
import live.bookworms.app.design.openAlertSettings
import live.bookworms.app.push.AlertState
import live.bookworms.app.push.Alerts
import live.bookworms.app.push.LocalAlerts
import live.bookworms.app.push.rememberTurnOn
import live.bookworms.rules.NotifyCategory
import live.bookworms.rules.NotifyChannel
import live.bookworms.rules.NotifyPrefs

/**
 * Whether this phone takes alerts, and which news comes as one or by email (NotificationSettingsSection on the
 * iPhone): what's [stored]. A copy of the app without push says nothing of it. [problem]: the choice that
 * couldn't be saved, and why.
 */
@Composable
internal fun NewsCard(stored: JsonElement, problem: Pair<Pick, String>?, set: (Pick, Boolean) -> Unit) {
    val alerts = LocalAlerts.current
    val state = alerts?.state?.collectAsStateWithLifecycle()?.value ?: AlertState.Nowhere
    val pushes = state != AlertState.Nowhere
    val prefs = NotifyPrefs(stored)
    val rows = NotifyCategory.entries.filter { pushes || it.emailed }.map<NotifyCategory, @Composable () -> Unit> { news ->
        {
            Column(Modifier.padding(top = 8.dp)) {
                Column(verticalArrangement = Arrangement.spacedBy(2.dp)) {
                    Text(news.label, color = Theme.colors.ink, style = Theme.callout.copy(fontWeight = FontWeight.SemiBold))
                    Text(news.hint, color = Theme.colors.inkMuted, style = Theme.footnote)
                }
                // All of them have the same two words, so each also says which it is.
                val channel = @Composable { word: String, channel: NotifyChannel, modifier: Modifier ->
                    SwitchRow(word, null, prefs[news, channel], { set(NewsPick(news, channel), it) }, modifier.semantics { contentDescription = "${news.label}, $word" })
                }
                val push = @Composable { modifier: Modifier -> if (pushes) channel("Push", NotifyChannel.Push, modifier) }
                val email = @Composable { modifier: Modifier -> if (news.emailed) channel("Email", NotifyChannel.Email, modifier) }
                if (Theme.largeText) {
                    push(Modifier)
                    email(Modifier)
                } else Row(horizontalArrangement = Arrangement.spacedBy(24.dp)) {
                    push(Modifier.weight(1f))
                    email(Modifier.weight(1f))
                }
                Under(null, problem?.takeIf { (pick) -> pick is NewsPick && pick.news == news }?.second)
            }
        }
    }
    SettingsCard(
        "Notifications", alerts?.let { thisPhone(it, state) }, *rows.toTypedArray(),
        note = "Everything shows in the app (New for you on Home, and the bell). ${if (pushes) "Push needs notifications allowed for Book Worms. " else ""}Club posts never include anything past where you are.",
    )
}

/** What's left to do before alerts come here, or why they can't. Null when they do. */
private fun thisPhone(alerts: Alerts, state: AlertState): (@Composable () -> Unit)? = when (state) {
    AlertState.NotAsked -> ({ ActionRow(R.drawable.bell, "Turn on notifications", lead = false, color = Theme.colors.accent, onClick = rememberTurnOn(alerts)) })
    AlertState.Off -> ({
        val context = LocalContext.current
        ActionRow(R.drawable.bell, "Allow notifications in Android Settings", color = Theme.colors.accent) { context.openAlertSettings() }
    })
    AlertState.NoGoogle -> ({ Text("This phone doesn't have Google's services, so alerts can't reach it.", Modifier.padding(vertical = 8.dp), color = Theme.colors.ink, style = Theme.callout) })
    AlertState.On, AlertState.Nowhere -> null
}
