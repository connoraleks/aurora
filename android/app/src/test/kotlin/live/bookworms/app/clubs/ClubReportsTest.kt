package live.bookworms.app.clubs

import androidx.compose.ui.semantics.SemanticsActions
import androidx.compose.ui.test.hasText
import androidx.compose.ui.test.performSemanticsAction
import kotlinx.coroutines.CompletableDeferred
import live.bookworms.app.data.BackendError
import live.bookworms.app.data.ClubCareBackend
import live.bookworms.app.data.ClubReport
import live.bookworms.app.data.FakeBackend
import live.bookworms.app.data.ME
import live.bookworms.app.data.ReportStatus
import live.bookworms.app.data.Reported
import live.bookworms.app.design.everyTargetIsBigEnough
import live.bookworms.rules.ClubRole
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test
import org.robolectric.annotation.Config

/** Four that wait and two that don't. */
internal fun FakeBackend.withReports() = apply {
    clubReports = mapOf("tide" to listOf(
        ClubReport("r-1", ClubReport.COMMENT, "Unmarked spoilers", "Gives away who drowns.", ReportStatus.Open, "2026-12-30T10:00:00+00:00", "Ana Reyes", Reported("c-1", "Leo Park", "It's the sister who drowns.", clubBookId = "cb-salt")),
        ClubReport("r-2", ClubReport.MESSAGE, "Harassment or bullying", null, ReportStatus.Open, "2026-12-29T10:00:00+00:00", null, Reported("m-1", "Tom Okafor", "Nobody asked you.")),
        ClubReport("r-3", "meeting", "Sharing book files or piracy", null, ReportStatus.Open, "2026-12-28T10:00:00+00:00", "Leo Park"),
        ClubReport("r-4", ClubReport.COMMENT, "Unmarked spoilers", null, ReportStatus.Open, "2026-12-27T10:00:00+00:00", "Leo Park"),
        ClubReport("r-5", ClubReport.COMMENT, "Something else", null, ReportStatus.Handled, "2026-12-20T10:00:00+00:00", "Leo Park", Reported("c-2", "Former member", "Buy my book.", hidden = true, clubBookId = "cb-Emma")),
        ClubReport("r-6", ClubReport.COMMENT, "Something else", null, ReportStatus.Dismissed, "2026-12-19T10:00:00+00:00", "Leo Park", Reported("c-3", "Ana Reyes", "I didn't like it.", gone = true, clubBookId = "cb-salt")),
    ))
}

/** What a club's members reported, and what who runs it does about it. */
class ClubReportsTest : OnClubs() {
    private lateinit var reports: ClubReports

    init {
        service.withReports()
    }

    private fun show(until: String = "Ana Reyes reported") {
        later { yourClubs.load() }
        reports = ClubReports(service, ClubModel(service, yourClubs, copies, ME, "tide"), "tide", notes)
        onClubs { ClubReportsPage(reports, clubDoors) { opened += "back" } }
        appears(until)
    }

    private fun youAre(role: ClubRole) {
        service.clubPages = service.clubPages.mapValues { (_, club) -> club.copy(role = role) }
    }

    private fun press(says: String) = called(says).performSemanticsAction(SemanticsActions.OnClick)
    private fun status(id: String) = service.clubReports.getValue("tide").first { it.id == id }.status
    private fun changes() = service.asked.filter { it.startsWith("closeReport") || it.startsWith("hide") }

    @Test fun `each says who reported what, why, and the words themselves`() {
        show()
        for (words in listOf(
            "Reports", "Reports about messages, comments and meetings in this club. Hiding a message or comment keeps it from everyone but admins.",
            "Ana Reyes reported a comment · Dec 30", "Someone reported a message · Dec 29", "Leo Park reported a meeting · Dec 28", "“Gives away who drowns.”", "Unmarked spoilers", "Harassment or bullying",
            "It's the sister who drowns.", "Nobody asked you.", "Former member · hidden", "Ana Reyes · deleted since", "Open", "Handled", "Dismissed", "The comment is past where you've read, or was deleted.",
        )) assertTrue(words, has(says(words)))
        assertFalse("a meeting has no words that could be missing", page.onAllNodes(says("The comment is past")).fetchSemanticsNodes().size > 1)
        page.everyTargetIsBigEnough()
    }

    @Test fun `what can be hidden offers that, and what's settled offers nothing`() {
        show()
        for (one in listOf("Hide the comment by Leo Park", "Hide the message by Tom Okafor", "Mark Leo Park's report of a meeting as handled", "Mark Leo Park's report of a comment as handled")) called(one).assertExists()
        assertEquals(4, page.onAllNodes(hasText("Dismiss")).fetchSemanticsNodes().size)
        assertEquals("hiding handles it", 2, page.onAllNodes(hasText("Mark handled")).fetchSemanticsNodes().size)
    }

    @Test fun `a comment leads to where it was said, settled or not`() {
        show()
        assertEquals("not a message's, a meeting's, or one that isn't given out", 3, page.onAllNodes(hasText("Open discussion")).fetchSemanticsNodes().size)
        press("Open the discussion with the comment by Leo Park")
        press("Open the discussion with the comment by Former member")
        assertEquals(listOf("talk of tide about cb-salt", "talk of tide about cb-Emma"), opened)
    }

    @Test fun `a meeting leads to where it is`() {
        service.clubReports = service.clubReports.mapValues { (_, all) -> all.map { if (it.kind == "meeting") it.copy(meetingId = "m-1") else it } }
        show()
        press("Open the meeting Leo Park reported")
        assertEquals(listOf("meeting m-1 of tide"), opened)
    }

