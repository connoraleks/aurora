package live.bookworms.app.clubs

import androidx.compose.ui.semantics.SemanticsActions
import androidx.compose.ui.semantics.SemanticsProperties
import androidx.compose.ui.test.SemanticsMatcher
import androidx.compose.ui.test.assert
import androidx.compose.ui.test.assertIsDisplayed
import androidx.compose.ui.test.assertIsEnabled
import androidx.compose.ui.test.assertIsNotDisplayed
import androidx.compose.ui.test.assertIsNotEnabled
import androidx.compose.ui.test.assertIsOff
import androidx.compose.ui.test.assertIsOn
import androidx.compose.ui.test.hasClickAction
import androidx.compose.ui.test.hasContentDescription
import androidx.compose.ui.test.hasSetTextAction
import androidx.compose.ui.test.hasText
import androidx.compose.ui.test.isToggleable
import androidx.compose.ui.test.onAllNodesWithText
import androidx.compose.ui.test.onLast
import androidx.compose.ui.test.performClick
import androidx.compose.ui.test.performSemanticsAction
import androidx.compose.ui.test.performTextReplacement
import kotlinx.coroutines.CompletableDeferred
import live.bookworms.app.data.BackendError
import live.bookworms.app.data.ClubCareBackend
import live.bookworms.app.data.ClubMember
import live.bookworms.app.data.ME
import live.bookworms.app.design.everyTargetIsBigEnough
import live.bookworms.rules.ClubRole
import live.bookworms.rules.Keepsake
import live.bookworms.rules.Person
import live.bookworms.rules.RoomLook
import live.bookworms.rules.ShelfStyle
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test
import org.robolectric.annotation.Config

/** A club's settings, for its owner, an admin and a member. */
class ClubSettingsTest : OnClubs() {
    private val notYours = BackendError(403, ClubCareBackend.NOT_YOURS, "")
    private lateinit var care: ClubCare

    private fun show(club: String = "tide", atSwitches: Boolean = false) {
        later { yourClubs.load() }
        care = ClubCare(service, yourClubs, ClubModel(service, yourClubs, copies, ME, club), club, ME, notes)
        onClubs { ClubSettingsPage(care, ME, clubDoors, atSwitches) { opened += "back" } }
        appears("Members ·")
    }

    private fun youAre(role: ClubRole) {
        service.clubs = service.clubs.map { if (it.id == "tide") it.copy(role = role) else it }
        service.clubPages = service.clubPages.mapValues { (_, club) -> club.copy(role = role, members = club.members.map { if (it.userId == ME) it.copy(role = role) else it }) }
    }

    private val name get() = page.onNode(hasSetTextAction() and hasText("Club name"))
    private val about get() = page.onNode(hasSetTextAction() and hasText("Description (optional)"))
    private val save get() = page.onNode(hasClickAction() and (hasText("Save") or hasContentDescription("Save")))
    private val chat get() = page.onNode(isToggleable() and hasText("Club chat"))
    private fun press(words: String) = page.onNode(hasClickAction() and hasText(words)).performSemanticsAction(SemanticsActions.OnClick)
    private fun manage(who: String) = called("Manage $who").performSemanticsAction(SemanticsActions.OnClick)
    /** In what lies over the page, which has the page's own words under it. */
    private fun answer(words: String) = page.onAllNodes(hasText(words) and hasClickAction()).onLast().performClick()
    private fun changes() = service.asked.filter { one -> listOf("describe", "setClub", "handOver", "takeOut", "deleteClub", "reportClub").any(one::startsWith) }
    private val dangers = listOf("Leave", "Delete")

    // Who sees what

    @Test fun `its owner has everything`() {
        show()
        for (words in listOf(
            "Club settings", "Name and description", "Club chat", "Members · 4", "Sam Rivers (you)", "@ana_reads", "Former member", "Owner", "Admin", "Only you can make admins.", "Hand over the club",
            "The new owner can do everything you can. You stay on as an admin.", "Delete Tidewater…", "As the owner you can't leave; hand the club to someone else first. Or delete it for everyone.",
        )) assertTrue(words, has(says(words)))
        for (words in listOf("Report club", "Leave Tidewater…")) assertFalse(words, has(says(words)))
        for (who in listOf("Ana Reyes", "Leo Park", "Former member")) called("Manage $who").assertExists()
        called("Manage Sam Rivers").assertDoesNotExist()
        page.everyTargetIsBigEnough()
    }

