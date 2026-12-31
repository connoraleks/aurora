package live.bookworms.rules

import java.text.Normalizer
import java.util.Locale
import kotlin.math.PI
import kotlin.math.cos
import kotlin.math.sin
import kotlinx.serialization.SerialName
import kotlinx.serialization.Serializable
import kotlinx.serialization.json.JsonElement
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive

/** What a part of a bookplate is printed in. */
@Serializable
enum class PlateTone {
    @SerialName("paper") Paper,
    @SerialName("ink") Ink,
}

/** What's round it. [tone] is for what stands inside, and [scale] is how much of a round picture it fills. */
@Serializable
enum class PlateFrame(val key: String, val label: String, val tone: PlateTone, val scale: Double) {
    @SerialName("round") Round("round", "Round", PlateTone.Ink, 1.0),
    @SerialName("seal") Seal("seal", "Seal", PlateTone.Paper, 1.0),
    @SerialName("plate") Plate("plate", "Plate", PlateTone.Ink, 0.8);

    /** Back to front: paper with an inked border, or solid ink with a scalloped rim. A [small] one has no fine inner line. */
    fun pieces(small: Boolean): List<PlatePiece> = when (this) {
        Seal -> buildList {
            fun rim(r: Double, tone: PlateTone) = repeat(BUMPS) { i ->
                val at = i.toDouble() / BUMPS * PI * 2
                add(circle(hundredth(50 + cos(at) * 42), hundredth(50 + sin(at) * 42), r, tone))
            }
            // A hair of paper behind the ink, so a dark seal still has an edge on a dark page.
            rim(8.0, PlateTone.Paper)
            add(circle(50.0, 50.0, 43.0, PlateTone.Paper))
            rim(7.0, PlateTone.Ink)
            add(circle(50.0, 50.0, 42.0, PlateTone.Ink))
            if (!small) add(circle(50.0, 50.0, 36.5, PlateTone.Paper, 0.9))
        }
        Plate -> listOfNotNull(
            PlatePiece(3.0, 3.0, 94.0, 15.0, PlateTone.Paper), PlatePiece(7.0, 7.0, 86.0, 11.5, PlateTone.Ink, 2.5),
            PlatePiece(11.5, 11.5, 77.0, 8.0, PlateTone.Ink, 0.8).takeUnless { small },
        )
        Round -> listOfNotNull(circle(50.0, 50.0, 48.0, PlateTone.Paper), circle(50.0, 50.0, 45.0, PlateTone.Ink, 2.5), circle(50.0, 50.0, 40.5, PlateTone.Ink, 0.8).takeUnless { small })
    }

    private fun circle(x: Double, y: Double, r: Double, tone: PlateTone, line: Double? = null) = PlatePiece(hundredth(x - r), hundredth(y - r), r * 2, r, tone, line)

    private fun hundredth(n: Double) = Math.round(n * 100) / 100.0

    private companion object {
        /** How many bumps run round a seal's edge. */
        const val BUMPS = 18
    }
}

/** A square with round [corner]s, in a plate's 100 by 100: filled, or only its edge, [line] wide. A circle's corners are half its [side]. */
@Serializable
data class PlatePiece(val x: Double, val y: Double, val side: Double, val corner: Double, val tone: PlateTone, val line: Double? = null)

/** A bookplate is printed: its inks are the same on every theme. */
@Serializable
enum class PlateInk(val key: String, val label: String, val color: String) {
    @SerialName("oxblood") Oxblood("oxblood", "Oxblood", "#7a1f2b"),
    @SerialName("forest") Forest("forest", "Forest", "#1f5136"),
    @SerialName("navy") Navy("navy", "Navy", "#1f3a68"),
    @SerialName("plum") Plum("plum", "Plum", "#5b2a6b"),
    @SerialName("teal") Teal("teal", "Teal", "#0f5c63"),
    @SerialName("sepia") Sepia("sepia", "Sepia", "#6b4423"),
    @SerialName("rust") Rust("rust", "Rust", "#9a4513"),
    @SerialName("charcoal") Charcoal("charcoal", "Charcoal", "#2b2b33"),
}

/** The line drawings. Their paths are the website's (res/raw/bookplate_motifs.json). */
@Serializable
enum class PlateMotif(val key: String, val label: String) {
    @SerialName("book") Book("book", "Open book"),
    @SerialName("worm") Worm("worm", "Bookworm"),
    @SerialName("feather") Feather("feather", "Quill"),
    @SerialName("coffee") Coffee("coffee", "Coffee"),
    @SerialName("glasses") Glasses("glasses", "Glasses"),
    @SerialName("flame") Flame("flame", "Flame"),
    @SerialName("cat") Cat("cat", "Cat"),
    @SerialName("dog") Dog("dog", "Dog"),
    @SerialName("bird") Bird("bird", "Bird"),
    @SerialName("rabbit") Rabbit("rabbit", "Rabbit"),
    @SerialName("snail") Snail("snail", "Snail"),
    @SerialName("turtle") Turtle("turtle", "Turtle"),
    @SerialName("leaf") Leaf("leaf", "Leaf"),
    @SerialName("flower") Flower("flower", "Flower"),
    @SerialName("tree") Tree("tree", "Pine tree"),
    @SerialName("mountain") Mountain("mountain", "Mountain"),
    @SerialName("moon") Moon("moon", "Moon"),
    @SerialName("sun") Sun("sun", "Sun"),
    @SerialName("sparkles") Sparkles("sparkles", "Sparkles"),
    @SerialName("heart") Heart("heart", "Heart"),
    @SerialName("crown") Crown("crown", "Crown"),
    @SerialName("key") Key("key", "Key"),
    @SerialName("anchor") Anchor("anchor", "Anchor"),
    @SerialName("compass") Compass("compass", "Compass"),
    @SerialName("castle") Castle("castle", "Castle"),
    @SerialName("swords") Swords("swords", "Swords"),
    @SerialName("ghost") Ghost("ghost", "Ghost"),
    @SerialName("rocket") Rocket("rocket", "Rocket"),
    @SerialName("telescope") Telescope("telescope", "Telescope"),
    @SerialName("lighthouse") Lighthouse("lighthouse", "Lighthouse"),
}

