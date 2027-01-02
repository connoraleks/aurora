package live.bookworms.app.shell

import androidx.annotation.DrawableRes
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.indication
import androidx.compose.foundation.interaction.MutableInteractionSource
import androidx.compose.foundation.interaction.collectIsFocusedAsState
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxHeight
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.offset
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.selection.selectable
import androidx.compose.foundation.selection.selectableGroup
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.text.BasicText
import androidx.compose.foundation.text.TextAutoSize
import androidx.compose.material3.Icon
import androidx.compose.material3.ripple
import androidx.compose.runtime.Composable
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.getValue
import androidx.compose.runtime.remember
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.res.painterResource
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.Density
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import live.bookworms.app.R
import live.bookworms.app.design.LocalIconMetrics
import live.bookworms.app.design.OnCard
import live.bookworms.app.design.Theme
import live.bookworms.app.design.floating
import live.bookworms.app.notifications.CountDot
import live.bookworms.rules.Words

/** How high the bar along the foot is, and how wide the rail at the side. */
internal val BarHeight = 66.dp
internal val RailWidth = 70.dp

private class Look(@param:DrawableRes val icon: Int, @param:DrawableRes val open: Int)

private val looks = mapOf(
    Tab.Home to Look(R.drawable.tab_home, R.drawable.tab_home_filled),
    // Books and a glass have no filled drawing.
    Tab.Library to Look(R.drawable.tab_library, R.drawable.tab_library),
    Tab.Social to Look(R.drawable.tab_social, R.drawable.tab_social_filled),
    Tab.You to Look(R.drawable.tab_you, R.drawable.tab_you_filled),
    Tab.Search to Look(R.drawable.tab_search, R.drawable.tab_search),
)

private val four = Tab.entries - Tab.Search

/** Four tabs along the foot of a phone, and Search on its own at the end. [social]: how much is new there. */
@Composable
internal fun TabBar(open: Tab, select: (Tab) -> Unit, social: Int, modifier: Modifier = Modifier) = OnCard {
    Row(modifier.widthIn(max = 480.dp).fillMaxWidth().height(BarHeight), horizontalArrangement = Arrangement.spacedBy(10.dp)) {
        Row(Modifier.weight(1f).fillMaxHeight().floating(CircleShape).padding(4.dp).selectableGroup()) {
            for (tab in four) TabButton(tab, open == tab, select, Modifier.weight(1f).fillMaxHeight(), if (tab == Tab.Social) social else 0)
        }
        TabButton(Tab.Search, open == Tab.Search, select, Modifier.size(BarHeight).floating(CircleShape).padding(4.dp))
    }
}

/** The same down the side of a wide screen. On a low one they stand closer. */
@Composable
internal fun TabRail(open: Tab, select: (Tab) -> Unit, social: Int, modifier: Modifier = Modifier) = OnCard {
    Column(modifier.width(RailWidth), verticalArrangement = Arrangement.spacedBy(10.dp, Alignment.CenterVertically)) {
        Column(Modifier.weight(1f, fill = false).heightIn(max = 312.dp).floating(RoundedCornerShape(RailWidth / 2)).padding(4.dp).selectableGroup()) {
            for (tab in four) TabButton(tab, open == tab, select, Modifier.weight(1f).fillMaxWidth(), if (tab == Tab.Social) social else 0)
        }
        TabButton(Tab.Search, open == Tab.Search, select, Modifier.size(RailWidth).floating(CircleShape).padding(4.dp))
    }
}

@Composable
private fun TabButton(tab: Tab, open: Boolean, select: (Tab) -> Unit, modifier: Modifier, fresh: Int = 0) {
    val colors = Theme.colors
    val ink = if (open) colors.accent else colors.ink
    val touches = remember { MutableInteractionSource() }
    val focused by touches.collectIsFocusedAsState()
    val look = looks.getValue(tab)
    Box(
        modifier.selectable(open, touches, null, role = Role.Tab) { select(tab) }
            .semantics { if (fresh > 0) contentDescription = "${tab.name}, ${Words.fresh(fresh)}" },
    ) {
        // Only the ground is cut to a round end: the count reaches past it.
        Box(
            Modifier.matchParentSize().clip(CircleShape)
                .then(if (open) Modifier.background(colors.accentSoft) else Modifier)
                .then(if (focused) Modifier.border(3.dp, colors.focus, CircleShape) else Modifier)
                .indication(touches, ripple(color = ink)),
        )
        Column(Modifier.matchParentSize(), horizontalAlignment = Alignment.CenterHorizontally, verticalArrangement = Arrangement.Center) {
            Box {
                Icon(painterResource(if (open) look.open else look.icon), if (tab == Tab.Search) "Search" else null, Modifier.size(LocalIconMetrics.current.tab), tint = ink)
                NoLarger { CountDot(fresh, Modifier.align(Alignment.TopEnd).offset(x = 12.dp, y = (-4).dp)) }
            }
            if (tab != Tab.Search) Label(tab.name, ink, open)
        }
    }
}

/** What's in a tab grows with the phone's text as far as there's room for it. */
@Composable
private fun NoLarger(content: @Composable () -> Unit) {
    val now = LocalDensity.current
    CompositionLocalProvider(LocalDensity provides Density(now.density, now.fontScale.coerceAtMost(MOST_GROWTH)), content = content)
}

/** Grows with the phone's text as far as there's room for it beside the others. */
@Composable
private fun Label(words: String, ink: Color, open: Boolean) {
    val most = with(LocalDensity.current) { Density(density, fontScale.coerceAtMost(MOST_GROWTH)).run { 12.sp.toPx() }.toSp() }
    Box(Modifier.padding(horizontal = 4.dp)) {
        BasicText(
            words, maxLines = 1, softWrap = false, autoSize = TextAutoSize.StepBased(with(LocalDensity.current) { 9.dp.toSp() }, most, 0.5.sp),
            style = TextStyle(color = ink, fontWeight = if (open) FontWeight.SemiBold else FontWeight.Medium, textAlign = TextAlign.Center),
        )
    }
}

private const val MOST_GROWTH = 1.3f