    @Test fun `an admin takes members out, and can leave`() {
        youAre(ClubRole.Admin)
        show()
        assertTrue(has(says("The owner makes admins.")))
        assertTrue(has(says("Name and description")))
        assertFalse(has(says("Hand over the club")))
        called("Manage Ana Reyes").assertDoesNotExist()
        manage("Leo Park")
        appears("Remove from club")
        assertFalse(has(hasText("Make admin")))
        assertTrue(has(hasText("Leave Tidewater…")))
    }

    @Test fun `a member can only report it or leave`() {
        show("quiet")
        for (words in listOf("Name and description", "Club chat", "Hand over the club", "Delete Quiet Pages…")) assertFalse(words, has(says(words)))
        assertFalse(has(hasContentDescription("Manage", substring = true)))
        assertTrue(has(hasText("Report club")))
        assertTrue(has(says("You can join again with a new invite. Your comments stay in the discussion.")))
        page.everyTargetIsBigEnough()
    }

    @Test fun `a club of one has nobody to hand it to`() {
        service.clubPages = service.clubPages.mapValues { (_, club) -> club.copy(members = club.members.take(1)) }
        show()
        assertFalse(has(says("Hand over the club")))
        assertTrue(has(hasText("Delete Tidewater…")))
    }

    @Test fun `who runs it finds what members reported`() {
        service.withReports()
        show()
        assertTrue(has(says("What members reported in this club's chat, discussions and meetings.")))
        appears("4 open")
        press("Reports")
        assertEquals(listOf("reports of tide"), opened)
    }

    @Test fun `with nothing reported the way there has no number, and a member has none`() {
        show()
        assertTrue(has(hasText("Reports")))
        assertFalse(has(hasText("0 open")))
        youAre(ClubRole.Member)
        later { care.load() }
        goes("What members reported")
    }

    // Its name

    @Test fun `saving is there once something changed, and says when it's done`() {
        show()
        name.assert(hasText("Tidewater"))
        about.assert(hasText("Sea stories, once a month."))
        save.assertIsNotEnabled()
        name.performTextReplacement("Tidewater ")
        save.assertIsNotEnabled()
        name.performTextReplacement("High Tide")
        save.assertIsEnabled().performSemanticsAction(SemanticsActions.OnClick)
        appears("Saved.")
        assertEquals(listOf("describeClub tide High Tide, Sea stories, once a month."), changes())
        save.assertIsNotEnabled()
        appears("Delete High Tide…")
        about.performTextReplacement("Ships")
        goes("Saved.")
    }

    @Test fun `what's wrong with it is said, and stays typed`() {
        show()
        name.performTextReplacement("  ")
        save.performSemanticsAction(SemanticsActions.OnClick)
        appears("Give your club a name.")
        name.performTextReplacement("High Tide")
        goes("Give your club a name.")
        service.before = { if (it.startsWith("describeClub")) throw lost }
        save.performSemanticsAction(SemanticsActions.OnClick)
        appears("You're offline. Check your connection and try again.")
        name.assert(hasText("High Tide"))
    }

    @Test fun `leaving with something typed asks first`() {
        show()
        called("Back").performClick()
        assertEquals(listOf("back"), opened)
        opened.clear()
        name.performTextReplacement("High Tide")
        called("Back").performClick()
        appears("Save your changes?")
        dialog("Keep editing").performClick()
        assertTrue(opened.isEmpty())
        page.runOnUiThread { page.activity.onBackPressedDispatcher.onBackPressed() }
        appears("Save your changes?")
        dialog("Save").performClick()
        until { opened == listOf("back") }
        assertEquals("High Tide", service.clubPages.getValue("tide").name)
    }

    @Test fun `what can't be saved keeps you there, and Discard doesn't`() {
        show()
        name.performTextReplacement(" ")
        called("Back").performClick()
        dialog("Save").performClick()
        appears("Give your club a name.")
        assertTrue(opened.isEmpty())
        called("Back").performClick()
        dialog("Discard").performClick()
        until { opened == listOf("back") }
        assertTrue(changes().isEmpty())
    }

    @Test fun `what's typed is there after the phone turned, and isn't lost to a newer name`() {
        show()
        name.performTextReplacement("High Tide")
        turn.emulateSavedInstanceStateRestore()
        name.assert(hasText("High Tide"))
        service.clubPages = service.clubPages.mapValues { (_, club) -> club.copy(name = "Low Tide", description = "Mud.") }
        later { care.load() }
        appears("Delete Low Tide…")
        name.assert(hasText("High Tide"))
        about.assert(hasText("Mud."))
    }