/** Where the parts inside a frame stand, in a plate's 100 by 100. The one that isn't drawn is null. */
@Serializable
data class PlateLayout(val motif: Motif?, val initials: Initials?) {
    @Serializable data class Motif(val x: Double, val y: Double, val size: Double, val stroke: Double)

    /** They're centered across, and [y] is their middle. */
    @Serializable data class Initials(val y: Double, val size: Double, val spacing: Double)
}

/**
 * A little emblem a reader makes of their own: a frame, an ink, a line drawing and up to three
 * initials (src/domain/bookplate.ts). [motif] is null for the initials alone.
 */
@Serializable
data class Bookplate(val frame: PlateFrame, val ink: PlateInk, val motif: PlateMotif? = null, val initials: String = "") {
    /** As it's kept, without what's empty. Null when there's nothing to print. */
    val stored: JsonObject? get() {
        val letters = cleanInitials(initials)
        if (motif == null && letters.isEmpty()) return null
        return JsonObject(listOfNotNull("frame" to frame.key, "ink" to ink.key, motif?.let { "motif" to it.key }, letters.takeIf(String::isNotEmpty)?.let { "initials" to it }).associate { (key, value) -> key to JsonPrimitive(value) })
    }

    /** Why it can't be kept, in words to show. */
    val problem: String? get() {
        val letters = cleanInitials(initials)
        return when {
            motif == null && letters.isEmpty() -> "Pick a drawing or type your initials."
            letters in REFUSED -> "Pick different initials."
            else -> null
        }
    }

    /** What's read out for it. */
    fun label(owner: String? = null): String = (owner?.let { "$it's bookplate" } ?: "Bookplate") + ": " +
        listOfNotNull(motif?.label?.lowercase(Locale.ROOT), initials.takeIf(String::isNotEmpty)?.let { "initials ${it.toList().joinToString(" ")}" }).joinToString()

    /** For one drawn [size] across. Initials beside a drawing would be too small to read on a [SMALL] one. */
    fun layout(size: Double): PlateLayout {
        val small = size < SMALL
        // Square corners have room to fill. In a round frame everything keeps nearer the middle.
        val roomy = frame == PlateFrame.Plate
        fun drawing(box: Double, y: Double, stroke: Double) = PlateLayout.Motif(50 - box / 2, y, box, stroke)
        return when {
            motif != null && initials.isNotEmpty() && !small -> PlateLayout(
                drawing(if (roomy) 40.0 else 34.0, if (roomy) 15.0 else 20.0, 2.0), PlateLayout.Initials(if (roomy) 72.0 else 70.0, if (initials.length == 3) 15.0 else 17.0, 1.5),
            )
            motif != null -> (if (small) 52.0 else if (roomy) 50.0 else 46.0).let { PlateLayout(drawing(it, 50 - it / 2, if (small) 2.4 else 2.0), null) }
            else -> PlateLayout(null, PlateLayout.Initials(51.0, when (initials.length) { 3 -> 24.0; 2 -> 34.0; else -> 40.0 }, if (initials.length > 1) 1.0 else 0.0))
        }
    }

    companion object {
        const val PAPER = "#f5eedd"
        const val MOST_INITIALS = 3
        const val SMALL = 40.0

        /** Three letters that spell something nobody should have to see on a page. */
        private val REFUSED = setOf("ASS", "CUM", "FAG", "FCK", "FUC", "FUK", "KKK", "NIG", "SEX", "TIT")

        /** From what's kept. Null when there's none, or none this app can draw. A drawing only a newer app has leaves the initials. */
        fun of(stored: JsonElement?): Bookplate? {
            val parts = stored.parts ?: return null
            val frame = PlateFrame.entries.find { it.key == parts["frame"].text } ?: return null
            val ink = PlateInk.entries.find { it.key == parts["ink"].text } ?: return null
            val motif = PlateMotif.entries.find { it.key == parts["motif"].text }
            val letters = cleanInitials(parts["initials"].text.orEmpty())
            if (motif == null && letters.isEmpty()) return null
            return Bookplate(frame, ink, motif, letters.takeUnless { it in REFUSED }.orEmpty())
        }

        /** Capitals and digits alone, an accented letter as its plain one, and no more than fit. */
        fun cleanInitials(text: String): String = Normalizer.normalize(text, Normalizer.Form.NFD).uppercase(Locale.ROOT).filter { it in 'A'..'Z' || it in '0'..'9' }.take(MOST_INITIALS)

        /** Of the first and the last word of a name. */
        fun initialsOf(name: String): String {
            val words = name.split(Regex("\\s+")).filter(String::isNotEmpty)
            return cleanInitials(listOfNotNull(words.firstOrNull(), words.lastOrNull().takeIf { words.size > 1 }).joinToString("") { it.take(1) })
        }

        /** What a new one starts as. */
        fun sample(name: String) = Bookplate(PlateFrame.Round, PlateInk.Oxblood, PlateMotif.Book, initialsOf(name))
    }
}
