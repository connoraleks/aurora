package live.bookworms.rules

import kotlinx.serialization.Serializable
import kotlinx.serialization.json.JsonElement
import kotlinx.serialization.json.JsonObject
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

/** What a club hands out to its members, and how those who run it dress it, as the website has it. */
class ClubLooksTest {
    @Serializable
    private data class Handed(val on: Boolean, val members: Int, val titles: List<One>, val note: String?) {
        @Serializable
        data class One(val name: String, val amount: Int, val holders: List<String>, val reason: String)
    }

    @Test fun `who holds which title, and why`() = replay<JsonElement?, Handed>("club-superlatives") { stored ->
        (Superlatives.of(stored) ?: Superlatives()).run { Handed(on, members, titles.map { Handed.One(it.which.title, it.amount, it.holders, it.reason) }, note) }
    }

    @Test fun `for who isn't in the club there are none to read`() = assertNull(Superlatives.of(null))

    @Serializable
    private data class Badge(val role: ClubRole, val founder: String?, val titles: JsonElement?)

    @Test fun `one badge each, a title before what they are to the club`() = replay<Badge, String?>("club-member-badge") { ClubRoom.memberBadge("me", it.role, it.founder, Superlatives.of(it.titles)) }

    @Serializable
    private data class Out(val earned: List<String> = emptyList(), val out: List<String>, val tap: String? = null)

    private fun List<String>.keepsakes() = map { Keepsake.of(it)!! }

    @Test fun `the keepsakes there are to set out`() = replay<Out, List<String>>("room-keepsake-choices") { RoomLook.choices(it.earned.keepsakes(), it.out.keepsakes()).map(Keepsake::key) }
    @Test fun `a third takes the place of the first`() = replay<Out, List<String>>("room-keepsake-tap") { RoomLook(keepsakes = it.out.keepsakes()).toggled(Keepsake.of(it.tap)!!).keepsakes.map(Keepsake::key) }

    @Serializable
    private data class Room(val shelf: String, val keepsakes: List<String>)

    @Test fun `a room as it's stored`() = replay<Room, JsonObject>("room-stored") { room -> RoomLook(ShelfStyle.entries.first { it.key == room.shelf }, room.keepsakes.keepsakes()).stored }

    @Test fun `what you picked goes on what somebody else picked meanwhile`() {
        val was = RoomLook(ShelfStyle.Glass, listOf(Keepsake.Candle))
        val theirs = RoomLook(ShelfStyle.White, listOf(Keepsake.Cat))
        assertEquals(theirs, was.on(theirs, was))
        assertEquals(RoomLook(ShelfStyle.Oak, listOf(Keepsake.Cat)), was.copy(shelf = ShelfStyle.Oak).on(theirs, was))
        assertEquals(RoomLook(ShelfStyle.White, emptyList()), was.copy(keepsakes = emptyList()).on(theirs, was))
        val (plate, other) = Bookplate.sample("Tidewater") to Bookplate.sample("Moss")
        val had = ClubLook(plate, "Slowly", "#1f5136")
        val now = ClubLook(other, "Quickly", "#1f3a68")
        assertEquals(now, had.on(now, had))
        assertEquals(now.copy(emblem = null), had.copy(emblem = null).on(now, had))
        assertEquals(now.copy(motto = ""), had.copy(motto = "").on(now, had))
        assertEquals(now.copy(color = null), had.copy(color = null).on(now, had))
    }

    @Test fun `a room always has a board`() {
        assertEquals(listOf("glass", "oak", "walnut", "white"), RoomLook.SHELVES.map { it.key })
    }

    @Serializable
    private data class Plate(val frame: String, val ink: String, val motif: String? = null, val initials: String = "") {
        fun plate() = Bookplate(PlateFrame.entries.first { it.key == frame }, PlateInk.entries.first { it.key == ink }, PlateMotif.entries.find { it.key == motif }, initials)
    }

    @Serializable
    private data class Look(val emblem: Plate?, val motto: String, val color: String?)

    @Test fun `a look as it's stored`() = replay<Look, JsonObject>("club-look-stored") { ClubLook(it.emblem?.plate(), it.motto, it.color).stored }

    @Test fun `a new emblem starts with the club's initials`() = replay<String, Plate>("club-emblem-sample") { club -> Bookplate.sample(club).let { Plate(it.frame.key, it.ink.key, it.motif?.key, it.initials) } }

    @Test fun `its card names nobody and leads nowhere`() {
        val card = Moment.ClubCard("tide", "Tidewater")
        assertEquals("Club card", card.label)
        assertEquals("The picture has the club's name, what it has read, and books you have in common. It names nobody.", card.note)
        assertEquals("Tidewater's club card, on a picture to share", card.alt)
        assertNull(card.link("https://bookworms.live"))
        assertTrue(listOf(Moment.Streak(3), Moment.ClubPick("cb", "e", "Tidewater", "Emma"), Moment.Portrait).all { it.link("https://bookworms.live") != null })
    }


}
