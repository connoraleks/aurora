package live.bookworms.app.clubs

import androidx.compose.ui.semantics.SemanticsProperties
import androidx.compose.ui.test.assertIsEnabled
import androidx.compose.ui.test.assertIsNotEnabled
import androidx.compose.ui.test.hasContentDescription
import androidx.compose.ui.test.hasText
import androidx.compose.ui.test.isSelected
import kotlinx.coroutines.CompletableDeferred
import live.bookworms.app.data.BackendError
import live.bookworms.app.data.ClubCareBackend
import live.bookworms.app.data.ME
import live.bookworms.app.design.everyTargetIsBigEnough
import live.bookworms.rules.ClubRole
import live.bookworms.rules.Keepsake
import live.bookworms.rules.RoomLook
import live.bookworms.rules.ShelfStyle
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test
import org.robolectric.annotation.Config

/** Decorating a club's room. */
class DecorateSheetTest : OnTide() {
    private val care by lazy { ClubCare(service, yourClubs, club, "tide", ME, notes) }

    private fun open() {
        later { yourClubs.load() }
        onClubs { DecorateSheet(care, looks) { opened += "close" } }
        appears("Keepsakes")
    }

    private fun ready() = appears("set out")
    private fun picked() = page.onAllNodes(isSelected()).fetchSemanticsNodes().map { "${it.config[SemanticsProperties.Text].single()}" }
    private fun sent() = asked("saveClubRoom")
    private fun somebodyPicks(look: RoomLook) { service.clubPages += "tide" to service.clubPages.getValue("tide").copy(room = look) }
    private val room get() = service.clubPages.getValue("tide").room

    @Test fun `the shelf and the keepsakes as they are, and what you've earned to set out`() {
        service.earned = listOf(Keepsake.Mug)
        open()
        ready()
        assertEquals(listOf("Glass", "Plant", "Candle"), picked())
        for (words in listOf("Oak", "Walnut", "White", "Mug", "2 of 2 set out")) assertTrue(words, has(hasText(words)))
        for (words in listOf("Cat", "Trophy")) assertFalse(words, has(hasText(words)))
        button("Save").assertIsNotEnabled()
        assertTrue(has(hasText("The club's shelf, with the books it read together and a keepsake at each end.")))
        page.everyTargetIsBigEnough()
    }

    @Test fun `what you pick is saved together`() {
        service.earned = listOf(Keepsake.Mug)
        open()
        ready()
        button("Oak").press()
        // With both places taken, the first one makes room.
        button("Mug").press()
        until { picked() == listOf("Oak", "Plant", "Mug") }
        button("Save").press()
        until { opened == listOf("close") }
        assertEquals(listOf("""saveClubRoom tide {"room_shelf":"oak","room_keepsakes":["plant","mug"]}"""), sent())
        assertEquals(RoomLook(ShelfStyle.Oak, listOf(Keepsake.Plant, Keepsake.Mug)), club.page.value.club?.room)
    }

    @Test fun `put back as it was there's nothing to save`() {
        open()
        ready()
        button("Oak").press()
        button("Save").assertIsEnabled()
        button("Glass").press()
        button("Save").assertIsNotEnabled()
        called("Cancel").press()
        until { opened == listOf("close") }
    }

    @Test fun `a room without keepsakes`() {
        open()
        ready()
        button("Candle").press()
        button("Plant").press()
        appears("0 of 2 set out")
        button("Save").press()
        until { opened == listOf("close") }
        assertEquals(emptyList<Keepsake>(), room.keepsakes)
    }

    @Test fun `a keepsake somebody else set out can stay, and be put back`() {
        somebodyPicks(RoomLook(keepsakes = listOf(Keepsake.Cat, Keepsake.Plant)))
        open()
        ready()
        button("Cat").press()
        until { picked() == listOf("Glass", "Plant") }
        assertTrue(has(hasText("Cat")))
    }

