package live.bookworms.app.push

import android.Manifest
import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.activity.result.contract.ActivityResultContracts.RequestPermission
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.FlowRow
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.offset
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.IconButton
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.layout.onVisibilityChanged
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import androidx.lifecycle.compose.LifecycleResumeEffect
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import live.bookworms.app.R
import live.bookworms.app.design.GlassPanel
import live.bookworms.app.design.OnCard
import live.bookworms.app.design.PillButton
import live.bookworms.app.design.PillKind
import live.bookworms.app.design.SmallPill
import live.bookworms.app.design.TextIcon
import live.bookworms.app.design.Theme
import live.bookworms.app.design.floating
import live.bookworms.rules.PushAsk
import live.bookworms.rules.Words

/** Whether alerts come to this phone. Where they do, a reminder needs no word about where else it waits. */
@Composable
internal fun alertsAreOn(): Boolean = LocalAlerts.current?.state?.collectAsStateWithLifecycle()?.value == AlertState.On

/** Turns alerts on, with Android's own question where it has one. */
@Composable
internal fun rememberTurnOn(alerts: Alerts): () -> Unit {
    val question = rememberLauncherForActivityResult(RequestPermission(), alerts::answered)
    return remember(alerts, question) { { if (alerts.mustAsk) question.launch(Manifest.permission.POST_NOTIFICATIONS) else alerts.answered(true) } }
}

/** The app's own question, where it may stand now. [isLast]: it won't be asked again. [seen] hears whether it's on screen. */
internal class Asking(val isLast: Boolean, val turnOn: () -> Unit, val notNow: () -> Unit, val seen: Modifier) {
    val no get() = if (isLast) "Don't ask again" else "Not now"
}

/** What asks [at] this place, or null when nothing should (PushAsk). */
@Composable
internal fun rememberAsking(at: PushAsk.Place): Asking? {
    val alerts = LocalAlerts.current ?: return null
    val ask by alerts.ask.collectAsStateWithLifecycle()
    val state by alerts.state.collectAsStateWithLifecycle()
    // Each return can be another day, and it counts those.
    var returns by remember { mutableIntStateOf(0) }
    LifecycleResumeEffect(alerts) {
        returns++
        onPauseOrDispose {}
    }
    var visible by remember { mutableStateOf(false) }
    val turnOn = rememberTurnOn(alerts)
    val asks = remember(ask, state, returns) { alerts.asks(at) }
    LaunchedEffect(asks, visible, returns) { if (asks && visible) alerts.seen(at) }
    // Half of it, so one nobody scrolled to isn't counted as one they left alone.
    return if (asks) Asking(ask.isLast, turnOn, alerts::notNow, Modifier.onVisibilityChanged(minFractionVisible = 0.5f) { visible = it }) else null
}

/** Asks in context, before Android does, which takes only two noes (PushAskCard on the iPhone). When and where: PushAsk. */
@Composable
internal fun PushAskCard(at: PushAsk.Place) {
    rememberAsking(at)?.let { PushAskCard(it) }
}

/** [friendsOnly]: on Home, for somebody with friends but no club yet. */
@Composable
internal fun PushAskCard(asking: Asking, modifier: Modifier = Modifier, friendsOnly: Boolean = false) = GlassPanel(modifier.then(asking.seen).fillMaxWidth()) {
    Column(verticalArrangement = Arrangement.spacedBy(10.dp)) {
        Row(horizontalArrangement = Arrangement.spacedBy(10.dp)) {
            TextIcon(R.drawable.bell, 22.dp, Theme.colors.accent)
            Text(if (friendsOnly) "Know when a friend writes" else "Know when your club votes or posts", Modifier.semantics { heading() }, color = Theme.colors.ink, style = Theme.body.copy(fontWeight = FontWeight.SemiBold))
        }
        // What an alert is for, and no more than is so: a club's chat sends one until it's opened.
        Text(
            (if (friendsOnly) "Messages and friend requests." else "Votes, meetings, replies, and the first new message in the chat.") + " You can choose which in Settings.",
            color = Theme.colors.inkMuted, style = Theme.callout,
        )
        val wide = if (Theme.largeText) Modifier.fillMaxWidth() else Modifier
        FlowRow(Modifier.padding(top = 4.dp), horizontalArrangement = Arrangement.spacedBy(10.dp), verticalArrangement = Arrangement.spacedBy(10.dp)) {
            PillButton("Turn on", asking.turnOn, wide.semantics { contentDescription = "Turn on notifications" })
            PillButton(asking.no, asking.notNow, wide, PillKind.Secondary)
        }
    }
}

/**
 * The same question in a conversation with a friend, as one slim line at its top (PushAskBanner). It takes
 * room of its own there: the messages start under it, and the box you write in is at the other end.
 */
@Composable
internal fun PushAskBanner(name: String) {
    val asking = rememberAsking(PushAsk.Place.Chat) ?: return
    val words = @Composable { modifier: Modifier ->
        Row(modifier, horizontalArrangement = Arrangement.spacedBy(8.dp), verticalAlignment = Alignment.CenterVertically) {
            TextIcon(R.drawable.bell, 18.dp, Theme.colors.accent)
            Text("Know when ${Words.firstName(name)} writes", color = Theme.colors.ink, style = Theme.footnote.copy(fontWeight = FontWeight.Medium))
        }
    }
    val turnOn = @Composable { SmallPill("Turn on", asking.turnOn, says = "Turn on notifications") }
    OnCard {
        Row(
            Modifier.fillMaxWidth().then(asking.seen).floating(RoundedCornerShape(16.dp)).padding(start = 14.dp), horizontalArrangement = Arrangement.spacedBy(6.dp),
            verticalAlignment = if (Theme.largeText) Alignment.Top else Alignment.CenterVertically,
        ) {
            // The words over the button in large text, where one line has no room for both.
            if (Theme.largeText) Column(Modifier.weight(1f).padding(vertical = 12.dp), verticalArrangement = Arrangement.spacedBy(8.dp)) {
                words(Modifier)
                turnOn()
            } else {
                words(Modifier.weight(1f).padding(vertical = 8.dp))
                turnOn()
            }
            IconButton(asking.notNow, Modifier.offset(x = (-2).dp).size(48.dp).semantics { contentDescription = asking.no }) { TextIcon(R.drawable.close, 18.dp, Theme.colors.inkMuted) }
        }
    }
}
