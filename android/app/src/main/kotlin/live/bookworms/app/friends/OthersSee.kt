package live.bookworms.app.friends

import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.key
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.semantics.stateDescription
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import kotlinx.coroutines.launch
import live.bookworms.app.R
import live.bookworms.app.book.Heading
import live.bookworms.app.design.ActionRow
import live.bookworms.app.design.AppSheet
import live.bookworms.app.design.FormPart
import live.bookworms.app.design.GlassPanel
import live.bookworms.app.design.Hint
import live.bookworms.app.design.Lines
import live.bookworms.app.design.Problem
import live.bookworms.app.design.RadioRow
import live.bookworms.app.design.RowDivider
import live.bookworms.app.design.SwitchRow
import live.bookworms.app.design.TextIcon
import live.bookworms.app.design.Theme
import live.bookworms.app.design.Waiting
import live.bookworms.app.library.Outcome
import live.bookworms.app.library.WhenSlow
import live.bookworms.app.library.label
import live.bookworms.rules.GroupBy
import live.bookworms.rules.PinChoice
import live.bookworms.rules.Pinned
import live.bookworms.rules.ProfileBookcase


/**
 * "How others see your bookcase", from your own page (ProfileBookcaseSheet on the iPhone): how it's arranged
 * for everyone who can see it, whether it shows when you read each book, and the groups that come first.
 * Each change is saved by itself, and the page behind shows it at once. [look] opens Bookcase look.
 */
@Composable
internal fun OthersSee(model: PersonModel, look: () -> Unit, close: () -> Unit) {
    val now by model.arranged.collectAsStateWithLifecycle()
    val pins by model.pins.collectAsStateWithLifecycle(null)
    val scope = rememberCoroutineScope()
    var wrong by remember { mutableStateOf<String?>(null) }
    fun change(to: (ProfileBookcase) -> ProfileBookcase) {
        if (now?.let(to) == now) return
        scope.launch { (model.arrange(to) as? Outcome.Failed)?.let { wrong = it.words } }
    }
    AppSheet("How others see your bookcase", close, way = "Close") {
        val bookcase = now ?: return@AppSheet Hint("Couldn't load your bookcase.")
        GlassPanel(Modifier.fillMaxWidth()) { ActionRow(null, "Bookcase look", "Shelf style and keepsakes", onClick = look) }
        FormPart("Your own Library keeps its own arrangement.") {
            Heading("Group by")
            GlassPanel(Modifier.fillMaxWidth(), padding = 0.dp) {
                Lines(GroupBy.entries, { it }) { by ->
                    // The years are the dates.
                    val can = by != GroupBy.Year || bookcase.showDates
                    RadioRow(by.label, by == bookcase.arrange, if (can) null else "Needs your reading dates shown", enabled = can) { change { it.grouped(by) } }
                }
            }
        }
        GlassPanel(Modifier.fillMaxWidth()) {
            Column {
                SwitchRow("Stack series", "Each series shows as one stack", bookcase.stackSeries, { on -> change { it.copy(stackSeries = on) } })
                RowDivider()
                SwitchRow("Show when I read each book", if (bookcase.showDates) "Your profile shows the years and dates" else "No years or dates on your profile's bookcase", bookcase.showDates, { on -> change { it.showingDates(on) } })
            }
        }
        FormPart {
            Heading("Pinned first")
            val groups = pins ?: return@FormPart WhenSlow { Waiting("Loading your groups") }
            if (groups.isEmpty()) return@FormPart Hint("Group by series, author or your shelves to pin your favorite groups to the top.")
            GlassPanel(Modifier.fillMaxWidth(), padding = 0.dp) {
                Lines(groups, { it.key }) { group ->
                    Pin(group) {
                        val showing = groups.map { it.key }
                        when (val made = bookcase.pinning(group.key, !group.pinned, showing)) {
                            is Pinned.Refused -> wrong = made.words
                            is Pinned.Done -> change { (it.pinning(group.key, !group.pinned, showing) as? Pinned.Done)?.bookcase ?: it }
                        }
                    }
                }
            }
        }
    }
    wrong?.let { words -> Problem(words) { wrong = null } }
}

@Composable
private fun Pin(group: PinChoice, tap: () -> Unit) = Row(
    Modifier.fillMaxWidth().clickable(onClickLabel = if (group.pinned) "Unpin this group" else "Pin this group to the top", role = Role.Button, onClick = tap)
        .semantics { stateDescription = if (group.pinned) "Pinned" else "Not pinned" }.heightIn(min = 52.dp).padding(horizontal = 16.dp, vertical = 8.dp),
    horizontalArrangement = Arrangement.spacedBy(12.dp), verticalAlignment = Alignment.CenterVertically,
) {
    Text(group.title, Modifier.weight(1f), maxLines = if (Theme.largeText) Int.MAX_VALUE else 1, overflow = TextOverflow.Ellipsis)
    TextIcon(if (group.pinned) R.drawable.check else R.drawable.pin, 20.dp, if (group.pinned) Theme.colors.accent else Theme.colors.inkMuted)
}
