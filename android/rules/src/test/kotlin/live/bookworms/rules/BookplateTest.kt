package live.bookworms.rules

import kotlinx.serialization.Serializable
import kotlinx.serialization.json.JsonElement
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNotNull
import org.junit.Test

/** What a bookplate can be, how it's kept, and where each part of it stands. */
class BookplateTest {
    @Serializable private data class Lists(val frames: List<Frame>, val inks: List<Ink>, val motifs: List<Named>, val paper: String, val initials: Int, val small: Double)
    @Serializable private data class Frame(val key: String, val label: String, val tone: PlateTone, val scale: Double)
    @Serializable private data class Ink(val key: String, val label: String, val color: String)
    @Serializable private data class Named(val key: String, val label: String)

    @Test fun `the frames, inks and drawings there are`() = replay<String, Lists>("bookplate-lists") {
        Lists(
            PlateFrame.entries.map { Frame(it.key, it.label, it.tone, it.scale) }, PlateInk.entries.map { Ink(it.key, it.label, it.color) }, PlateMotif.entries.map { Named(it.key, it.label) },
            Bookplate.PAPER, Bookplate.MOST_INITIALS, Bookplate.SMALL,
        )
    }

    @Test fun `one that's kept, or none when it can't be drawn`() = replay<JsonElement, Bookplate?>("bookplate-read", Bookplate::of)

    @Test fun `as it's kept`() = replay<Bookplate, JsonElement?>("bookplate-store") { it.stored }

    @Test fun `why one can't be kept`() = replay<Bookplate, String?>("bookplate-problem") { it.problem }

    @Serializable private data class Whose(val plate: Bookplate, val owner: String?)

    @Test fun `what's read out`() = replay<Whose, String>("bookplate-label") { it.plate.label(it.owner) }

    @Serializable private data class Sized(val plate: Bookplate, val size: Double)

    @Test fun `where the drawing and the initials stand at each size`() = replay<Sized, PlateLayout>("bookplate-layout") { it.plate.layout(it.size) }

    @Serializable private data class Framed(val frame: PlateFrame, val small: Boolean)

    @Test fun `the pieces of a frame`() = replay<Framed, List<PlatePiece>>("bookplate-frame") { it.frame.pieces(it.small) }

    @Test fun `initials as they're kept`() = replay<String, String>("clean-initials", Bookplate::cleanInitials)

    @Test fun `the initials a name suggests`() = replay<String, String>("name-initials", Bookplate::initialsOf)

    @Test fun `a new one has yours`() {
        assertEquals(Bookplate(PlateFrame.Round, PlateInk.Oxblood, PlateMotif.Book, "SR"), Bookplate.sample("Sam Reed"))
        assertNotNull("without a name too", Bookplate.sample("").stored)
    }
}