    @Test fun `when you're made a member what you typed can't be saved, and what you can't do goes`() {
        show()
        name.performTextReplacement("High Tide")
        youAre(ClubRole.Member)
        service.before = { if (it.startsWith("describeClub")) throw notYours }
        save.performSemanticsAction(SemanticsActions.OnClick)
        appears("Only the owner and admins can change the club.")
        goes("Name and description")
        answer("OK")
        called("Back").performClick()
        assertEquals("nothing is left to ask about", listOf("back"), opened)
    }

    // How it looks

    @Test fun `its room opens in its own sheet, and its look in another`() {
        service.clubPages += "tide" to service.clubPages.getValue("tide").copy(room = RoomLook(ShelfStyle.Oak, listOf(Keepsake.Plant)))
        show()
        assertTrue(has(says("Oak, 1 keepsake")))
        press("Club room")
        assertEquals(listOf("decorate tide"), opened)
        press("Club look")
        appears("Club motto")
        called("Cancel").performSemanticsAction(SemanticsActions.OnClick)
        goes("Club motto")
    }

    @Test fun `a room without keepsakes says so`() {
        service.clubPages += "tide" to service.clubPages.getValue("tide").copy(room = RoomLook(keepsakes = emptyList()))
        show()
        assertTrue(has(says("Glass, no keepsakes")))
    }

    @Test fun `a member has no say in how it looks`() {
        youAre(ClubRole.Member)
        show()
        for (words in listOf("Club room", "Club look", "Hand out superlatives")) assertFalse(words, has(says(words)))
    }

    // Its superlatives

    private val titles get() = page.onNode(isToggleable() and hasText("Hand out superlatives"))

    @Test fun `superlatives are off until they're switched on`() {
        show()
        assertTrue(has(says("A few friendly titles for the club's last 90 days, on the club's page for members: Conversation starter, Meeting regular, Sees books through, Page turner, Tastemaker. Only firsts are named, two members can share a title, and there is never one for reading or talking least. Reading titles only count members who share their reading with the club.")))
        assertFalse(has(says("Titles start once")))
        titles.assertIsOff().performSemanticsAction(SemanticsActions.OnClick)
        until { service.superlatives["tide"]?.on == true }
        titles.assertIsOn()
        chat.assertIsOn()
        service.before = { if (it.startsWith("setClubSwitch")) throw notYours }
        titles.performSemanticsAction(SemanticsActions.OnClick)
        appears("Only the owner and admins can switch superlatives on or off.")
    }

    // Who may share what it votes on

    @Test fun `every member may share once that's switched on`() {
        show()
        val shares = page.onNode(isToggleable() and hasText("Let every member share"))
        assertTrue(has(says("The owner and admins can share what the club is voting on, or what's up next, with a picture and a link. Anyone with the link can join. Switched on, every member can share it too. Switched off, links that members shared stop working.")))
        shares.assertIsOff().performSemanticsAction(SemanticsActions.OnClick)
        until { service.membersShare == setOf("tide") }
        shares.assertIsOn()
        service.before = { if (it.startsWith("setClubSwitch")) throw notYours }
        shares.performSemanticsAction(SemanticsActions.OnClick)
        appears("Couldn't save.")
        assertTrue(has(says("Only the owner and admins can change this.")))
        shares.assertIsOn()
    }

    @Test fun `a club of two hears when they start`() {
        service.clubPages += "tide" to service.clubPages.getValue("tide").let { it.copy(members = it.members.take(2)) }
        show()
        assertTrue(has(says("Titles start once the club has 3 members.")))
    }

    @Test fun `switches that are still being asked keep their place`() {
        val gate = CompletableDeferred<Unit>()
        service.before = { if (it.startsWith("clubSwitches")) gate.await() }
        show()
        val place = { page.onNode(hasText("Members · 4")).fetchSemanticsNode().positionInRoot }
        assertTrue(has(says("Hand out superlatives")))
        val before = place()
        gate.complete(Unit)
        until { has(isToggleable() and hasText("Hand out superlatives")) }
        assertEquals(before, place())
    }

    @Test @Config(qualifiers = "w360dp-h640dp-xhdpi") fun `from its titles it opens at the superlatives`() {
        show(atSwitches = true)
        until { has(isToggleable() and hasText("Hand out superlatives")) }
        titles.assertIsDisplayed()
    }