    @Test fun `hiding hides first, then the report is handled`() {
        show()
        press("Hide the comment by Leo Park")
        until { status("r-1") == ReportStatus.Handled }
        assertEquals(listOf("hideComment c-1", "closeReport tide r-1 Handled"), changes())
        appears("Leo Park · hidden")
        goes("Hide the comment by Leo Park")
        press("Hide the message by Tom Okafor")
        until { status("r-2") == ReportStatus.Handled }
        assertEquals(listOf("hideMessage m-1", "closeReport tide r-2 Handled"), changes().drop(2))
    }

    @Test fun `handled and dismissed without hiding anything`() {
        show()
        press("Mark Leo Park's report of a meeting as handled")
        until { status("r-3") == ReportStatus.Handled }
        press("Dismiss Ana Reyes' report of a comment")
        until { status("r-1") == ReportStatus.Dismissed }
        press("Dismiss the report of a message")
        until { status("r-2") == ReportStatus.Dismissed }
        assertEquals(listOf("closeReport tide r-3 Handled", "closeReport tide r-1 Dismissed", "closeReport tide r-2 Dismissed"), changes())
    }

    @Test fun `what couldn't be hidden stays open, and says so`() {
        show()
        service.before = { if (it.startsWith("hideComment")) throw BackendError(500, "XX000", "no") }
        press("Hide the comment by Leo Park")
        appears("Couldn't save.")
        assertEquals(listOf("hideComment c-1"), changes())
        assertEquals(ReportStatus.Open, status("r-1"))
        dialog("OK").performSemanticsAction(SemanticsActions.OnClick)
        called("Hide the comment by Leo Park").assertExists()
    }

    @Test fun `hidden, but the report couldn't be closed`() {
        show()
        service.before = { if (it.startsWith("closeReport")) throw lost }
        press("Hide the comment by Leo Park")
        appears("You're offline.")
        dialog("OK").performSemanticsAction(SemanticsActions.OnClick)
        service.before = {}
        appears("Leo Park · hidden")
        press("Mark Ana Reyes' report of a comment as handled")
        until { status("r-1") == ReportStatus.Handled }
        assertEquals("it isn't hidden twice", 1, changes().count { it.startsWith("hide") })
    }

    @Test fun `an answer that got lost isn't a failure`() {
        show()
        service.after = { if (it.startsWith("hideComment") || it.startsWith("closeReport")) throw BackendError(504, "timeout", "") }
        press("Hide the comment by Leo Park")
        until { status("r-1") == ReportStatus.Handled }
        goes("Saving")
        assertFalse(has(says("Couldn't save")))
        assertEquals(1, changes().count { it.startsWith("hide") })
        press("Dismiss Leo Park's report of a meeting")
        until { status("r-3") == ReportStatus.Dismissed }
        goes("Saving")
        assertFalse(has(says("Couldn't save")))
    }

    @Test fun `a tap is answered on its report alone, and once`() {
        show()
        val hold = CompletableDeferred<Unit>()
        service.before = { if (it == "closeReport tide r-3 Dismissed") hold.await() }
        val dismiss = called("Dismiss Leo Park's report of a meeting").fetchSemanticsNode().config[SemanticsActions.OnClick].action!!
        page.runOnUiThread {
            dismiss()
            dismiss()
        }
        appears("Saving Leo Park's report of a meeting")
        press("Dismiss Ana Reyes' report of a comment")
        until { status("r-1") == ReportStatus.Dismissed }
        assertEquals(ReportStatus.Open, status("r-3"))
        hold.complete(Unit)
        until { status("r-3") == ReportStatus.Dismissed }
        goes("Saving")
        assertEquals(1, changes().count { "r-3" in it })
    }

    @Test fun `somebody else handled it meanwhile`() {
        show()
        service.before = { if (it.startsWith("hideComment")) throw BackendError(403, ClubCareBackend.NOT_YOURS, "") }
        service.clubReports = service.clubReports.mapValues { (_, all) -> all.map { if (it.id == "r-1") it.copy(status = ReportStatus.Handled, what = null) else it } }
        press("Hide the comment by Leo Park")
        goes("Hide the comment by Leo Park")
        assertFalse(has(says("Couldn't save")))
    }

    @Test fun `nothing reported`() {
        service.clubReports = emptyMap()
        show("Nothing reported")
        appears("When a member reports something here, it shows up for admins.")
    }

    @Test fun `what couldn't be loaded isn't nothing`() {
        service.before = { if (it.startsWith("clubReports")) throw BackendError(500, "XX000", "no") }
        show("Couldn't load what was reported.")
        assertFalse(has(says("Nothing reported")))
        service.before = {}
        button("Try again").performSemanticsAction(SemanticsActions.OnClick)
        appears("Ana Reyes reported a comment")
    }

    @Test fun `what was there stays, with how old it is`() {
        show()
        service.before = { throw lost }
        later { reports.load() }
        appears("These may be out of date. You're not connected.")
        assertTrue(has(says("Ana Reyes reported a comment")))
    }

    @Test fun `who doesn't run the club anymore sees none of it`() {
        show()
        youAre(ClubRole.Member)
        later { reports.load() }
        appears("Only the owner and admins can see what was reported.")
        assertFalse(has(says("Ana Reyes reported")))
        assertFalse(has(says("Nothing reported")))
    }

    @Test fun `a member is told so, and nothing is asked`() {
        youAre(ClubRole.Member)
        show("Only the owner and admins can see what was reported.")
        assertFalse(service.asked.any { it.startsWith("clubReports") })
    }

    @Test @Config(fontScale = 2f) fun `it all fits with large text`() {
        show()
        page.everyTargetIsBigEnough()
        assertTrue(has(says("It's the sister who drowns.")))
    }
}
