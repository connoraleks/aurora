package live.bookworms.app.library

import androidx.compose.foundation.combinedClickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.BoxWithConstraints
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.aspectRatio
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.offset
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.selection.triStateToggleable
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.alpha
import androidx.compose.ui.draw.rotate
import androidx.compose.ui.graphics.TransformOrigin
import androidx.compose.ui.graphics.drawscope.scale
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.platform.LocalLayoutDirection
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.clearAndSetSemantics
import androidx.compose.ui.semantics.onLongClick
import androidx.compose.ui.state.ToggleableState
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.LayoutDirection
import androidx.compose.ui.unit.dp
import live.bookworms.app.design.BookCover
import live.bookworms.app.design.Chevron
import live.bookworms.app.design.CoverTap
import live.bookworms.app.design.PickMark
import live.bookworms.app.design.ShelfFace
import live.bookworms.app.design.Stars
import live.bookworms.app.design.Theme
import live.bookworms.app.search.authors
import live.bookworms.rules.ShelfLabel
import live.bookworms.rules.Stacks
import live.bookworms.rules.Words

/** On the board under it. */
internal val StackView.label: ShelfLabel get() = ShelfLabel.stack(name, rows.size, years)

/** What TalkBack says of it. */
internal val StackView.named: String get() = "Stack $name, $says"

/** A stack on its shelf: its first covers leaning behind each other, its name, and how many books. Yours has a menu when it's held. */
@Composable
internal fun StackTile(stack: StackView, picked: ToggleableState?, face: ShelfFace?, under: Dp, modifier: Modifier = Modifier, tap: () -> Unit) = HeldStack(stack.own.takeIf { picked == null }, modifier) { hold ->
    CoverTap(stack.named, tap, if (picked == ToggleableState.Off) Modifier.alpha(NotPicked) else Modifier, hold = hold, picked = picked) {
        BoxWithConstraints(Modifier.fillMaxWidth().aspectRatio(2f / 3)) {
            val wide = maxWidth
            // They lean out at the end of the line, whichever way it runs.
            val lean = if (LocalLayoutDirection.current == LayoutDirection.Ltr) 1f else -1f
            stack.rows.take(Stacks.MOST_COVERS).withIndex().reversed().forEach { (back, row) ->
                val fan = Stacks.fan(back)
                Box(
                    Modifier.align(Alignment.BottomStart).offset(x = wide * fan.shift.toFloat()).width(wide * fan.scale.toFloat())
                        .graphicsLayer { rotationZ = lean * fan.tilt.toFloat(); transformOrigin = TransformOrigin(if (lean > 0) 1f else 0f, 1f) },
                ) {
                    BookCover(row.book.title, row.book.authors.firstOrNull(), row.coverUrl, lit = true, shadow = if (back == 0) 1f else 0.4f)
                    if (back == 0 && picked != null) PickMark(picked, Modifier.align(Alignment.TopEnd).padding(6.dp))
                }
            }
        }
        if (face != null) return@CoverTap UnderCover(face, under, stack.label, stack.rows.size, stack.rows.firstOrNull()?.let { CoverOf(it.book.title, it.coverUrl) }) { ShelfLabel.rating(stack.rows.map { it.rating })?.let { Stars(it) } }
        Text(stack.name, Modifier.padding(top = 6.dp), color = Theme.colors.ink, maxLines = 2, overflow = TextOverflow.Ellipsis, style = Theme.footnote.copy(fontWeight = FontWeight.SemiBold))
        Text(listOfNotNull(Words.counted(stack.rows.size, "book"), stack.years).joinToString(" · "), Modifier.padding(bottom = 14.dp), color = Theme.colors.inkMuted, style = Theme.footnote)
    }
}

/** A stack as a line of a list. */
@Composable
internal fun StackLine(stack: StackView, picked: ToggleableState?, modifier: Modifier = Modifier, tap: () -> Unit) = HeldStack(stack.own.takeIf { picked == null }, modifier) { hold ->
    Row(
        Modifier.fillMaxWidth()
            .then(if (picked == null) Modifier.combinedClickable(role = Role.Button, onLongClickLabel = hold?.says, onLongClick = hold?.act, onClick = tap) else Modifier.triStateToggleable(picked, role = Role.Checkbox, onClick = tap).alpha(if (picked == ToggleableState.Off) NotPicked else 1f))
            .padding(start = 14.dp, end = if (hold == null) 14.dp else 2.dp, top = 10.dp, bottom = 10.dp),
        horizontalArrangement = Arrangement.spacedBy(14.dp), verticalAlignment = Alignment.CenterVertically,
    ) {
        // As wide as a book's cover, so the names stand in one line.
        Box(Modifier.width(44.dp).clearAndSetSemantics {}) {
            stack.rows.take(Stacks.MOST_COVERS).withIndex().reversed().forEach { (back, row) ->
                Box(Modifier.padding(start = (5 * back).dp).width(34.dp).rotate((back - 1) * 4f)) { BookCover(row.book.title, row.book.authors.firstOrNull(), row.coverUrl, small = true) }
            }
        }
        Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(4.dp)) {
            Text(stack.name, color = Theme.colors.ink, maxLines = if (Theme.largeText) 5 else 2, overflow = TextOverflow.Ellipsis, style = Theme.display(17))
            Text("Stack of ${stack.says}", color = Theme.colors.inkMuted, style = Theme.footnote)
        }
        when {
            picked != null -> PickMark(picked)
            stack.own != null -> MoreButton("Options for the stack ${stack.name}") { choices(stack.own!!) }
            else -> Chevron()
        }
    }
}
