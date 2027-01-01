package live.bookworms.app.data

import java.time.Instant
import kotlinx.coroutines.flow.first
import kotlinx.coroutines.runBlocking
import kotlinx.coroutines.withTimeout
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.jsonObject
import live.bookworms.app.auth.TestKeys
import live.bookworms.app.data.ClubCareBackend.Companion.notEarned
import live.bookworms.rules.Bookplate
import live.bookworms.rules.ClubLook
import live.bookworms.rules.ClubRole
import live.bookworms.rules.InviteState
import live.bookworms.rules.Keepsake
import live.bookworms.rules.Person
import live.bookworms.rules.PlateFrame
import live.bookworms.rules.PlateInk
import live.bookworms.rules.PlateMotif
import live.bookworms.rules.Reads
import live.bookworms.rules.ReportReason
import live.bookworms.rules.RoomLook
import live.bookworms.rules.ShelfStyle
import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Assert.fail
import org.junit.Rule
import org.junit.Test
import org.junit.rules.TemporaryFolder
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner

/** What the app asks and changes to look after a club, compared with what the iPhone app sends. */
@RunWith(RobolectricTestRunner::class)
class SupabaseClubCareTest {
    @get:Rule val folder = TemporaryFolder()

    private val service = PretendService()

    private suspend fun signedIn(): SupabaseBackend {
        service.answer("token?grant_type=password", PretendService.session())
        val backend = SupabaseBackend(
            url = "https://made-up.supabase.co", key = "sb_publishable_made_up", folder = folder.root, keys = TestKeys(),
            engine = service.engine, open = {}, languages = { "en-US" }, followsTheApp = false,
        )
        backend.signIn("sam@example.com", "password1")
        withTimeout(5_000) { backend.session.first { it is Session.SignedIn } }
        return backend
    }

    private suspend fun failure(work: suspend () -> Unit): BackendError {
        try {
            work()
        } catch (e: BackendError) {
            return e
        }
        fail("It should have failed")
        error("")
    }

    private fun one(part: String) = service.asked(part).single()
    private fun json(text: String) = Json.parseToJsonElement(text)
    private fun PretendService.Asked.columns() = param("select")?.replace(" ", "")
    private fun String.bare() = replace(" ", "")

    @Test fun `who can be asked in, friends or by name`() = runBlocking {
        val backend = signedIn()
        fun row(id: String, state: String, friend: Boolean) = """{"id":"$id","username":"${id}_reads","display_name":"$id","avatar_url":null,"is_friend":$friend,"state":"$state"}"""
        service.answer("rpc/club_invite_options", listOf(row("ana", "can_invite", true), row("leo", "invited", false), row("mo", "on_holiday", false)).toString())
        fun who(id: String, state: InviteState, friend: Boolean = false) = InviteOption(Person(id, "${id}_reads", id), friend, state)
        assertEquals(listOf(who("ana", InviteState.CanInvite, true), who("leo", InviteState.Invited), who("mo", InviteState.Unavailable)), backend.inviteOptions("c1", "an"))
        backend.inviteOptions("c1")
        assertEquals(listOf("""{"p_club":"c1","p_query":"an"}""", """{"p_club":"c1","p_query":null}""").map(::json), service.asked("rpc/club_invite_options").map { json(it.body) })
    }

    @Test fun `asks somebody in, and takes it back`() = runBlocking {
        val backend = signedIn()
        service.answer("rpc/club_pending_invites", """[{"id":"i1","invitee_id":"ana","username":"ana_reads","display_name":"Ana","avatar_url":null,"inviter_name":"Sam","created_at":"2026-12-30T10:00:00+00:00"}]""")
        service.answer("rpc/invite_to_club", "\"i2\"")
        service.answer("rpc/cancel_club_invite", "", 204)
        assertEquals(listOf(PendingInvite("i1", Person("ana", "ana_reads", "Ana"))), backend.pendingInvites("c1"))
        assertEquals("i2", backend.inviteToClub("c1", "ana"))
        backend.cancelInvite("i1")
        assertEquals(json("""{"p_club":"c1"}"""), json(one("rpc/club_pending_invites").body))
        assertEquals(json("""{"p_club":"c1","p_user":"ana"}"""), json(one("rpc/invite_to_club").body))
        assertEquals(json("""{"p_invite":"i1"}"""), json(one("rpc/cancel_club_invite").body))
    }

