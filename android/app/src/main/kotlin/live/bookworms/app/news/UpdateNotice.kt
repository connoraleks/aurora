package live.bookworms.app.news

import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.BoxWithConstraints
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.offset
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.safeDrawingPadding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.IconButton
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.SideEffect
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalView
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.LineBreak
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.dp
import androidx.compose.ui.window.Dialog
import androidx.compose.ui.window.DialogProperties
import androidx.compose.ui.window.DialogWindowProvider
import live.bookworms.app.R
import live.bookworms.app.design.ActionRow
import live.bookworms.app.design.GlassPanel
import live.bookworms.app.design.PillButton
import live.bookworms.app.design.SmallPill
import live.bookworms.app.design.TextButton
import live.bookworms.app.design.TextIcon
import live.bookworms.app.design.Theme
import live.bookworms.app.design.barsOn
import live.bookworms.app.design.page
import live.bookworms.rules.Mode

private val NewVersion.words get() = "Book Worms $version is out"

/** Home's line about a newer version. "Not now" hides it until the next one. */
@Composable
internal fun UpdateCard(new: NewVersion, update: () -> Unit, notNow: () -> Unit, modifier: Modifier = Modifier) = GlassPanel(modifier.fillMaxWidth(), padding = 12.dp) {
    if (Theme.largeText) {
        Column(Modifier.padding(8.dp), verticalArrangement = Arrangement.spacedBy(10.dp)) {
            Text(new.words, color = Theme.colors.ink, style = Theme.body.copy(fontWeight = FontWeight.SemiBold))
            Text("Update to get the newest features and fixes.", color = Theme.colors.inkMuted, style = Theme.footnote)
            SmallPill("Update", update)
            TextButton("Not now", notNow, style = Theme.footnote.copy(fontWeight = FontWeight.Medium))
        }
    } else {
        Row(horizontalArrangement = Arrangement.spacedBy(10.dp), verticalAlignment = Alignment.CenterVertically) {
            TextIcon(R.drawable.update, 24.dp, Theme.colors.accent)
            Text(new.words, Modifier.weight(1f), color = Theme.colors.ink, style = Theme.callout.copy(fontWeight = FontWeight.SemiBold))
            SmallPill("Update", update)
            IconButton(notNow, Modifier.offset(x = 6.dp).size(48.dp).semantics { contentDescription = "Not now" }) { TextIcon(R.drawable.close, 20.dp, Theme.colors.inkMuted) }
        }
    }
}

/** The same in Settings, where it stays for as long as it's so. */
@Composable
internal fun UpdateRow(new: NewVersion, update: () -> Unit) = ActionRow(R.drawable.update, new.words, "Update", lead = false, onClick = update)

/**
 * Over everything when this copy is too old to work right. It can be left: what still works, works.
 * It's a window of its own, so nothing under it can be reached meanwhile.
 */
@Composable
internal fun TooOldPage(update: () -> Unit, notNow: () -> Unit) = Dialog(notNow, DialogProperties(usePlatformDefaultWidth = false, decorFitsSystemWindows = false)) {
    val light = Theme.dress.page.mode == Mode.Paper
    (LocalView.current.parent as? DialogWindowProvider)?.window?.let { SideEffect { it.barsOn(light) } }
    BoxWithConstraints(Modifier.page().safeDrawingPadding()) {
        Box(Modifier.fillMaxSize().verticalScroll(rememberScrollState()).heightIn(min = maxHeight).padding(24.dp), contentAlignment = Alignment.Center) {
            Column(Modifier.widthIn(max = 420.dp), horizontalAlignment = Alignment.CenterHorizontally, verticalArrangement = Arrangement.spacedBy(24.dp)) {
                TextIcon(R.drawable.update, 56.dp, Theme.colors.accent)
                Column(horizontalAlignment = Alignment.CenterHorizontally, verticalArrangement = Arrangement.spacedBy(10.dp)) {
                    Text("Time to update Book Worms", Modifier.semantics { heading() }, color = Theme.colors.ink, textAlign = TextAlign.Center, style = Theme.display(28).copy(lineBreak = LineBreak.Heading))
                    Text("This version is too old, so some things in it no longer work. Your books and your progress are safe.", color = Theme.colors.inkMuted, textAlign = TextAlign.Center, style = Theme.body)
                }
                Column(Modifier.fillMaxWidth(), horizontalAlignment = Alignment.CenterHorizontally, verticalArrangement = Arrangement.spacedBy(8.dp)) {
                    PillButton("Update", update, Modifier.fillMaxWidth())
                    TextButton("Not now", notNow, style = Theme.body.copy(fontWeight = FontWeight.Medium))
                }
            }
        }
    }
}
