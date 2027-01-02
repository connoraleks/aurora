package live.bookworms.app.clubs

import androidx.compose.ui.semantics.SemanticsActions
import androidx.compose.ui.test.SemanticsNodeInteraction
import androidx.compose.ui.test.assertIsNotEnabled
import androidx.compose.ui.test.assertIsOff
import androidx.compose.ui.test.assertIsOn
import androidx.compose.ui.test.hasAnyAncestor
import androidx.compose.ui.test.hasClickAction
import androidx.compose.ui.test.hasContentDescription
import androidx.compose.ui.test.hasScrollToNodeAction
import androidx.compose.ui.test.hasText
import androidx.compose.ui.test.isDialog
import androidx.compose.ui.test.isHeading
import androidx.compose.ui.test.isToggleable
import androidx.compose.ui.test.onLast
import androidx.compose.ui.test.performScrollToNode
import androidx.compose.ui.test.performSemanticsAction
import java.time.ZoneOffset
import kotlinx.coroutines.CompletableDeferred
import live.bookworms.app.data.BackendError
import live.bookworms.app.data.Club
import live.bookworms.app.data.ClubBook
import live.bookworms.app.data.ME
import live.bookworms.app.design.everyTargetIsBigEnough
import live.bookworms.app.share.PictureFiles
import live.bookworms.app.share.PictureStudio
import live.bookworms.rules.ClubRole
import live.bookworms.rules.ReadWhen
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test
import org.robolectric.RuntimeEnvironment
import org.robolectric.annotation.Config

/** The books a club has read, and what who looks after it says of one: when it was, and whether it's the favorite. */
class ClubShelfBookTest : OnClubs() {
    private val model by lazy { ClubModel(service, yourClubs, copies, ME, "tide") { ZoneOffset.UTC } }
    private val reads by lazy { ClubReads(service, yourClubs, model, "tide", notes) { "2026-12-31" } }
    private val studio by lazy { PictureStudio(service, PictureFiles(RuntimeEnvironment.getApplication()), copies, ME) }
    private val showing by lazy { ShowingModel(service, model, "tide") }

    init {
        tide { club ->
            club.copy(finished = club.finished.map {
                when (it.id) {
                    "cb-Persuasion" -> it.copy(favorite = true, read = ReadWhen(2024, 3))
                    "cb-Ulysses" -> it.copy(read = ReadWhen(1998))
                    else -> it
                }
            })
        }
    }

    private fun tide(change: (Club) -> Club) {
        service.clubPages += "tide" to change(service.clubPages.getValue("tide"))
    }

    private fun show() {
        onClubs { ClubBooksPage(model, showing, reads, yourBooks, studio, ME, clubDoors, { time }) { opened += "back" } }
        appears("Reading now")
    }

    private fun SemanticsNodeInteraction.press() = performSemanticsAction(SemanticsActions.OnClick)
    private fun sent() = service.asked.filter { it.startsWith("setReadWhen") || it.startsWith("setFavorite") || it.startsWith("removeFinished") }
    private fun there(id: String): ClubBook? = service.clubPages.getValue("tide").finished.find { it.id == id }
    private val star = isToggleable() and hasText("Club favorite")
    private fun line(title: String, words: String) = has(hasClickAction() and hasText(title) and hasText(words))

    private fun open(title: String) {
        appears(title)
        called("Change $title").press()
        appears("On the club's shelf")
    }
    private fun confirm(action: String) = page.onAllNodes(hasText(action) and hasClickAction() and hasAnyAncestor(isDialog())).onLast().press()
    private fun closed() = goes("On the club's shelf")

    private fun choose(name: String, was: String, choice: String) {
        page.onNode(hasClickAction() and hasContentDescription("$name: $was")).press()
        until { has(hasScrollToNodeAction()) }
        page.onNode(hasScrollToNodeAction()).performScrollToNode(hasText(choice))
        dialog(choice).press()
        until { has(hasContentDescription("$name: $choice")) }
    }

    @Test fun `each says when the club read it, and which is the favorite`() {
        show()
        appears("Emma")
        assertTrue(line("Persuasion", "Club favorite · Mar 2024"))
        assertTrue(line("Ulysses", "1998"))
        assertFalse(line("Emma", "Club favorite"))
        page.everyTargetIsBigEnough()
    }

