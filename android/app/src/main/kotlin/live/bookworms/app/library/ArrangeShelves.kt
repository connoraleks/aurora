package live.bookworms.app.library

import androidx.compose.foundation.rememberScrollState
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.rememberUpdatedState
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.unit.dp
import live.bookworms.app.design.AppSheet
import live.bookworms.app.design.Arranged
import live.bookworms.app.design.FormPart
import live.bookworms.app.design.GlassPanel
import live.bookworms.app.design.SheetAction
import live.bookworms.app.design.Theme
import live.bookworms.app.design.rememberSaving

/**
 * Puts your shelves in the order they're listed in (ArrangeShelvesSheet on the iPhone).
 */
@Composable
internal fun ArrangeShelves(shelves: List<ShelfCount>, mine: MyShelves, close: () -> Unit) {
    val known by rememberUpdatedState(shelves)
    var order by rememberSaveable { mutableStateOf(ArrayList(shelves.map { it.id })) }
    // One made meanwhile on another device comes first, as it will once this is saved.
    fun ids(): List<String> = known.map { it.id }.let { all -> all - order.toSet() + order.filter { it in all } }
    val saving = rememberSaving("order of the shelves")
    val scroll = rememberScrollState()
    AppSheet(
        "Reorder shelves",
        close = {
            saving.left(mine.notes::show)
            close()
        },
        done = saving.done(false), action = SheetAction("Save", saving.busy) { saving.run { mine.order(ids()) } }, scroll = scroll,
    ) {
        FormPart("Drag the handles. Friends see your shelves in this order too.", (saving.answer as? Outcome.Failed)?.words) {
            GlassPanel(padding = 0.dp) {
                val names = shelves.associate { it.id to it.name }
                Arranged(::ids, { names[it].orEmpty() }, scroll, { order = ArrayList(it) }) { _, id -> Text(names[id].orEmpty(), color = Theme.colors.ink, style = Theme.body) }
            }
        }
    }
}
