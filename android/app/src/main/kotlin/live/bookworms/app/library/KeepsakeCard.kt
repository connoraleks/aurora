package live.bookworms.app.library

import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.layout.wrapContentHeight
import androidx.compose.foundation.selection.selectable
import androidx.compose.foundation.selection.selectableGroup
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.Immutable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.draw.drawBehind
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.drawscope.DrawScope
import androidx.compose.ui.graphics.drawscope.scale
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.SpanStyle
import androidx.compose.ui.text.buildAnnotatedString
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.text.withStyle
import androidx.compose.ui.unit.dp
import live.bookworms.app.R
import live.bookworms.app.design.ActionRow
import live.bookworms.app.design.AppSheet
import live.bookworms.app.design.Choice
import live.bookworms.app.design.FoldRow
import live.bookworms.app.design.KeepsakeFace
import live.bookworms.app.design.RowDivider
import live.bookworms.app.design.ShelfSample
import live.bookworms.app.design.TextIcon
import live.bookworms.app.design.Theme
import live.bookworms.rules.Keepsake
import live.bookworms.rules.ShelfBack
import live.bookworms.rules.ShelfLook
import live.bookworms.rules.ShelfStyle

/** What you can do with the keepsakes on your bookcase, from a menu or from their card. */
@Immutable
internal class KeepsakeMoves(
    private val look: ShelfLook, view: LibraryView,
    /** Shows one up close. */ val open: (Keepsake) -> Unit,
    /** To the end of a shelf, or without one wherever it finds a place. */ private val move: (Keepsake, SectionView?) -> Unit,
    val putAway: (Keepsake) -> Unit, val customize: () -> Unit,
) {
    /** A shelf it can stand on. Without a [section] it finds one by itself. */
    class To(val section: SectionView?, val picked: Boolean, val pick: () -> Unit) {
        val name = section?.title ?: "Automatic"
    }

    private val holding = view.holding

    /** The shelf it was moved to, while that's here. */
    private fun chosen(keepsake: Keepsake) = look.spots[keepsake]?.let { spot -> holding.find { it.key == spot.section } }

    fun shelves(keepsake: Keepsake): List<To> {
        val chosen = chosen(keepsake)
        return (listOf(null) + holding).map { To(it, it === chosen) { if (it !== chosen) move(keepsake, it) } }
    }

    /** Where it stands now, in words. */
    fun standing(keepsake: Keepsake): String? {
        val on = holding.find { shelf -> shelf.gaps.any { keepsake in it } } ?: return null
        return if (chosen(keepsake) == null) "Automatic, now on ${on.title}" else on.title
    }

    fun choices(keepsake: Keepsake): List<Choice> = listOf(
        Choice(MOVE, R.drawable.move_to, note = standing(keepsake), more = { shelves(keepsake).map { Choice(it.name, picked = it.picked, pick = it.pick) } }),
        Choice(PUT_AWAY, R.drawable.put_away) { putAway(keepsake) },
        Choice(BOOKCASE_LOOK, R.drawable.shelves, apart = true, pick = customize),
    )

    companion object {
        const val MOVE = "Move to"
        const val PUT_AWAY = "Put away"
        const val BOOKCASE_LOOK = "Bookcase look"
    }
}

/** A keepsake up close, where it comes from, and what you can do with it. It closes when it was put [away]. */
@Composable
internal fun KeepsakeCard(keepsake: Keepsake, look: ShelfLook, moves: KeepsakeMoves, away: Boolean = false, close: () -> Unit) {
    // What was picked is done at once, behind the card as it goes.
    var done by remember { mutableStateOf(false) }
    fun pick(what: () -> Unit) {
        if (done) return
        done = true
        what()
    }
    AppSheet(keepsake.label, close, done = done || away, way = "Close") {
        Column(Modifier.fillMaxWidth().semantics(mergeDescendants = true) {}, Arrangement.spacedBy(6.dp), Alignment.CenterHorizontally) {
            val light = Theme.colors.accent
            ShelfSample(ShelfLook(look.style, ShelfBack.None), Modifier.padding(top = 30.dp, bottom = 12.dp).drawBehind { glow(light) }.width(140.dp)) {
                // Only its own height takes room, without the empty top of its drawing.
                Box(Modifier.height(UP_CLOSE * keepsake.tall.toFloat()), Alignment.BottomCenter) { KeepsakeFace(keepsake, Modifier.wrapContentHeight(Alignment.Bottom, unbounded = true).size(UP_CLOSE, UP_CLOSE * 1.5f), shadow = look.style == ShelfStyle.None) }
            }
            Text(
                buildAnnotatedString {
                    append("A keepsake from the ")
                    withStyle(SpanStyle(light, fontWeight = FontWeight.SemiBold)) { append(keepsake.stampName) }
                    append(" stamp")
                },
                color = Theme.colors.ink, textAlign = TextAlign.Center, style = Theme.callout,
            )
            Text("Earned by: ${keepsake.goal.lowercase()}", color = Theme.colors.inkMuted, textAlign = TextAlign.Center, style = Theme.callout)
        }
        Column {
            FoldRow(R.drawable.move_to, KeepsakeMoves.MOVE, moves.standing(keepsake)) {
                Column(Modifier.selectableGroup()) {
                    for (to in moves.shelves(keepsake)) Shelf(to.name, to.picked) { pick(to.pick) }
                }
            }
            RowDivider()
            ActionRow(R.drawable.put_away, KeepsakeMoves.PUT_AWAY, lead = false) { pick { moves.putAway(keepsake) } }
            RowDivider()
            ActionRow(R.drawable.shelves, KeepsakeMoves.BOOKCASE_LOOK) { pick(moves.customize) }
        }
    }
}

private val UP_CLOSE = 72.dp

/** One of the shelves it can move to, with a check on the one it was moved to. */
@Composable
private fun Shelf(name: String, picked: Boolean, pick: () -> Unit) = Row(
    Modifier.fillMaxWidth().clip(RoundedCornerShape(12.dp)).selectable(picked, role = Role.RadioButton, onClick = pick).heightIn(min = 48.dp).padding(start = 34.dp, end = 12.dp, top = 8.dp, bottom = 8.dp),
    Arrangement.spacedBy(12.dp), Alignment.CenterVertically,
) {
    Text(name, Modifier.weight(1f), color = Theme.colors.ink, style = Theme.callout.copy(fontWeight = if (picked) FontWeight.SemiBold else FontWeight.Normal))
    if (picked) TextIcon(R.drawable.check, 20.dp, Theme.colors.accent)
}

/** Your accent behind it, wider than its bit of shelf and nearly gone by the words. */
private fun DrawScope.glow(light: Color) {
    val across = 320.dp.toPx()
    scale(1f, 190f / 320) {
        drawCircle(
            Brush.radialGradient(0f to light.copy(alpha = 0.28f), 0.3f to light.copy(alpha = 0.19f), 0.6f to light.copy(alpha = 0.08f), 0.85f to light.copy(alpha = 0.02f), 1f to light.copy(alpha = 0f), center = center, radius = across / 2),
            across / 2, center,
        )
    }
}
