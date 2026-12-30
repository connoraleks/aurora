package live.bookworms.rules

import kotlin.math.floor
import kotlin.math.max
import kotlin.math.min

/** A box on a spine, from its top left corner. Like every size here it's a share of the shelf's height. */
data class SpineBox(val x: Double, val y: Double, val w: Double, val h: Double)

/**
 * How a drawn spine is bound, so a shelf looks like books from different printers. Jackets, blocks
 * of color and paperbacks with a stripe are [smooth], the others cloth or leather.
 */
enum class SpineBinding(val smooth: Boolean = false) {
    /** Gilt double rules at the head and foot, and a small diamond above the author. */
    Cloth,

    /** Leather with raised bands, the author set across the foot. */
    Bands,

    /** Cloth with a paper title label pasted on. */
    Label,

    /** A dust jacket with a block of color at the foot that holds the author. */
    Jacket(smooth = true),

    /** A block of color at the head and the publisher's dot at the foot. */
    Block(smooth = true),

    /** A paperback with one stripe down its side, the author first. */
    Stripe(smooth = true),
    ;

    internal companion object {
        /** What suits each genre. A book gets one of them by its title. */
        private val suiting = mapOf(
            "fantasy" to listOf(Bands, Label, Cloth),
            "historical-fiction" to listOf(Bands, Label, Cloth),
            "religion" to listOf(Bands, Cloth),
            "science-fiction" to listOf(Block, Stripe, Jacket),
            "science" to listOf(Stripe, Block),
            "horror" to listOf(Jacket, Block, Stripe),
            "true-crime" to listOf(Jacket, Block),
            "mystery" to listOf(Jacket, Stripe, Label),
            "thriller" to listOf(Jacket, Stripe, Block),
            "young-adult" to listOf(Stripe, Jacket, Block),
            "adventure" to listOf(Block, Jacket),
            "business" to listOf(Block, Stripe),
            "dystopian" to listOf(Block, Jacket),
            "classics" to listOf(Cloth, Label),
            "literary-fiction" to listOf(Cloth, Stripe),
            "poetry" to listOf(Label, Cloth),
            "history" to listOf(Bands, Cloth, Label),
            "biography" to listOf(Jacket, Cloth),
            "memoir" to listOf(Stripe, Cloth, Jacket),
            "philosophy" to listOf(Label, Cloth),
            "short-stories" to listOf(Stripe, Cloth),
            "politics" to listOf(Cloth),
            "plays" to listOf(Cloth, Label),
            "humor" to listOf(Stripe, Block),
            "children" to listOf(Block, Stripe),
            "cooking" to listOf(Stripe, Label),
            "graphic-novels" to listOf(Block, Stripe, Jacket),
            "self-help" to listOf(Stripe, Block),
        )
        private val plain = listOf(Cloth, Stripe)

        /** [hash] is a number from 0 to 1 worked out from the title, or its series. */
        fun of(genre: String?, hash: Double): SpineBinding = (suiting[genre] ?: plain).let { it[min(it.size - 1, floor(hash * it.size).toInt())] }
    }
}

enum class MarkKind {
    /** A gilt line in the accent color. */
    Rule,

    /** A thin line in the title's color. */
    Hairline,

    /** A flat block of the accent. */
    Block,

    /** The same down the side. */
    Stripe,

    /** A raised band in the leather. */
    Band,

    /** A paper label with a frame. */
    Label,

    /** A filled one. Its box is the square before it's turned. */
    Diamond,

    /** The same, outlined. */
    Lozenge,
    Dot,
}

data class SpineMark(val kind: MarkKind, val box: SpineBox)

