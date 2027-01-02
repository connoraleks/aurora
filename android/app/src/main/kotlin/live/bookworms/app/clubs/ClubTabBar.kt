package live.bookworms.app.clubs

import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.interaction.MutableInteractionSource
import androidx.compose.foundation.interaction.collectIsFocusedAsState
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxHeight
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.selection.selectable
import androidx.compose.foundation.selection.selectableGroup
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.text.BasicText
import androidx.compose.foundation.text.TextAutoSize
import androidx.compose.material3.ripple
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.remember
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.Density
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import live.bookworms.app.design.Badge
import live.bookworms.app.design.OnCard
import live.bookworms.app.design.Theme
import live.bookworms.app.design.floating
import live.bookworms.rules.ClubTab
import live.bookworms.rules.ClubTabs
import live.bookworms.rules.Words

/** A club's three tabs in one capsule. What [waits] on Reading is a count on it while another one is [open]. */
@Composable
internal fun ClubTabBar(open: ClubTab, waits: Int, modifier: Modifier = Modifier, pick: (ClubTab) -> Unit) = OnCard {
    Row(modifier.height(56.dp).floating(CircleShape).padding(4.dp).semantics { contentDescription = ClubTabs.NAME }.selectableGroup()) {
        for (tab in ClubTab.entries) {
            val count = if (tab == ClubTab.Reading && tab != open) waits else 0
            // Large words need all the room there is, so each has as much as it's long.
            val share = if (Theme.largeText) tab.label.length + AROUND + (if (count > 0) BADGE else 0f) else 1f
            OneTab(tab, tab == open, count, Modifier.weight(share).fillMaxHeight()) { if (tab != open) pick(tab) }
        }
    }
}

@Composable
private fun OneTab(tab: ClubTab, open: Boolean, waits: Int, modifier: Modifier, pick: () -> Unit) {
    val colors = Theme.colors
    val ink = if (open) colors.primaryInk else colors.inkMuted
    val touches = remember { MutableInteractionSource() }
    val focused by touches.collectIsFocusedAsState()
    Row(
        modifier.clip(CircleShape)
            .then(if (open) Modifier.background(colors.primary) else Modifier)
            .then(if (focused) Modifier.border(3.dp, colors.focus, CircleShape) else Modifier)
            .selectable(open, touches, ripple(color = ink), role = Role.Tab, onClick = pick)
            .semantics { if (waits > 0) contentDescription = "${tab.label}, ${Words.fresh(waits)}" }
            .padding(horizontal = 6.dp),
        Arrangement.spacedBy(5.dp, Alignment.CenterHorizontally), Alignment.CenterVertically,
    ) {
        // Three words in a row stop growing where there's no room for more.
        val most = with(LocalDensity.current) { Density(density, fontScale.coerceAtMost(MOST_GROWTH)).run { 15.sp.toPx() }.toSp() }
        Box(Modifier.weight(1f, fill = false)) {
            BasicText(tab.label, maxLines = 1, softWrap = false, autoSize = TextAutoSize.StepBased(with(LocalDensity.current) { 9.dp.toSp() }, most, 0.5.sp), style = Theme.callout.copy(color = ink, fontWeight = FontWeight.SemiBold))
        }
        if (waits > 0) Badge(Words.upTo99(waits))
    }
}

private const val MOST_GROWTH = 1.5f

/** What stands around a tab's word and what its count takes, in letters. */
private const val AROUND = 2f
private const val BADGE = 4f
