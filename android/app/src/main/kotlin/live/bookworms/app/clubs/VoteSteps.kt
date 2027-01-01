package live.bookworms.app.clubs

import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.ColumnScope
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.selection.selectable
import androidx.compose.foundation.selection.selectableGroup
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.text.TextAutoSize
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.clearAndSetSemantics
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.semantics.onClick
import androidx.compose.ui.semantics.role
import androidx.compose.ui.semantics.selected
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import live.bookworms.app.design.Beside
import live.bookworms.app.design.GlassPanel
import live.bookworms.app.design.Hint
import live.bookworms.app.design.Theme
import live.bookworms.app.design.reaching
import live.bookworms.app.design.seen
import live.bookworms.rules.BookVote
import live.bookworms.rules.VoteStatus

/**
 * Where a vote is (VoteSteps on the iPhone): the step that shows is lit, and the ones it has reached
 * can be tapped. [looking] is the one looked back at, null the one it's at.
 */
@Composable
internal fun VoteSteps(status: VoteStatus, looking: Int?, look: (Int?) -> Unit) {
    val at = status.ordinal
    val shown = looking ?: at
    // With nothing to go back to yet it's one thing to hear.
    Row(if (at > 0) Modifier.selectableGroup() else Modifier.clearAndSetSemantics { contentDescription = "Step 1 of ${BookVote.STEPS.size}: ${BookVote.STEPS[0]}" }, horizontalArrangement = Arrangement.spacedBy(6.dp)) {
        BookVote.STEPS.forEachIndexed { step, name ->
            val part = @Composable { modifier: Modifier -> Step("${step + 1} $name", lit = step == shown, reached = step <= at, modifier) }
            if (at == 0 || step > at) part(Modifier.weight(1f))
            else Box(
                Modifier.weight(1f).reaching().selectable(step == shown, role = Role.Tab) { look(step.takeIf { it != at }) }.heightIn(min = 48.dp).clearAndSetSemantics {
                    contentDescription = "Step ${step + 1}, $name"
                    selected = step == shown
                    role = Role.Tab
                    onClick {
                        look(step.takeIf { it != at })
                        true
                    }
                },
                contentAlignment = Alignment.Center,
            ) { part(Modifier.seen()) }
        }
    }
}

@Composable
private fun Step(name: String, lit: Boolean, reached: Boolean, modifier: Modifier) = Column(modifier.fillMaxWidth(), verticalArrangement = Arrangement.spacedBy(6.dp)) {
    val colors = Theme.colors
    Box(Modifier.fillMaxWidth().height(4.dp).background(if (lit) colors.accent else if (reached) colors.accent.copy(alpha = 0.5f) else colors.surfaceSunken, CircleShape))
    Text(
        name, color = if (lit) colors.accent else colors.inkMuted, maxLines = 1, autoSize = TextAutoSize.StepBased(with(LocalDensity.current) { 10.dp.toSp() }, 13.sp, 0.5.sp),
        style = Theme.footnote.copy(fontWeight = if (lit) FontWeight.SemiBold else FontWeight.Normal),
    )
}

/** The steps over the round's [title], with [end] beside it, what to do or what happened, and the rest. */
@Composable
internal fun VoteCard(title: String, says: String?, steps: @Composable () -> Unit = {}, end: (@Composable () -> Unit)? = null, content: @Composable ColumnScope.() -> Unit) = GlassPanel(Modifier.fillMaxWidth()) {
    Column(verticalArrangement = Arrangement.spacedBy(16.dp)) {
        steps()
        Column(verticalArrangement = Arrangement.spacedBy(6.dp)) {
            val name = @Composable { Text(title, Modifier.semantics { heading() }, style = Theme.display(20)) }
            if (end == null) name() else Beside(Modifier.fillMaxWidth()) {
                name()
                end()
            }
            if (says != null) Hint(says)
        }
        content()
    }
}