    @Test fun `its links, those that still work`() = runBlocking {
        val backend = signedIn()
        service.answer(
            "/rest/v1/club_invites",
            """[{"id":"l1","code":"N7J9Z83NQA","role":"admin","expires_at":"2027-01-07T10:00:00+00:00","max_uses":null,"use_count":2,"for_share":false},
                {"id":"l2","code":"AAAAABBBBB","role":"member","expires_at":"2027-01-08T10:00:00+00:00","max_uses":5,"use_count":0,"for_share":true}]""",
        )
        assertEquals(
            listOf(InviteLink("l1", "N7J9Z83NQA", ClubRole.Admin, "2027-01-07T10:00:00+00:00", null, 2, false), InviteLink("l2", "AAAAABBBBB", ClubRole.Member, "2027-01-08T10:00:00+00:00", 5, 0, true)),
            backend.inviteLinks("c1"),
        )
        val asked = one("/rest/v1/club_invites")
        assertEquals(Reads.CLUB_INVITE_COLUMNS.bare(), asked.columns())
        assertEquals(listOf("eq.c1", "is.null", "created_at.desc"), listOf(asked.param("club_id"), asked.param("revoked_at"), asked.param("order")?.substringBefore(".nulls")))
        val since = asked.param("expires_at")!!
        assertTrue(since, since.startsWith("gt.") && Instant.parse(since.removePrefix("gt.")).isAfter(Instant.now().minusSeconds(60)))
    }

    @Test fun `makes a link, and takes one back`() = runBlocking {
        val backend = signedIn()
        service.answer("POST /rest/v1/club_invites", "", 201)
        backend.makeInviteLink("c1", ClubRole.Admin, Instant.parse("2027-01-07T10:00:00Z"))
        assertEquals(json("""[{"club_id":"c1","role":"admin","expires_at":"2027-01-07T10:00:00Z"}]"""), json(one("POST /rest/v1/club_invites").body))
        service.answer("PATCH /rest/v1/club_invites", """[{"id":"l1"}]""")
        backend.revokeInviteLink("l1")
        val asked = one("PATCH /rest/v1/club_invites")
        assertEquals("eq.l1", asked.param("id"))
        assertEquals(setOf("revoked_at"), json(asked.body).jsonObject.keys)
        service.answer("PATCH /rest/v1/club_invites", "[]")
        assertEquals("no row is a no", ClubCareBackend.NOT_YOURS, failure { backend.revokeInviteLink("l1") }.code)
    }

    @Test fun `changes its name and what it says`() = runBlocking {
        val backend = signedIn()
        service.answer("PATCH /rest/v1/clubs", """[{"id":"c1"}]""")
        backend.describeClub("c1", " Night Owls ", "  ")
        val asked = one("PATCH /rest/v1/clubs")
        assertEquals("eq.c1", asked.param("id"))
        assertEquals(json("""{"name":"Night Owls","description":null}"""), json(asked.body))
        service.answer("PATCH /rest/v1/clubs", "[]")
        val no = failure { backend.describeClub("c1", "Night Owls", "Late") }
        assertEquals("no row is a no, and one the database gave", ClubCareBackend.NOT_YOURS to false, no.code to no.isUnsure)
    }

