package live.bookworms.app.library

import androidx.compose.foundation.lazy.grid.LazyGridState
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.SideEffect
import androidx.compose.runtime.saveable.listSaver
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp

/**
 * The row of spines at the top of the page, or the head over them. A row holds other books once the
 * page is as wide as something else, so its number alone doesn't find it again.
 */
internal data class TopRow(val index: Int, val offset: Int, val wide: Dp, val section: String, val row: Int, /** The first thing on it. */ val piece: String)

private fun SectionView.standing(room: SpineRoom): List<List<Piece>> = if (folded || spines.isEmpty()) emptyList() else spineRows(room)

private fun LazyGridState.topRow(sections: List<SectionView>, room: SpineRoom): TopRow? {
    val first = layoutInfo.visibleItemsInfo.find { it.index == firstVisibleItemIndex } ?: return null
    val key = first.key as? String ?: return null
    for (section in sections) {
        val row = if (key == "shelf ${section.key}") -1 else key.removePrefix(section.key + ROW).toIntOrNull() ?: continue
        return TopRow(first.index, firstVisibleItemScrollOffset, room.wide, section.key, row, section.standing(room).getOrNull(row)?.first()?.key.orEmpty())
    }
    return null
}

/** Where [top] is now: the rows over it hold more or fewer books than they did too. */
private fun List<SectionView>.indexOf(top: TopRow, room: SpineRoom): Int? {
    var index = top.index
    for (section in this) {
        val rows = section.standing(room)
        if (section.key == top.section) return if (top.row < 0) index else index - top.row + rows.indexOfFirst { row -> row.any { it.key == top.piece } }.coerceAtLeast(0)
        index += rows.size - section.standing(room.asWideAs(top.wide)).size
    }
    return null
}

private class Top(var row: TopRow?, var look: () -> TopRow? = { null })

private val saver = listSaver<Top, Any>({ top -> top.look()?.run { listOf(index, offset, wide.value, section, row, piece) }.orEmpty() }) { saved ->
    Top(saved.takeIf { it.isNotEmpty() }?.let { TopRow(it[0] as Int, it[1] as Int, (it[2] as Float).dp, it[3] as String, it[4] as Int, it[5] as String) })
}

/** The same books are at the top after the phone was turned or unfolded. */
@Composable
internal fun KeepsTheTop(grid: LazyGridState, view: LibraryView?, room: SpineRoom) {
    val sections = view?.takeIf { it.layout == Layout.Spines }?.sections.orEmpty()
    val top = rememberSaveable(saver = saver) { Top(null) }
    SideEffect { top.look = { grid.topRow(sections, room) } }
    LaunchedEffect(sections.isEmpty()) {
        val before = top.row
        if (before == null || sections.isEmpty()) return@LaunchedEffect
        top.row = null
        sections.indexOf(before, room)?.let { grid.scrollToItem(it, before.offset) }
    }
}
