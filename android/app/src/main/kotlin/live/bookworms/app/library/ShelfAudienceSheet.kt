package live.bookworms.app.library

import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.selection.selectableGroup
import androidx.compose.runtime.Composable
import androidx.compose.runtime.remember
import androidx.compose.ui.Modifier
import androidx.compose.ui.unit.dp
import live.bookworms.app.design.AppSheet
import live.bookworms.app.design.FormPart
import live.bookworms.app.design.GlassPanel
import live.bookworms.app.design.RadioRow
import live.bookworms.app.design.RowDivider
import live.bookworms.app.design.rememberSaving
import live.bookworms.rules.ShelfAudience
import live.bookworms.rules.WhoSees

/** Who can open this [shelf] of yours, which a tap changes. Your [library] is seen by who it says, once that's known. */
@Composable
internal fun ShelfAudienceSheet(shelf: OpenShelf, library: WhoSees?, notes: Notes, close: () -> Unit, save: suspend (ShelfAudience) -> Outcome) {
    val saving = rememberSaving("audience ${shelf.id}")
    // There's no way yet to send a link from here, so only a shelf that has one can keep it.
    val linked = remember { shelf.audience == ShelfAudience.Link }
    AppSheet("Who can see “${shelf.name}”?", close = {
        saving.left(notes::show)
        close()
    }, way = "Close") {
        FormPart(wrong = (saving.answer as? Outcome.Failed)?.words) {
            GlassPanel(padding = 0.dp) {
                Column(Modifier.selectableGroup()) {
                    for (each in ShelfAudience.entries) {
                        if (each == ShelfAudience.Link && !linked) continue
                        if (each != ShelfAudience.entries.first()) RowDivider()
                        RadioRow(if (library == null) each.label else each.said(library), each == shelf.audience, each.hint) { if (each != shelf.audience) saving.run { save(each) } }
                    }
                }
            }
        }
    }
}
