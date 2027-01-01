package live.bookworms.app.library

import androidx.lifecycle.ViewModel
import androidx.lifecycle.viewModelScope
import kotlinx.coroutines.flow.first
import kotlinx.coroutines.launch
import kotlinx.coroutines.withTimeoutOrNull
import live.bookworms.app.data.ShelfRow
import live.bookworms.rules.Dragging
import live.bookworms.rules.InsideOrder
import live.bookworms.rules.Keepsake
import live.bookworms.rules.KeepsakeSpot
import live.bookworms.rules.Keepsakes
import live.bookworms.rules.Landing
import live.bookworms.rules.LibraryArrangement
import live.bookworms.rules.OrderOffer
import live.bookworms.rules.OwnShelves
import live.bookworms.rules.SectionMove
import live.bookworms.rules.ShelfLook
import live.bookworms.rules.ShelfOrder
import live.bookworms.rules.Stacks

/** What a carried book can be over. */
internal sealed interface Spot {
    /** A section: what's [placed] there, or its name and what else is on it. [stands] is any of it, also a keepsake and an empty place. */
    data class On(val section: SectionView, val placed: Placed? = null, val stands: Stands? = placed?.let(Stands::Book)) : Spot

    /** The name of one of your shelves, at the top while a book is carried. */
    data class Pill(val id: String, val name: String) : Spot

    /** "Take out of the stack". */
    data object Out : Spot
}

/** What letting a book or a keepsake go does. */
internal sealed interface Drop {
    data class Beside(val section: SectionView, val target: String, val after: Boolean) : Drop
    data class Together(val target: ShelfRow) : Drop
    data class Into(val stack: StackView) : Drop
    data class Refused(val words: String) : Drop
    data class Move(val section: SectionView, val how: SectionMove) : Drop

    /** [section] is that shelf's, or null when it was let go on its name. */
    data class OnShelf(val id: String, val name: String, val section: SectionView? = null) : Drop

    /** Nothing moves, because the books aren't in your order. The note says [why], and offers the order where they are, with the book where it was let go if it [places] it. */
    data class Back(val section: SectionView, val target: String, val after: Boolean, val why: String, val button: String, val arrangement: LibraryArrangement?, val places: Boolean) : Drop
    data object Out : Drop

    /** A keepsake, [beside] what's there or at the end of the section. */
    data class Stand(val section: SectionView, val keepsake: Keepsake, val spot: KeepsakeSpot, val beside: Stands?, val after: Boolean) : Drop
}

/** The shelf of yours a section of the Library shows. */
private fun LibraryView.own(section: SectionView): ShelfCount? = if (shelf != null) null else shelves.find { "shelf-${it.id}" == section.key }

/** Its books stand where you put them, so they can be moved among each other. */
internal fun LibraryView.arranges(section: SectionView): Boolean = when {
    narrowed || picked != null || loan != null -> false
    shelf != null -> shelf.order == ShelfOrder.Mine
    else -> arrangement.normalized.order == InsideOrder.Mine && (Stacks.standOn(section.key) || own(section) != null)
}

/**
 * What happens to the [carried] book when it's let go on this [spot], [x] and [y] being where on it,
 * as shares of its size. Null when nothing does.
 */
internal fun LibraryView.drop(carried: ShelfRow, spot: Spot, x: Double, y: Double, today: String): Drop? {
    if (picked != null) return null
    if (spot is Spot.Pill) return Drop.OnShelf(spot.id, spot.name)
    if (spot !is Spot.On) return null
    val (section, placed) = spot
    val here = section.books.any { it.row.id == carried.id }
    val status = shelf == null && Stacks.standOn(section.key)
    if (placed is Placed.Stacked && placed.stack.own != null) {
        return when {
            placed.stack.rows.any { it.id == carried.id } -> null
            placed.stack.rows.first().status != carried.status -> Drop.Refused("Stacks hold books with one status, like all Read.")
            else -> Drop.Into(placed.stack)
        }
    }
    val target = (placed as? Placed.One)?.standing?.row
    if (target?.id == carried.id) return null
    val landing = target?.let { Dragging.landing(x, y, inList = layout == Layout.List, canStack = status && !narrowed && it.status == carried.status) }
    if (landing == Landing.Stack) return Drop.Together(target)
    val after = landing == Landing.After
    if (target != null && here && arranges(section)) return Drop.Beside(section, target.id, after)
    if (!here) {
        if (status) return Dragging.move(section.key, carried.status, carried.finishedOn, today)?.let { Drop.Move(section, it) }
        own(section)?.let { return Drop.OnShelf(it.id, it.name, section) }
    }
    if (target == null || narrowed) return null
    return goesBack(section, target.id, after)
}

private fun LibraryView.goesBack(section: SectionView, target: String, after: Boolean): Drop? {
    if (shelf != null) return shelf.order.note?.let { Drop.Back(section, target, after, it, OwnShelves.USE_MINE, null, places = true) }
    val offer: OrderOffer = arrangement.offer() ?: return null
    return Drop.Back(section, target, after, offer.why, offer.button, offer.arrangement, offer.places)
}