/** Where everything goes on a spine: its [marks] in the order they're painted, under the lettering, and the biggest the title may be set before its style's scale. */
internal class SpineFrame(val marks: List<SpineMark>, val title: SpineBox, val titleMost: Double, val author: SpineBox?) {
    companion object {
        /** One gilt line. */
        private const val RULE = 0.0065

        /** On a book thinner than this a pasted label runs nearly edge to edge, so its title stays readable. */
        private const val THIN_LABEL = 0.17

        /** A spine [w] thick and [h] tall. [author] is how long the author's surname runs down it: 0 for none, and any length on raised bands, where it's set across. */
        fun of(binding: SpineBinding, w: Double, h: Double, author: Double): SpineFrame {
            val marks = mutableListOf<SpineMark>()
            val u = RULE
            val named = author > 0
            fun across(kind: MarkKind, y: Double, tall: Double) = marks.add(SpineMark(kind, SpineBox(0.0, y, w, tall)))
            fun centered(kind: MarkKind, y: Double, side: Double) = marks.add(SpineMark(kind, SpineBox((w - side) / 2, y - side / 2, side, side)))

            /** The middle [share] of the spine. */
            fun inner(share: Double, y: Double, tall: Double) = SpineBox((w * (1 - share)) / 2, y, w * share, tall)
            return when (binding) {
                SpineBinding.Bands -> {
                    val at = if (named) listOf(0.1, 0.235, 0.72, 0.855) else listOf(0.1, 0.19, 0.82, 0.91)
                    for (y in at) {
                        across(MarkKind.Band, h * y - 0.011, 0.022)
                        across(MarkKind.Rule, h * y - 0.022, u * 0.8)
                        across(MarkKind.Rule, h * y + 0.018, u * 0.8)
                    }
                    if (named) centered(MarkKind.Lozenge, (h * (at[0] + at[1])) / 2, 0.029)
                    SpineFrame(marks, inner(0.86, h * at[1] + 0.035, h * (at[2] - at[1]) - 0.07), 0.1, if (named) inner(0.8, h * at[2] + 0.023, h * (at[3] - at[2]) - 0.046) else null)
                }
                SpineBinding.Label -> {
                    val thin = w < THIN_LABEL
                    val top = h * 0.13
                    val tall = h * if (named) 0.52 else 0.64
                    val room = min(author, h - 0.105 - top - tall)
                    across(MarkKind.Rule, 0.05, u * 1.4)
                    across(MarkKind.Rule, h - 0.06, u * 1.4)
                    marks += SpineMark(MarkKind.Label, inner(if (thin) 0.94 else 0.82, top, tall))
                    SpineFrame(marks, inner(if (thin) 0.8 else 0.62, top + 0.03, tall - 0.06), 0.085, if (named) inner(1.0, h - 0.085 - room, room) else null)
                }
                SpineBinding.Jacket -> {
                    val foot = if (named) author + 0.075 else 0.085
                    across(MarkKind.Block, h - foot, foot)
                    SpineFrame(marks, inner(0.9, 0.055, h - foot - 0.085), 0.115, if (named) inner(1.0, h - foot + 0.03, author) else null)
                }
                SpineBinding.Block -> {
                    val top = h * 0.12
                    across(MarkKind.Block, 0.0, top)
                    across(MarkKind.Hairline, top + u * 1.6, u)
                    centered(MarkKind.Dot, h - 0.045, min(0.036, w * 0.32))
                    val taken = if (named) author + 0.03 else 0.0
                    SpineFrame(marks, inner(0.9, top + 0.04, h - top - 0.14 - taken), 0.105, if (named) inner(1.0, h - 0.09 - author, author) else null)
                }
                SpineBinding.Stripe -> {
                    marks += SpineMark(MarkKind.Stripe, SpineBox(w * 0.13, 0.0, max(0.011, w * 0.075), h))
                    val taken = if (named) author + 0.04 else 0.0
                    fun beside(y: Double, tall: Double) = SpineBox(w * 0.22, y, w * 0.71, tall)
                    SpineFrame(marks, beside(0.055 + taken, h - 0.11 - taken), 0.1, if (named) beside(0.055, author) else null)
                }
                SpineBinding.Cloth -> {
                    across(MarkKind.Rule, 0.05, u * 1.6)
                    across(MarkKind.Rule, 0.071, u * 0.8)
                    across(MarkKind.Rule, h - 0.076, u * 0.8)
                    across(MarkKind.Rule, h - 0.06, u * 1.6)
                    if (named) centered(MarkKind.Diamond, h - 0.14 - author, 0.021)
                    val taken = if (named) author + 0.08 else 0.0
                    SpineFrame(marks, inner(0.86, 0.105, h - 0.2 - taken), 0.1, if (named) inner(1.0, h - 0.1 - author, author) else null)
                }
            }
        }
    }
}
