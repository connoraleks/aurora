package live.bookworms.app.book

import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.FlowRow
import androidx.compose.runtime.Composable
import androidx.compose.runtime.key
import androidx.compose.ui.unit.dp
import live.bookworms.app.R
import live.bookworms.app.data.MyShelf
import live.bookworms.app.data.ShelfRow
import live.bookworms.app.design.FoldRow
import live.bookworms.app.design.Hint
import live.bookworms.app.design.SmallPill
import live.bookworms.app.library.ShelfMoves

/** The Shelves row of "More" (ShelvesRow on the iPhone): each of your own shelves, on while this copy stands there, and a new one. */
@Composable
internal fun ShelvesRow(copy: ShelfRow, moves: ShelfMoves, all: List<MyShelf>) =
    FoldRow(R.drawable.shelves, "Shelves", all.filter { copy.id in it.books }.joinToString { it.name }.ifEmpty { "Add to a shelf" }) {
        if (all.isEmpty()) Hint("Group books your way, like Favorites or Cozy fantasy. Friends see them on your profile.")
        FlowRow(horizontalArrangement = Arrangement.spacedBy(8.dp), verticalArrangement = Arrangement.spacedBy(14.dp)) {
            for (shelf in all) key(shelf.id) {
                val on = copy.id in shelf.books
                SmallPill(shelf.name, { moves.set(copy, shelf, !on, false) }, icon = if (on) R.drawable.check else R.drawable.plus, on = on, strong = on)
            }
            SmallPill("New shelf", { moves.make(copy) }, icon = R.drawable.plus)
        }
    }