    @Test fun `its switches, each in its own column`() = runBlocking {
        val backend = signedIn()
        service.answer("/rest/v1/clubs", """[{"chat_on":true,"members_share":true,"superlatives":false}]""")
        assertEquals(setOf(ClubSwitch.Chat, ClubSwitch.Sharing), backend.clubSwitches("c1"))
        assertEquals("chat_on,members_share,superlatives", one("GET /rest/v1/clubs").columns())
        service.answer("PATCH /rest/v1/clubs", """[{"id":"c1"}]""")
        backend.setClubSwitch("c1", ClubSwitch.Chat, false)
        backend.setClubSwitch("c1", ClubSwitch.Sharing, true)
        backend.setClubSwitch("c1", ClubSwitch.Superlatives, true)
        assertEquals(listOf("""{"chat_on":false}""", """{"members_share":true}""", """{"superlatives":true}""").map(::json), service.asked("PATCH /rest/v1/clubs").map { json(it.body) })
        service.answer("PATCH /rest/v1/clubs", "[]")
        assertEquals(ClubCareBackend.NOT_YOURS, failure { backend.setClubSwitch("c1", ClubSwitch.Chat, true) }.code)
        service.answer("GET /rest/v1/clubs", "[]")
        assertEquals("a club that's gone has no switch", ClubCareBackend.NOT_YOURS, failure { backend.clubSwitches("c1") }.code)
    }

    @Test fun `its look and its room are saved apart`() = runBlocking {
        val backend = signedIn()
        service.answer("PATCH /rest/v1/clubs", """[{"id":"c1"}]""")
        val dressed = ClubLook(Bookplate(PlateFrame.Round, PlateInk.Oxblood, PlateMotif.Book, "TC"), "One more chapter", "#33415c")
        backend.saveClubLook("c1", dressed, ClubLook())
        backend.saveClubLook("c1", ClubLook(), dressed)
        backend.saveClubRoom("c1", RoomLook(ShelfStyle.Oak, listOf(Keepsake.Cat)), RoomLook())
        backend.saveClubRoom("c1", RoomLook(ShelfStyle.White, emptyList()), RoomLook())
        val sent = service.asked("PATCH /rest/v1/clubs")
        assertEquals(
            listOf(
                """{"emblem":{"frame":"round","ink":"oxblood","motif":"book","initials":"TC"},"motto":"One more chapter","color":"#33415c"}""", """{"emblem":null,"motto":null,"color":null}""",
                """{"room_shelf":"oak","room_keepsakes":["cat"]}""", """{"room_shelf":"white","room_keepsakes":[]}""",
            ).map(::json), sent.map { json(it.body) },
        )
        assertEquals(setOf("eq.c1"), sent.map { it.param("id") }.toSet())
        service.answer("PATCH /rest/v1/clubs", """{"code":"42501","message":"keepsake not earned","details":null,"hint":null}""", 403)
        assertTrue(failure { backend.saveClubRoom("c1", RoomLook(), RoomLook(ShelfStyle.Oak)) }.notEarned)
        service.answer("PATCH /rest/v1/clubs", "[]")
        val refused = listOf(failure { backend.saveClubRoom("c1", RoomLook(), RoomLook(ShelfStyle.Oak)) }, failure { backend.saveClubLook("c1", ClubLook(), dressed) })
        assertEquals(List(2) { ClubCareBackend.NOT_YOURS to false }, refused.map { it.code to it.notEarned })
    }

    @Test fun `only what changed of its look and its room is sent`() = runBlocking {
        val backend = signedIn()
        service.answer("PATCH /rest/v1/clubs", """[{"id":"c1"}]""")
        val was = ClubLook(motto = "One more chapter", color = "#33415c")
        backend.saveClubLook("c1", was.copy(color = null), was)
        backend.saveClubRoom("c1", RoomLook(ShelfStyle.Oak), RoomLook())
        backend.saveClubLook("c1", was, was)
        backend.saveClubRoom("c1", RoomLook(), RoomLook())
        assertEquals(listOf("""{"color":null}""", """{"room_shelf":"oak"}""").map(::json), service.asked("PATCH /rest/v1/clubs").map { json(it.body) })
    }