/** The same for a keepsake: to one side of what stands [beside] it, or at the end of the [section]. */
internal fun LibraryView.stand(keepsake: Keepsake, look: ShelfLook, section: SectionView, beside: Stands?, after: Boolean): Drop.Stand? {
    if (picked != null || section !in holding) return null
    val tiles = section.stands
    val index = tiles.indexOfFirst { it.key == beside?.key }
    val at = if (index < 0) tiles.size else if (after) index + 1 else index
    return Keepsakes.placed(look.keepsakes, look.spots, keepsake, section.key, tiles.map { if (it is Stands.Keep) Keepsakes.Tile.Keep(it.keepsake) else Keepsakes.Tile.Book(it.ids.first()) }, at)
        ?.let { Drop.Stand(section, keepsake, it, tiles.getOrNull(index), after) }
}

/** The same on a stack's own page, where they only change places or leave. */
internal fun stackDrop(section: SectionView, carried: ShelfRow, spot: Spot, x: Double, y: Double, inList: Boolean): Drop? {
    if (spot == Spot.Out) return Drop.Out
    val target = ((spot as? Spot.On)?.placed as? Placed.One)?.standing?.row?.takeIf { it.id != carried.id } ?: return null
    return Drop.Beside(section, target.id, after = Dragging.landing(x, y, inList, canStack = false) == Landing.After)
}

/** Does it. The books may have changed since it was picked up, so what's sent is made from how they stand when it's let go. */
class Drops internal constructor(private val library: LibraryModel, private val shelf: ShelfModel, private val mine: MyShelves, private val stacks: StackStore, private val actions: BookActions) : ViewModel() {
    private val notes get() = actions.notes

    /** [ask] asks the day a book was read. */
    internal suspend fun run(drop: Drop, carried: ShelfRow, ask: (ShelfRow, day: String) -> Unit): Outcome {
        val row = shelf.row(carried.id) ?: return Outcome.Saved
        when (drop) {
            is Drop.Beside -> return library.view.value?.let { place(it, drop.section.key, row.id, drop.target, drop.after) } ?: Outcome.Saved
            is Drop.Together -> return together(row, listOfNotNull(shelf.row(drop.target.id)))
            is Drop.Into -> return together(row, drop.stack.rows.mapNotNull { shelf.row(it.id)?.takeIf { now -> now.stackId == drop.stack.own } }.take(1))
            is Drop.Refused -> notes.show(drop.words)
            is Drop.Move -> when (val how = drop.how) {
                is SectionMove.Status -> return actions.setStatus(row, how.status)
                SectionMove.Undated -> return actions.finishEarlier(row, null, "Moved to ${drop.section.title}")
                is SectionMove.AskDay -> ask(row, how.suggested)
            }
            is Drop.OnShelf -> return mine.all.value?.find { it.id == drop.id }?.let { mine.put(it, listOf(row.id), tell = true) } ?: Outcome.Failed(MyShelves.GONE)
            is Drop.Back -> explain(drop, row.id)
            Drop.Out -> return stacks.takeOut(listOf(row))
            is Drop.Stand -> {}
        }
        return Outcome.Saved
    }

    private suspend fun together(row: ShelfRow, with: List<ShelfRow>): Outcome {
        val all = with + row
        // It went somewhere else meanwhile.
        if (with.isEmpty() || stacks.refuses(all) != null) return Outcome.Saved
        return stacks.stack(all)
    }

    /** Before another of its section, or at its end. */
    internal suspend fun put(section: String, moved: String, before: String?): Outcome {
        val view = library.view.value ?: return Outcome.Saved
        val target = before ?: view.sections.find { it.key == section }?.books?.lastOrNull { it.row.id != moved }?.row?.id ?: return Outcome.Saved
        return place(view, section, moved, target, after = before == null) ?: Outcome.Saved
    }

    /** Null when the book or the one it goes beside isn't there anymore, or stands there already. */
    private suspend fun place(view: LibraryView, key: String, moved: String, target: String, after: Boolean): Outcome? {
        val section = view.sections.find { it.key == key }?.takeIf(view::arranges) ?: return null
        val order = section.books.map { it.row.id }
        return arrange(view, section, order, Dragging.beside(order, moved, target, after))
    }

    private suspend fun arrange(view: LibraryView, section: SectionView, before: List<String>, order: List<String>): Outcome? {
        if (order == before) return null
        val shelfId = view.shelf?.id ?: view.own(section)?.id ?: return actions.arrange(order, read = section.key == "finished")
        return mine.all.value?.find { it.id == shelfId }?.let { mine.arrange(it, order) }
    }

    /** One tap changes to an order where it can stay, and puts it where it was let go. */
    private fun explain(drop: Drop.Back, moved: String) {
        val open = library.view.value?.shelf?.id
        notes.show("${drop.why}, so it went back.", drop.button) {
            val then = library.view.value ?: return@show
            drop.arrangement?.let(library::arrange) ?: library.sortShelf(ShelfOrder.Mine)
            // Only on the shelves it was let go on: another may have been opened meanwhile, or a filter.
            if (!drop.places || then.shelf?.id != open || then.narrowed) return@show
            viewModelScope.launch {
                // Not when it's changed again before the books stand in that order.
                val view = withTimeoutOrNull(5_000) {
                    library.view.first { it != null && if (drop.arrangement == null) it.shelf?.order == ShelfOrder.Mine else it.arrangement == drop.arrangement.normalized }
                } ?: return@launch
                when (val outcome = place(view, drop.section.key, moved, drop.target, drop.after)) {
                    is Outcome.Failed -> notes.show(outcome.words)
                    else -> notes.show("Now in My order")
                }
            }
        }
    }
}
