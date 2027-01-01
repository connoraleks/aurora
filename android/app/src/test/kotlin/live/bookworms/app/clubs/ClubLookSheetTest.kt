package live.bookworms.app.clubs

import androidx.compose.runtime.getValue
import androidx.compose.ui.semantics.SemanticsProperties
import androidx.compose.ui.semantics.getOrNull
import androidx.compose.ui.test.assertIsEnabled
import androidx.compose.ui.test.assertIsNotEnabled
import androidx.compose.ui.test.hasClickAction
import androidx.compose.ui.test.hasContentDescription
import androidx.compose.ui.test.hasSetTextAction
import androidx.compose.ui.test.hasText
import androidx.compose.ui.test.isSelected
import androidx.compose.ui.test.performTextReplacement
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import live.bookworms.app.data.BackendError
import live.bookworms.app.data.ClubCareBackend
import live.bookworms.app.data.ME
import live.bookworms.app.design.everyTargetIsBigEnough
import live.bookworms.rules.Bookplate
import live.bookworms.rules.ClubLook
import live.bookworms.rules.ClubRole
import live.bookworms.rules.PlateFrame
import live.bookworms.rules.PlateInk
import live.bookworms.rules.PlateMotif
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test
import org.robolectric.annotation.Config

/** A club's color, emblem and motto. */
class ClubLookSheetTest : OnTide() {
    private val care by lazy { ClubCare(service, yourClubs, club, "tide", ME, notes) }
    private val whale = Bookplate(PlateFrame.Seal, PlateInk.Navy, PlateMotif.Cat, "TW")

    private fun put(look: ClubLook) { service.clubPages += "tide" to service.clubPages.getValue("tide").copy(look = look) }

    private fun open(look: ClubLook = ClubLook()) {
        put(look)
        later {
            yourClubs.load()
            club.load()
        }
        onClubs {
            val known by club.page.collectAsStateWithLifecycle()
            known.club?.let { ClubLookSheet(care, it) { opened += "close" } }
        }
        appears("Club motto")
    }

    private fun choice(name: String) = page.onNode(hasClickAction() and (hasContentDescription(name) or hasText(name)) and !hasSetTextAction())
    /** The color is the first of them. */
    private fun picked() = page.onAllNodes(isSelected()).fetchSemanticsNodes().map { it.config.getOrNull(SemanticsProperties.ContentDescription)?.single() ?: "${it.config[SemanticsProperties.Text].single()}" }
    private fun color(name: String) = page.onAllNodes(hasClickAction() and hasContentDescription(name))[0]
    private val motto get() = page.onNode(hasSetTextAction() and hasText("Motto"))
    private fun save(): List<String> {
        button("Save").press()
        until { opened == listOf("close") }
        return asked("saveClubLook")
    }

    @Test fun `a club without a look`() {
        open()
        assertEquals(listOf("No color"), picked())
        for (words in listOf("Make an emblem", "Optional. One short line, up to 60 characters. It prints in the emblem's ink.", "Members see it on the club's page and its card. It also shows on invites and on the club's share pictures.")) assertTrue(words, has(hasText(words)))
        assertTrue(has(hasContentDescription("How it looks on the club's page")))
        button("Save").assertIsNotEnabled()
        page.everyTargetIsBigEnough()
    }

    @Test fun `a color, an emblem and a motto are saved together`() {
        open()
        choice("Forest").press()
        button("Make an emblem").press()
        appears("Match the emblem")
        motto.performTextReplacement("  One more   chapter ")
        assertEquals(listOf("""saveClubLook tide {"emblem":{"frame":"round","ink":"oxblood","motif":"book","initials":"T"},"motto":"One more chapter","color":"#1f5136"}"""), save())
        assertEquals("One more chapter", club.page.value.club?.look?.motto)
    }

    @Test fun `the club's own color shows, and can match the emblem again`() {
        open(ClubLook(whale, "", PlateInk.Forest.color))
        assertEquals("Forest", picked().first())
        button("Match the emblem").press()
        until { picked().first() == "Match the emblem" }
        assertEquals(listOf("""saveClubLook tide {"emblem":{"frame":"seal","ink":"navy","motif":"cat","initials":"TW"},"motto":null,"color":null}"""), save())
    }