    @Test @Config(qualifiers = "w360dp-h640dp-xhdpi") fun `and from anywhere else at the top`() {
        show()
        until { has(isToggleable() and hasText("Hand out superlatives")) }
        titles.assertIsNotDisplayed()
        page.onNode(hasText("Club settings")).assertIsDisplayed()
    }

    // Its chat

    @Test fun `the chat's switch`() {
        show()
        chat.assertIsOn().performSemanticsAction(SemanticsActions.OnClick)
        until { service.quietClubs == setOf("tide") }
        chat.assertIsOff()
        service.before = { if (it.startsWith("setClubSwitch")) throw lost }
        chat.performSemanticsAction(SemanticsActions.OnClick)
        appears("You're offline.")
        chat.assertIsOff()
    }

    @Test fun `while it's asked about, its card keeps its place, so nothing moves under your finger`() {
        val answer = CompletableDeferred<Unit>()
        service.before = { if (it.startsWith("clubSwitches")) answer.await() }
        show()
        fun height() = page.onNode(hasText("Members · 4")).fetchSemanticsNode().positionInRoot.y
        val before = height()
        assertTrue(has(says("Club chat")))
        assertFalse("it says neither on nor off yet", has(isToggleable()))
        answer.complete(Unit)
        until { has(isToggleable()) }
        assertEquals(before, height(), 1f)
    }

    @Test fun `without an answer about them there are no switches, and a way to ask again`() {
        service.before = { if (it.startsWith("clubSwitches")) throw lost }
        show()
        appears("You're not connected. Connect to see the club's switches.")
        assertFalse(has(isToggleable()))
        service.before = {}
        press("Try again")
        until { has(isToggleable()) }
    }

    // Its members

    @Test fun `making an admin`() {
        show()
        manage("Leo Park")
        pick("Make admin")
        until { "setClubRole tide leo Admin" in service.asked }
        until { page.onAllNodesWithText("Admin").fetchSemanticsNodes().size == 2 }
        manage("Leo Park")
        pick("Make member")
        until { page.onAllNodesWithText("Admin").fetchSemanticsNodes().size == 1 }
    }

    @Test fun `somebody is taken out once you said yes`() {
        show()
        manage("Leo Park")
        pick("Remove from club")
        appears("Remove Leo Park from the club?")
        appears("They'll need a new invite to come back.")
        dialog("Cancel").performClick()
        assertTrue(changes().isEmpty())
        val gate = CompletableDeferred<Unit>()
        service.before = { if (it.startsWith("takeOutOfClub")) gate.await() }
        manage("Leo Park")
        pick("Remove from club")
        dialog("Remove").performClick()
        until { !has(hasContentDescription("Manage Leo Park") and hasClickAction()) }
        appears("Saving Leo Park")
        gate.complete(Unit)
        appears("Members · 3")
        assertFalse(has(says("Leo Park")))
    }

    @Test fun `why somebody couldn't be taken out`() {
        show()
        service.before = { if (it.startsWith("takeOutOfClub")) throw notYours }
        manage("Leo Park")
        pick("Remove from club")
        dialog("Remove").performClick()
        appears("You can't remove them.")
        called("Manage Leo Park").assertExists()
    }

    @Test fun `handing it over`() {
        show()
        press("Make someone else the owner")
        assertFalse("nobody who isn't there", has(hasText("Former member") and hasClickAction()))
        page.onNode(hasText("Ana Reyes") and hasClickAction()).performClick()
        appears("Make Ana Reyes the owner?")
        appears("You'll be an admin.")
        dialog("Make owner").performClick()
        appears("Leave Tidewater…")
        assertFalse(has(says("Hand over the club")))
        assertEquals(listOf("handOverClub tide ana"), changes())
    }

    // Out of it

    @Test fun `leaving asks first`() {
        show("quiet")
        press("Leave Quiet Pages…")
        appears("Leave Quiet Pages?")
        appears("You'll need a new invite to come back.")
        dialog("Cancel").performClick()
        assertTrue(changes().isEmpty())
        press("Leave Quiet Pages…")
        dialog("Leave the club").performClick()
        until { yourClubs.lists.value!!.clubs.map { it.id } == listOf("tide") }
        assertEquals(listOf("takeOutOfClub quiet $ME"), changes())
    }

    @Test fun `why you couldn't leave`() {
        show("quiet")
        service.before = { if (it.startsWith("takeOutOfClub")) throw lost }
        press("Leave Quiet Pages…")
        dialog("Leave the club").performClick()
        appears("You're offline.")
        answer("OK")
        assertTrue(has(hasText("Leave Quiet Pages…")))
    }