    @Test fun `who runs the club adds past ones from here, also before there is one`() {
        show()
        button("Add past books").press()
        assertEquals(listOf("past books of tide"), opened)
        assertTrue(has(hasText("3 books")))
        tide { it.copy(finished = emptyList()) }
        later { model.load() }
        appears("Nothing yet. Add what the club read before Book Worms, and it goes on the club's shelf.")
        assertFalse(has(hasText("Share how we rated", substring = true)) || has(hasText("0 books")))
        button("Add past books").press()
        assertEquals(2, opened.size)
    }

    @Test fun `a member changes none of it`() {
        tide { it.copy(role = ClubRole.Member) }
        show()
        appears("Emma")
        assertFalse(has(hasText("Add past books")) || has(hasContentDescription("Change Emma")))
        tide { it.copy(finished = emptyList()) }
        later { model.load() }
        until { !has(isHeading() and hasText("Finished")) }
    }

    @Test fun `when it was read is saved, and only that`() {
        show()
        open("Ulysses")
        button("Save").assertIsNotEnabled()
        assertTrue(has(hasText("When the club read it")) && has(hasText("The favorite always has a place on the club's shelf, with a star.")))
        page.onNode(star).assertIsOff()
        choose("Year, Ulysses", "1998", "2026")
        choose("Month, Ulysses", "Just the year", "December")
        page.everyTargetIsBigEnough()
        button("Save").press()
        closed()
        assertEquals(listOf("setReadWhen tide cb-Ulysses Dec 2026"), sent())
        assertTrue(line("Ulysses", "Dec 2026"))
        // And taken back.
        open("Ulysses")
        choose("Year, Ulysses", "2026", "Not sure")
        button("Save").press()
        closed()
        assertEquals("setReadWhen tide cb-Ulysses -", sent().last())
        until { !line("Ulysses", "Dec 2026") }
    }

    @Test fun `a favorite takes the star of the other, and only that is saved`() {
        show()
        open("Emma")
        page.onNode(star).press()
        page.onNode(star).assertIsOn()
        button("Save").press()
        closed()
        assertEquals(listOf("setFavorite cb-Emma true"), sent())
        until { line("Emma", "Club favorite") && !line("Persuasion", "Club favorite · Mar 2024") }
        assertTrue(line("Persuasion", "Mar 2024"))
        open("Emma")
        page.onNode(star).press()
        choose("Year, Emma", "Not sure", "2020")
        button("Save").press()
        closed()
        assertEquals(listOf("setReadWhen tide cb-Emma 2020", "setFavorite cb-Emma false"), sent().drop(1))
    }

    @Test fun `it's taken off for everyone once that was asked`() {
        show()
        open("Ulysses")
        button("Take off the shelf").press()
        appears("Take Ulysses off the club's shelf?")
        assertTrue(has(hasText("Its discussion goes with it, for everyone.")))
        dialog("Cancel").press()
        goes("Take Ulysses off the club's shelf?")
        assertTrue(sent().isEmpty())
        button("Take off the shelf").press()
        appears("Take Ulysses off the club's shelf?")
        confirm("Take off the shelf")
        closed()
        assertEquals(listOf("removeFinished tide cb-Ulysses"), sent())
        goes("Ulysses")
        assertNull(there("cb-Ulysses"))
    }

    @Test fun `when it didn't work the sheet says so and keeps what you picked`() {
        show()
        open("Emma")
        choose("Year, Emma", "Not sure", "2020")
        service.before = { if (it.startsWith("setReadWhen")) throw BackendError(500, "XX000", "no") }
        button("Save").press()
        appears("Couldn't save that. Try again.")
        assertTrue(has(hasContentDescription("Year, Emma: 2020")))
        service.before = { if (it.startsWith("removeFinished")) throw BackendError(null, "offline", "") }
        button("Take off the shelf").press()
        confirm("Take off the shelf")
        appears("You're offline. Check your connection and try again.")
        service.before = {}
        button("Save").press()
        closed()
        assertEquals(ReadWhen(2020), there("cb-Emma")?.read)
    }