    @Test fun `any color there is`() {
        open()
        page.onNode(hasClickAction() and hasText("Any color", substring = true)).press()
        appears("The color's number")
        page.onNode(hasSetTextAction() and hasContentDescription("Color number") or (hasSetTextAction() and hasText("Color number"))).performTextReplacement("2f6f73")
        called("Close").press()
        goes("The color's number")
        assertTrue(picked().isEmpty())
        assertEquals("#2f6f73", save().let { club.page.value.club?.look?.color })
    }

    @Test fun `without its emblem the club keeps the color you picked`() {
        open(ClubLook(whale, "Slowly", PlateInk.Forest.color))
        button("Remove emblem").press()
        appears("Make an emblem")
        save()
        assertEquals(ClubLook(null, "Slowly", PlateInk.Forest.color), club.page.value.club?.look)
    }

    @Test fun `an emblem that can't be printed isn't saved`() {
        open(ClubLook(whale))
        choice("None, initials only").press()
        page.onNode(hasSetTextAction() and hasText("Initials")).performTextReplacement("")
        appears("Pick a drawing or type your initials.")
        button("Save").assertIsNotEnabled()
        called("Cancel").press()
        appears("Discard what you wrote?")
    }

    @Test fun `a motto that's too long says so and isn't cut off`() {
        open()
        motto.performTextReplacement("x".repeat(61))
        appears("That's 61 characters. This can have 60.")
        button("Save").assertIsNotEnabled()
        // Spaces around it don't count.
        motto.performTextReplacement(" ${"x".repeat(60)} ")
        goes("That's")
        button("Save").assertIsEnabled()
    }

    @Test fun `a motto of only spaces is none`() {
        open()
        motto.performTextReplacement("   ")
        button("Save").assertIsNotEnabled()
        called("Cancel").press()
        until { opened == listOf("close") }
    }

    @Test fun `what somebody else picks meanwhile stays, and their motto comes in`() {
        open(ClubLook(motto = "Slowly"))
        choice("Forest").press()
        put(ClubLook(whale, "Slowly but surely"))
        later { club.load() }
        until { has(hasSetTextAction() and hasText("Slowly but surely")) }
        appears("Match the emblem")
        save()
        assertEquals(ClubLook(whale, "Slowly but surely", PlateInk.Forest.color), club.page.value.club?.look)
    }

    @Test fun `what you typed stays when they change it too`() {
        open(ClubLook(motto = "Slowly"))
        motto.performTextReplacement("Quickly")
        put(ClubLook(motto = "Slowly but surely"))
        later { club.load() }
        until { service.asked.count { it == "club tide" } > 1 || club.page.value.club?.look?.motto == "Slowly but surely" }
        page.waitForIdle()
        save()
        assertEquals("Quickly", club.page.value.club?.look?.motto)
    }

    @Test fun `what can't be saved says why, and stays as you made it`() {
        open()
        choice("Forest").press()
        fails("saveClubLook", broken)
        button("Save").press()
        appears("Couldn't save. Try again.")
        assertEquals("Forest", picked().first())
        assertTrue(opened.isEmpty())
    }

    @Test fun `it stays while the phone turns`() {
        open()
        choice("Forest").press()
        motto.performTextReplacement("Slowly")
        turn.emulateSavedInstanceStateRestore()
        appears("Club motto")
        assertEquals("Forest", picked().first())
        assertTrue(has(hasSetTextAction() and hasText("Slowly")))
    }

    @Test fun `who can't change it anymore is told`() {
        open()
        choice("Forest").press()
        role(ClubRole.Member)
        fails("saveClubLook", BackendError(403, ClubCareBackend.NOT_YOURS, ""))
        button("Save").press()
        until { opened == listOf("close") }
        assertEquals("Only the owner and admins can change how the club looks.", notes.now.value?.text)
    }

    @Test @Config(qualifiers = "w320dp-h891dp-xhdpi", fontScale = 2f) fun `in the largest text on the narrowest phone`() {
        open(ClubLook(whale, "One more chapter, and then another one before we sleep", PlateInk.Forest.color))
        assertFalse(has(hasText("Make an emblem")))
        page.everyTargetIsBigEnough()
    }
}