    private val typed get() = page.onNode(hasSetTextAction() and hasText("Type the club's name to confirm"))
    private val delete get() = page.onNode(hasClickAction() and hasText("Delete the club"))

    @Test fun `deleting it takes the club's name`() {
        show()
        press("Delete Tidewater…")
        appears("Delete Tidewater for everyone?")
        appears("Its discussion, meetings, votes, polls and invites are erased. Members keep their own books and progress.")
        delete.performSemanticsAction(SemanticsActions.OnClick)
        appears("Type the club's name exactly to delete it.")
        typed.performTextReplacement("tidewater")
        goes("Type the club's name exactly to delete it.")
        delete.performSemanticsAction(SemanticsActions.OnClick)
        appears("Type the club's name exactly to delete it.")
        assertTrue(changes().isEmpty())
        typed.performTextReplacement(" Tidewater ")
        page.everyTargetIsBigEnough()
        delete.performSemanticsAction(SemanticsActions.OnClick)
        until { yourClubs.lists.value!!.clubs.map { it.id } == listOf("quiet") }
        assertEquals(listOf("deleteClub tide"), changes())
    }

    @Test fun `an apostrophe this keyboard doesn't have is no reason not to`() {
        service.clubPages = service.clubPages.mapValues { (_, club) -> club.copy(name = "Sam’s  “Sea” Club") }
        show()
        press("Delete Sam’s  “Sea” Club…")
        typed.performTextReplacement("Sam's \"Sea\" Club")
        delete.performSemanticsAction(SemanticsActions.OnClick)
        until { changes() == listOf("deleteClub tide") }
    }

    @Test fun `it isn't deleted without a connection, and what's typed survives a turn`() {
        show()
        press("Delete Tidewater…")
        typed.performTextReplacement("Tidewater")
        turn.emulateSavedInstanceStateRestore()
        appears("Delete Tidewater for everyone?")
        typed.assert(hasText("Tidewater"))
        service.before = { if (it.startsWith("deleteClub")) throw lost }
        delete.performSemanticsAction(SemanticsActions.OnClick)
        appears("You're offline. Check your connection and try again.")
        delete.assertIsEnabled()
    }

    @Test fun `one that fails after the sheet was closed is told`() {
        show()
        press("Delete Tidewater…")
        typed.performTextReplacement("Tidewater")
        val held = CompletableDeferred<Unit>()
        service.before = { if (it.startsWith("deleteClub")) { held.await(); throw lost } }
        delete.performSemanticsAction(SemanticsActions.OnClick)
        until { changes().size == 1 }
        called("Cancel").performClick()
        if (has(hasText("Discard"))) answer("Discard")
        goes("Delete Tidewater for everyone?")
        held.complete(Unit)
        until { notes.now.value?.text == "You're offline. Check your connection and try again." }
    }

    // The rest

    @Test fun `reporting it`() {
        show("quiet")
        press("Report club")
        appears("What's wrong?")
        page.onNode(hasText("Spam") and SemanticsMatcher.keyIsDefined(SemanticsProperties.Selected)).performClick()
        press("Send report")
        appears("Reported. Thanks.")
        assertEquals(1, changes().size)
    }

    @Test fun `one that couldn't be loaded says so`() {
        service.before = { if (it.startsWith("club ")) throw lost }
        val care = ClubCare(service, yourClubs, ClubModel(service, yourClubs, copies, ME, "tide"), "tide", ME, notes)
        onClubs { ClubSettingsPage(care, ME, clubDoors) {} }
        appears("You're not connected. Connect to see this club.")
        service.before = {}
        press("Try again")
        appears("Members · 4")
    }

    @Test @Config(fontScale = 2f) fun `a hundred members and a long name at large text`() {
        val long = "Maximiliana Featherstonehaugh-Cholmondeley of the Upper Reading Room"
        service.clubPages = service.clubPages.mapValues { (_, club) -> club.copy(members = club.members + (1..96).map { ClubMember("m$it", ClubRole.Member, "2026-12-20T10:00:00+00:00", Person("m$it", "m_$it", if (it == 1) long else "Reader $it")) }) }
        show()
        assertTrue(has(says("Members · 100")))
        called("Manage $long").assertExists()
        called("Manage Reader 96").assertExists()
        page.everyTargetIsBigEnough()
    }
}
