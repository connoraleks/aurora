package live.bookworms.app.friends

import androidx.compose.foundation.rememberScrollState
import androidx.compose.runtime.Composable
import androidx.compose.ui.unit.dp
import live.bookworms.app.design.Arranged
import live.bookworms.app.design.BareSwitch
import live.bookworms.app.design.FormPart
import live.bookworms.app.design.GlassPanel
import live.bookworms.app.design.InOrder

/** Every panel a page can have, in your order, and which of them show. */
@Composable
internal fun ArrangeStep(parts: PageParts, close: () -> Unit) {
    val scroll = rememberScrollState()
    StepSheet(PageStep.Arrange, parts.your, parts.notes, close, scroll) { page ->
        val panels = page.now.panels
        FormPart("Drag the handles to put the panels in order, and switch off the ones you don't want. Hiding only tidies your page: who can see your library is still in Settings, Privacy.", page.wrong) {
            GlassPanel(padding = 0.dp) {
                Arranged(
                    { page.now.panels.order }, { it.label }, scroll, { order -> page.change { it.copy(panels = it.panels.copy(order = order)) } },
                    end = { panel -> BareSwitch("Show ${panel.label}", panel !in panels.hidden) { on -> page.change { it.copy(panels = it.panels.showing(panel, on)) } } },
                ) { at, panel -> InOrder(at + 1, panel.label, if (panel in panels.hidden) "Hidden from your page" else panel.hint, dim = panel in panels.hidden) }
            }
        }
    }
}
