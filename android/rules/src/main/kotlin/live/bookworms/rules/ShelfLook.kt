package live.bookworms.rules

import kotlinx.serialization.json.JsonElement

/** A board seen a little from above: the light along its [top], its front from its upper edge to its lower one, and the dark [edge] under it. */
data class BoardColors(val top: Tint, val from: Tint, val to: Tint, val edge: Tint)

/** A label set into a board: what it's filled with, the name, the quieter words, and the stars. */
data class LabelColors(val fill: Tint, val ink: Tint, val quiet: Tint, val star: Tint)

/**
 * The boards your books stand on (src/domain/shelf-look.ts, which says why each is as it is). They
 * look the same Night and Paper: a shelf is a thing. [wood] is what one hangs on, from its top down.
 */
enum class ShelfStyle(val key: String, val label: String, val board: BoardColors? = null, val labels: LabelColors? = null, val wood: Pair<String, String>? = null) {
    None("none", "None"),
    Oak(
        "oak", "Oak", BoardColors(Tint("#d9b077"), Tint("#c79a5b"), Tint("#a97c43"), Tint("#8a6232")),
        LabelColors(Tint("#5e3f1b"), Tint("#fbf1de"), Tint("#e0cba6"), Tint("#f0c67a")), "#5a3c1b" to "#6a4923",
    ),
    Walnut(
        "walnut", "Walnut", BoardColors(Tint("#8a5d3c"), Tint("#6f4729"), Tint("#52331c"), Tint("#3b2412")),
        LabelColors(Tint("#3c2513"), Tint("#f4e9d4"), Tint("#cdb99b"), Tint("#e8b765")), "#2b190d" to "#3a2414",
    ),
    White(
        "white", "White", BoardColors(Tint("#ffffff"), Tint("#f2efe8"), Tint("#d8d3c6"), Tint("#b9b3a4")),
        LabelColors(Tint("#d9d3c5"), Tint("#2b2620"), Tint("#564d41"), Tint("#8a5510")), "#544d44" to "#5f574d",
    ),
    Glass(
        "glass", "Glass", BoardColors(Tint("#ffffff", 0.55), Tint("#bed7e6", 0.3), Tint("#96b4c8", 0.16), Tint("#ffffff", 0.18)),
        LabelColors(Tint("#1f2a31", 0.82), Tint("#eef4f7"), Tint("#c6d3da"), Tint("#f0c67a")), "#2b190d" to "#3a2414",
    ),
}

/** What's behind the books of a shelf with a style: a soft shade around each, or a panel in its wood or your cards' color. */
enum class ShelfBack(val key: String, val label: String) { None("none", "None"), Blur("blur", "Blur"), Wood("wood", "Wood"), Color("color", "Color") }

/** The front of a shelf with a style: tall, with a label under each book, or thin, with its stars or its name on the page below. */
enum class ShelfEdge(val key: String, val label: String) { Labels("labels", "Labels"), Thin("thin", "Thin with ratings"), Names("names", "Thin with names") }

/** How your bookcase is built, the [keepsakes] set out in it in the order you did, and where those you moved stand. */
data class ShelfLook(
    val style: ShelfStyle = ShelfStyle.None, val back: ShelfBack = ShelfBack.Blur, val edge: ShelfEdge = ShelfEdge.Labels,
    val keepsakes: List<Keepsake> = emptyList(), val spots: Map<Keepsake, KeepsakeSpot> = emptyMap(),
) {
    /** With one of them moved, or left to find its own place again. */
    fun moving(keepsake: Keepsake, spot: KeepsakeSpot?): ShelfLook = copy(spots = Keepsakes.moved(spots, keepsake, spot))

    companion object {
        /** As it's stored. What can't be read is the look everybody starts with. */
        fun of(style: String?, back: String?, edge: String?, keepsakes: JsonElement? = null, spots: JsonElement? = null): ShelfLook = ShelfLook().let { plain ->
            ShelfLook(
                ShelfStyle.entries.find { it.key == style } ?: plain.style, ShelfBack.entries.find { it.key == back } ?: plain.back, ShelfEdge.entries.find { it.key == edge } ?: plain.edge,
                Keepsakes.clean(keepsakes), Keepsakes.cleanSpots(spots),
            )
        }
    }
}
