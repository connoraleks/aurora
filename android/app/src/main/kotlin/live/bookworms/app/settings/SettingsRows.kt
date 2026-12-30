package live.bookworms.app.settings

import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.semantics.LiveRegionMode
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.liveRegion
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import live.bookworms.app.R
import live.bookworms.app.design.Beside
import live.bookworms.app.design.Choice
import live.bookworms.app.design.ChoiceMenu
import live.bookworms.app.design.RowDivider
import live.bookworms.app.design.TextIcon
import live.bookworms.app.design.Theme
import live.bookworms.app.design.TitledCard
import live.bookworms.rules.AccountChoice

/** One of Settings' sections, with a line between its [rows] and a [note] under them all. */
@Composable
internal fun SettingsCard(title: String, vararg rows: (@Composable () -> Unit)?, note: String? = null) = TitledCard(title) {
    Column {
        rows.filterNotNull().forEachIndexed { i, row ->
            if (i > 0) RowDivider(Modifier.padding(vertical = 4.dp))
            row()
        }
        if (note != null) Text(note, Modifier.padding(top = 8.dp), color = Theme.colors.inkMuted, style = Theme.footnote)
    }
}

/** A question whose [picked] answer shows, and that opens a menu of [all] of them. */
@Composable
internal fun <T : AccountChoice> PickRow(question: String, picked: T, all: List<T>, note: String? = null, wrong: String? = null, pick: (T) -> Unit) = Column {
    var open by rememberSaveable { mutableStateOf(false) }
    Box {
        Row(
            Modifier.fillMaxWidth().clip(RoundedCornerShape(12.dp)).clickable(role = Role.DropdownList) { open = true }.heightIn(min = 48.dp).padding(vertical = 8.dp),
            horizontalArrangement = Arrangement.spacedBy(10.dp), verticalAlignment = Alignment.CenterVertically,
        ) {
            Beside(Modifier.weight(1f), under = 2.dp) {
                Text(question, color = Theme.colors.ink, style = Theme.callout.copy(fontWeight = FontWeight.SemiBold))
                Text(picked.label, color = Theme.colors.accent, style = Theme.callout)
            }
            TextIcon(R.drawable.unfold, 20.dp, Theme.colors.inkFaint)
        }
        ChoiceMenu(open, { open = false }, all.map { Choice(it.label, picked = it == picked) { pick(it) } })
    }
    Under(note, wrong)
}

/** What a row means, and what went wrong with it. */
@Composable
internal fun Under(note: String?, wrong: String? = null) {
    if (note != null) Text(note, Modifier.padding(bottom = 8.dp), color = Theme.colors.inkMuted, style = Theme.footnote)
    if (wrong != null) Text(wrong, Modifier.padding(bottom = 8.dp).semantics { liveRegion = LiveRegionMode.Polite }, color = Theme.colors.danger, style = Theme.footnote)
}