    @Test fun `what somebody else picks meanwhile stays`() {
        open()
        ready()
        button("Oak").press()
        somebodyPicks(RoomLook(ShelfStyle.White, listOf(Keepsake.Plant)))
        later { club.load() }
        until { picked() == listOf("Oak", "Plant") }
        button("Save").press()
        until { opened == listOf("close") }
        assertEquals(RoomLook(ShelfStyle.Oak, listOf(Keepsake.Plant)), room)
    }

    @Test fun `until your account has answered nothing under your finger moves`() {
        service.earned = listOf(Keepsake.Mug)
        val gate = CompletableDeferred<Unit>()
        service.before = { if (it == "bookcase") gate.await() }
        open()
        appears("Glass")
        for (words in listOf("Candle", "Mug", "2 of 2 set out")) assertFalse(words, has(hasText(words)))
        button("Oak").assertIsEnabled()
        gate.complete(Unit)
        ready()
        assertTrue(has(hasText("Mug")))
    }

    @Test fun `when your keepsakes can't be asked about, the room's own are there`() {
        service.earned = listOf(Keepsake.Mug)
        fails("bookcase", broken)
        open()
        appears("Couldn't load your keepsakes.")
        for (words in listOf("Candle", "Plant")) button(words).assertIsEnabled()
        service.before = {}
        button("Try again").press()
        appears("Mug")
        goes("Couldn't load your keepsakes.")
    }

    @Test fun `what can't be saved says why, and stays as you picked it`() {
        open()
        ready()
        button("Oak").press()
        fails("saveClubRoom", broken)
        button("Save").press()
        appears("Couldn't save. Try again.")
        fails("saveClubRoom", BackendError(403, ClubCareBackend.NOT_YOURS, "keepsake not earned"))
        button("Save").press()
        appears("You can only set out keepsakes you've earned.")
        assertEquals("Oak", picked().first())
        // Picked differently, it's something else.
        button("Walnut").press()
        goes("You can only set out keepsakes you've earned.")
        assertTrue(opened.isEmpty())
    }

    @Test fun `closing asks about what you picked`() {
        open()
        ready()
        button("Oak").press()
        called("Cancel").press()
        appears("Save your changes?")
        dialog("Discard").press()
        until { opened == listOf("close") }
        assertEquals(emptyList<String>(), sent())
    }

    @Test fun `it stays while the phone turns`() {
        open()
        ready()
        button("Oak").press()
        until { picked().first() == "Oak" }
        turn.emulateSavedInstanceStateRestore()
        ready()
        assertEquals("Oak", picked().first())
    }

    @Test fun `who can't decorate it anymore is told once`() {
        open()
        ready()
        button("Oak").press()
        role(ClubRole.Member)
        later { club.load() }
        until { opened == listOf("close") }
        assertEquals("Only the owner and admins can decorate the club's room.", notes.now.value?.text)
    }

    @Test fun `and when that's the database's answer too`() {
        open()
        ready()
        button("Oak").press()
        role(ClubRole.Member)
        fails("saveClubRoom", BackendError(403, ClubCareBackend.NOT_YOURS, ""))
        button("Save").press()
        until { opened == listOf("close") }
        assertEquals("Only the owner and admins can decorate the club's room.", notes.now.value?.text)
    }

    @Test fun `out of the club it closes`() {
        service.clubs = emptyList()
        later { yourClubs.load() }
        onClubs { DecorateSheet(care, looks) { opened += "close" } }
        until { opened == listOf("close") }
        assertNull(notes.now.value)
    }

    @Test @Config(qualifiers = "w320dp-h891dp-xhdpi", fontScale = 2f) fun `in the largest text on the narrowest phone`() {
        service.earned = Keepsake.entries
        open()
        ready()
        for (shelf in RoomLook.SHELVES) assertTrue(shelf.name, has(hasText(shelf.name)))
        assertTrue(has(hasContentDescription("Shelf style")))
        page.everyTargetIsBigEnough()
    }
}