    @Test fun `what somebody is in it, and whose it is`() = runBlocking {
        val backend = signedIn()
        for (does in listOf("set_club_member_role", "transfer_club_ownership")) service.answer("rpc/$does", "", 204)
        backend.setClubRole("c1", "ana", ClubRole.Admin)
        backend.handOverClub("c1", "ana")
        assertEquals(json("""{"p_club":"c1","p_user":"ana","p_role":"admin"}"""), json(one("rpc/set_club_member_role").body))
        assertEquals(json("""{"p_club":"c1","p_new_owner":"ana"}"""), json(one("rpc/transfer_club_ownership").body))
    }

    @Test fun `takes somebody out, and ends it`() = runBlocking {
        val backend = signedIn()
        service.answer("DELETE /rest/v1/club_memberships", """[{"user_id":"ana"}]""")
        service.answer("DELETE /rest/v1/clubs", """[{"id":"c1"}]""")
        backend.takeOutOfClub("c1", "ana")
        backend.deleteClub("c1")
        assertEquals("eq.c1" to "eq.ana", one("DELETE /rest/v1/club_memberships").let { it.param("club_id") to it.param("user_id") })
        assertEquals("eq.c1", one("DELETE /rest/v1/clubs").param("id"))
        service.answer("DELETE /rest/v1/club_memberships", "[]")
        service.answer("DELETE /rest/v1/clubs", "[]")
        assertEquals(ClubCareBackend.NOT_YOURS, failure { backend.takeOutOfClub("c1", "ana") }.code)
        assertEquals(ClubCareBackend.NOT_YOURS, failure { backend.deleteClub("c1") }.code)
    }

    @Test fun `reports a club`() = runBlocking {
        val backend = signedIn()
        service.answer("POST /rest/v1/reports", "", 201)
        backend.reportClub("c1", ReportReason.Piracy, " Files ")
        assertEquals(json("""[{"subject_type":"club","subject_id":"c1","reason":"piracy","details":"Files"}]"""), json(one("POST /rest/v1/reports").body))
    }

    private fun report(id: String, kind: String, about: String, status: String = "open", reason: String = "hate", details: String? = null, reporter: String? = "Ana") =
        """{"id":"$id","subject_type":"$kind","subject_id":"$about","reason":"$reason","details":${details?.let { "\"$it\"" }},"status":"$status","created_at":"2026-12-30T10:00:00+00:00","reporter":${reporter?.let { """{"display_name":"$it"}""" }}}"""

    @Test fun `what members reported, with what was said`() = runBlocking {
        val backend = signedIn()
        val at = "2026-12-30T10:00:00+00:00"
        service.answer(
            "/rest/v1/reports",
            listOf(
                report("r1", "comment", "k1", details = "Rude"), report("r2", "comment", "k2", reporter = null), report("r3", "message", "m1"), report("r4", "meeting", "e1", reason = "boring"),
                report("r5", "message", "m2", "actioned"), report("r6", "comment", "k3", "dismissed"),
            ).toString(),
        )
        service.answer("/rest/v1/comments", """[{"id":"k1","club_book_id":"cb1","body":"You all","hidden_at":null,"deleted_at":null,"author":{"display_name":"Leo"}},{"id":"k3","club_book_id":"cb2","body":"Hm","hidden_at":"$at","deleted_at":"$at","author":null}]""")
        service.answer("rpc/club_message_reports", """[{"report_id":"r3","message_id":"m1","author_name":"Mo","body":"Nope","hidden":false,"gone":true}]""")
        assertEquals(
            listOf(
                ClubReport("r1", "comment", "Hate speech", "Rude", ReportStatus.Open, at, "Ana", Reported("k1", "Leo", "You all", clubBookId = "cb1")),
                ClubReport("r2", "comment", "Hate speech", null, ReportStatus.Open, at, null),
                ClubReport("r3", "message", "Hate speech", null, ReportStatus.Open, at, "Ana", Reported("m1", "Mo", "Nope", gone = true)),
                ClubReport("r4", "meeting", "boring", null, ReportStatus.Open, at, "Ana", meetingId = "e1"),
                ClubReport("r5", "message", "Hate speech", null, ReportStatus.Handled, at, "Ana"),
                ClubReport("r6", "comment", "Hate speech", null, ReportStatus.Dismissed, at, "Ana", Reported("k3", "Former member", "Hm", hidden = true, gone = true, clubBookId = "cb2")),
            ),
            backend.clubReports("c1"),
        )
        val asked = one("/rest/v1/reports")
        assertEquals(Reads.REPORT_COLUMNS.bare(), asked.columns())
        assertEquals("eq.c1" to "100", asked.param("club_id") to asked.param("limit"))
        assertEquals("status.asc,created_at.desc", asked.param("order")?.replace(".nullslast", "")?.replace(".nullsfirst", ""))
        assertEquals("in.(k1,k2,k3)", one("/rest/v1/comments").param("id")?.replace("\"", ""))
        assertEquals(json("""{"p_club":"c1"}"""), json(one("rpc/club_message_reports").body))
    }