    @Test fun `half of it saved is saved with the rest the next time`() {
        show()
        open("Emma")
        page.onNode(star).press()
        choose("Year, Emma", "Not sure", "2020")
        service.before = { if (it.startsWith("setFavorite")) throw BackendError(500, "XX000", "no") }
        button("Save").press()
        appears("Couldn't save that. Try again.")
        service.before = {}
        button("Save").press()
        closed()
        assertEquals(listOf(true, ReadWhen(2020)), there("cb-Emma")?.run { listOf(favorite, read) })
    }

    @Test fun `when the answer is lost the club is asked before it's said to have failed`() {
        show()
        open("Emma")
        page.onNode(star).press()
        service.after = { if (it.startsWith("setFavorite")) throw BackendError(504, "timeout", "") }
        button("Save").press()
        closed()
        open("Ulysses")
        service.after = { if (it.startsWith("removeFinished")) throw BackendError(504, "timeout", "") }
        button("Take off the shelf").press()
        confirm("Take off the shelf")
        closed()
        assertEquals(listOf("setFavorite cb-Emma true", "removeFinished tide cb-Ulysses"), sent())
    }

    @Test fun `one another admin took off meanwhile, and who isn't an admin anymore`() {
        show()
        open("Emma")
        choose("Year, Emma", "Not sure", "2020")
        val had = service.clubPages.getValue("tide")
        tide { club -> club.copy(finished = club.finished.filter { it.id != "cb-Emma" }) }
        button("Save").press()
        appears(GONE)
        // Nothing of it can be saved anymore, so nothing is asked about it.
        button("Save").assertIsNotEnabled()
        button("Take off the shelf").assertIsNotEnabled()
        called("Cancel").press()
        closed()
        assertFalse(has(hasText("Keep editing")))
        service.clubPages += "tide" to had
        later { model.load() }
        open("Emma")
        page.onNode(star).press()
        tide { it.copy(role = ClubRole.Member) }
        button("Save").press()
        appears("Only the owner and admins can change the club's shelf.")
        page.onNode(star).assertIsNotEnabled()
        called("Cancel").press()
        closed()
    }

    @Test fun `it says so as soon as it's known that another admin took it off`() {
        show()
        open("Emma")
        page.onNode(star).press()
        tide { club -> club.copy(finished = club.finished.filter { it.id != "cb-Emma" }) }
        assertFalse(has(hasText(GONE)))
        later { model.load() }
        appears(GONE)
        page.onNode(star).assertIsOn()
        called("Cancel").press()
        closed()
    }

    @Test fun `taking off what's gone already is no mistake`() {
        show()
        open("Emma")
        tide { club -> club.copy(finished = club.finished.filter { it.id != "cb-Emma" }) }
        button("Take off the shelf").press()
        confirm("Take off the shelf")
        closed()
    }

    @Test fun `it asks before a change is lost, and is there when the phone has turned`() {
        show()
        open("Emma")
        page.onNode(star).press()
        turn.emulateSavedInstanceStateRestore()
        appears("On the club's shelf")
        page.onNode(star).assertIsOn()
        called("Cancel").press()
        until { has(hasText("Keep editing")) }
        dialog("Keep editing").press()
        goes("Keep editing")
        page.onNode(star).press()
        called("Cancel").press()
        closed()
        assertTrue(sent().isEmpty())
    }

    @Test fun `left while it's being saved it goes on`() {
        show()
        open("Emma")
        page.onNode(star).press()
        val answer = CompletableDeferred<Unit>()
        service.before = {
            if (it.startsWith("setFavorite")) {
                answer.await()
                throw BackendError(500, "XX000", "no")
            }
        }
        button("Save").press()
        until { sent().isNotEmpty() }
        called("Cancel").press()
        closed()
        answer.complete(Unit)
        until { notes.now.value?.text == "Couldn't save that. Try again." }
    }

    @Test @Config(qualifiers = "w320dp-h640dp-xhdpi", fontScale = 2f) fun `with large text on a small phone all of it is there`() {
        show()
        open("Ulysses")
        choose("Month, Ulysses", "Just the year", "March")
        page.onNode(star).press()
        page.everyTargetIsBigEnough()
        button("Save").press()
        closed()
        assertEquals(2, sent().size)
    }

    private companion object {
        const val GONE = "That book isn't on the club's shelf anymore."
    }
}