    @Test fun `asks for the words only where there are some, and says so when they can't be had`() = runBlocking {
        val backend = signedIn()
        service.answer("/rest/v1/reports", listOf(report("r4", "meeting", "e1"), report("r5", "message", "m2", "actioned")).toString())
        assertEquals("one about a meeting leads there", listOf("e1", null), backend.clubReports("c1").map { it.meetingId })
        assertEquals(0, service.asked("/rest/v1/comments").size + service.asked("rpc/club_message_reports").size)
        service.answer("/rest/v1/reports", "[${report("r3", "message", "m1")}]")
        service.answer("rpc/club_message_reports", """{"code":"XX000","message":"no"}""", 500)
        assertEquals("a report never stands there as if its words were gone", 500, failure { backend.clubReports("c1") }.status)
    }

    @Test fun `counts those that wait`() = runBlocking {
        val backend = signedIn()
        service.answer("/rest/v1/reports", """[{"id":"r1"},{"id":"r2"}]""")
        assertEquals(2, backend.openReports("c1"))
        assertEquals(listOf("id", "eq.c1", "eq.open"), one("/rest/v1/reports").run { listOf(columns(), param("club_id"), param("status")) })
    }

    @Test fun `closes one, and hides what it was about`() = runBlocking {
        val backend = signedIn()
        service.answer("PATCH /rest/v1/reports", """[{"id":"r1"}]""")
        service.answer("PATCH /rest/v1/comments", """[{"id":"k1"}]""")
        service.answer("rpc/hide_message", "", 204)
        backend.closeReport("c1", "r1", ReportStatus.Handled)
        backend.closeReport("c1", "r1", ReportStatus.Dismissed)
        backend.hideComment("k1")
        backend.hideMessage("m1")
        val closed = service.asked("PATCH /rest/v1/reports")
        assertEquals(listOf("actioned", "dismissed").map { json("""{"status":"$it"}""") }, closed.map { json(it.body) })
        assertEquals("eq.r1" to "eq.c1", closed.first().param("id") to closed.first().param("club_id"))
        assertEquals("eq.k1", one("PATCH /rest/v1/comments").param("id"))
        assertEquals(setOf("hidden_at"), json(one("PATCH /rest/v1/comments").body).jsonObject.keys)
        assertEquals(json("""{"p_message":"m1","p_hidden":true}"""), json(one("rpc/hide_message").body))
        service.answer("PATCH /rest/v1/reports", "[]")
        service.answer("PATCH /rest/v1/comments", "[]")
        assertEquals(ClubCareBackend.NOT_YOURS, failure { backend.closeReport("c1", "r1", ReportStatus.Handled) }.code)
        assertEquals(ClubCareBackend.NOT_YOURS, failure { backend.hideComment("k1") }.code)
    }
}
