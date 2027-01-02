package live.bookworms.app.data

import java.time.ZoneId
import kotlinx.coroutines.flow.first
import kotlinx.coroutines.runBlocking
import kotlinx.coroutines.withTimeout
import kotlinx.serialization.json.Json
import live.bookworms.app.auth.TestKeys
import live.bookworms.rules.Bookplate
import live.bookworms.rules.ClubLook
import live.bookworms.rules.ClubPlace
import live.bookworms.rules.ClubRole
import live.bookworms.rules.ClubShowing
import live.bookworms.rules.ClubStage
import live.bookworms.rules.HeldTitle
import live.bookworms.rules.Keepsake
import live.bookworms.rules.Person
import live.bookworms.rules.PlateFrame
import live.bookworms.rules.PlateInk
import live.bookworms.rules.PlateMotif
import live.bookworms.rules.Race
import live.bookworms.rules.ReadWhen
import live.bookworms.rules.Reads
import live.bookworms.rules.RoomLook
import live.bookworms.rules.ShelfStyle
import live.bookworms.rules.ShownBook
import live.bookworms.rules.SpaceBook
import live.bookworms.rules.Superlative
import live.bookworms.rules.Superlatives
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Assert.fail
import org.junit.Rule
import org.junit.Test
import org.junit.rules.TemporaryFolder
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner

/** What the app asks and saves about clubs, compared with what the iPhone app sends. */
@RunWith(RobolectricTestRunner::class)
class SupabaseClubsTest {
    @get:Rule val folder = TemporaryFolder()

    private val service = PretendService()
    private val zone = ZoneId.of("America/New_York")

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

    private val emblem = """{"frame":"seal","ink":"forest","motif":"feather","initials":null}"""
    private val owl = ClubLook(Bookplate(PlateFrame.Seal, PlateInk.Forest, PlateMotif.Feather), "Who reads wins")

    private fun mine(id: String, name: String, role: String, members: Int, about: String?) =
        """{"role":"$role","clubs":{"id":"$id","name":"$name","description":${about?.let { "\"$it\"" }},"club_memberships":[{"count":$members}]}}"""

    @Test fun `your clubs, each with its look`() = runBlocking {
        val backend = signedIn()
        service.answer("/rest/v1/club_memberships", listOf(mine("c1", "Night Owls", "owner", 4, "Late readers"), mine("c2", "Leaves", "member", 1, "  ")).toString())
        service.answer("/rest/v1/clubs", """[{"id":"c1","emblem":$emblem,"motto":"Who reads wins"},{"id":"c2","emblem":null,"motto":null}]""")
        assertEquals(listOf(MyClub("c1", "Night Owls", ClubRole.Owner, 4, "Late readers", owl), MyClub("c2", "Leaves", ClubRole.Member, 1)), backend.myClubs())
        val asked = one("/rest/v1/club_memberships")
        assertEquals(Reads.MY_CLUB_COLUMNS.bare(), asked.columns())
        assertEquals("eq.$ME", asked.param("user_id"))
        assertEquals("joined_at.asc", asked.param("order")?.substringBefore(".nulls"))
    }

    @Test fun `your clubs are there without their looks`() = runBlocking {
        val backend = signedIn()
        service.answer("/rest/v1/club_memberships", "[${mine("c1", "Night Owls", "admin", 4, null)}]")
        service.answer("/rest/v1/clubs", """{"code":"42703","message":"no such column"}""", 400)
        assertEquals(listOf(MyClub("c1", "Night Owls", ClubRole.Admin, 4)), backend.myClubs())
        service.answer("/rest/v1/club_memberships", """{"code":"XX000","message":"no"}""", 500)
        assertEquals("a list that can't be asked isn't an empty one", 500, failure { backend.myClubs() }.status)
    }

    @Test fun `what each club is up to`() = runBlocking {
        val backend = signedIn()
        fun row(id: String, more: String) = """{"club_id":"$id",$more}"""
        val nothing = """"club_book_id":null,"book_id":null,"book_title":null,"book_authors":null,"cover_url":null,"my_percent":null,"my_status":null,"average_percent":null,"readers":0,"new_comments":0,"meeting_id":null,"meeting_title":null,"meeting_starts_at":null,"meeting_timezone":null"""
        service.answer(
            "rpc/club_cards",
            listOf(
                row("c1", """"club_book_id":"cb1","book_id":"b1","book_title":"Emma","book_authors":["Jane Austen"],"cover_url":"https://covers.example/e.jpg","my_percent":41.5,"my_status":"reading","average_percent":51.2,"readers":3,"new_comments":2,"meeting_id":"m1","meeting_title":"Tea","meeting_starts_at":"2027-01-05T00:30:00+00:00","meeting_timezone":"America/New_York","round_id":null,"round_status":null,"nominations":0"""),
                row("c2", """$nothing,"round_id":"r1","round_status":"voting","nominations":4"""),
                row("c3", """$nothing,"round_id":"r2","round_status":"nominating","nominations":0"""),
                row("c4", """"club_book_id":"cb4","book_id":"b4","book_title":"Dune","book_authors":null,"cover_url":null,"my_percent":87,"my_status":"finished","average_percent":null,"readers":0,"new_comments":0,"meeting_id":null,"meeting_starts_at":null,"meeting_timezone":null,"round_status":null,"nominations":0"""),
            ).toString(),
        )
        assertEquals(
            mapOf(
                "c1" to ClubCard("c1", SpaceBook("b1", "Emma", listOf("Jane Austen"), "https://covers.example/e.jpg"), "cb1", 41.5, 51.2, 3, 2, NextMeeting("m1", "2027-01-05T00:30:00+00:00", "America/New_York")),
                "c2" to ClubCard("c2", round = ClubRound(true, 4)),
                "c3" to ClubCard("c3", round = ClubRound(false, 0)),
                "c4" to ClubCard("c4", SpaceBook("b4", "Dune"), "cb4", 100.0),
            ),
            backend.clubCards(),
        )
    }

    @Test fun `who asked you into a club`() = runBlocking {
        val backend = signedIn()
        service.answer(
            "rpc/my_club_invites",
            """[{"id":"i1","club_id":"c1","club_name":"Night Owls","club_description":"Late readers","member_count":4,"current_book_title":"Emma","current_book_cover":null,"inviter_id":"ana","inviter_name":"Ana","inviter_username":"ana_reads","inviter_avatar":null,"created_at":"2026-12-30T10:00:00+00:00"},
                {"id":"i2","club_id":"c2","club_name":"Leaves","club_description":null,"member_count":1,"current_book_title":null,"current_book_cover":null,"inviter_id":null,"inviter_name":null,"inviter_username":null,"inviter_avatar":null,"created_at":"2026-12-29T10:00:00+00:00"}]""",
        )
        assertEquals(listOf(ClubInvitation("i1", "c1", "Night Owls", 4, "Late readers", InvitedBook("Emma"), "Ana"), ClubInvitation("i2", "c2", "Leaves", 1)), backend.clubInvitations())
    }

    @Test fun `answers an invitation, and takes it back`() = runBlocking {
        val backend = signedIn()
        service.answer("rpc/respond_to_club_invite", "\"c1\"")
        service.answer("rpc/undo_decline_club_invite", "", 204)
        backend.answerInvitation("i1", accept = true)
        assertEquals(json("""{"p_invite":"i1","p_accept":true}"""), json(one("rpc/respond_to_club_invite").body))
        backend.undoDecline("i1")
        assertEquals(json("""{"p_invite":"i1"}"""), json(one("rpc/undo_decline_club_invite").body))
        service.answer("rpc/respond_to_club_invite", """{"code":"P0002","message":"Invite not found"}""", 404)
        val gone = failure { backend.answerInvitation("i1", accept = false) }
        assertEquals(ClubsBackend.NO_SUCH_INVITE, gone.code)
        assertEquals("the database has said so", false, gone.isUnsure)
    }

    @Test fun `starts a club`() = runBlocking {
        val backend = signedIn()
        service.answer("rpc/create_club", "\"c9\"")
        assertEquals("c9", backend.createClub(" Night Owls ", "  "))
        assertEquals("c9", backend.createClub("Leaves", " Late readers\n"))
        assertEquals(listOf("""{"p_name":"Night Owls","p_description":null}""", """{"p_name":"Leaves","p_description":"Late readers"}""").map(::json), service.asked("rpc/create_club").map { json(it.body) })
    }

    @Test fun `looks at an invite and joins with it`() = runBlocking {
        val backend = signedIn()
        service.answer("rpc/preview_club_invite", """[{"club_id":"c1","club_name":"Night Owls","member_count":4,"role":"admin","emblem":$emblem,"motto":"Who reads wins","showing":null}]""")
        service.answer("rpc/redeem_club_invite", "\"c1\"")
        assertEquals(InvitePreview("c1", "Night Owls", 4, ClubRole.Admin, owl), backend.previewInvite("N7J9Z83NQA"))
        assertEquals("c1", backend.redeemInvite("N7J9Z83NQA"))
        for (question in listOf("preview", "redeem")) assertEquals(json("""{"p_code":"N7J9Z83NQA"}"""), json(one("rpc/${question}_club_invite").body))
        service.answer("rpc/preview_club_invite", "[]")
        assertNull("a code that doesn't work opens nothing", backend.previewInvite("N7J9Z83NQB"))
        service.answer("rpc/redeem_club_invite", """{"code":"P0002","message":"Invalid or expired invite"}""", 404)
        assertEquals(ClubsBackend.NO_SUCH_INVITE, failure { backend.redeemInvite("N7J9Z83NQB") }.code)
    }

    private val shows = """{"stage":"voting","title":"February pick","total":14,"books":[{"id":"b1","title":"Emma","authors":["Jane Austen"],"cover_url":null,"page_count":474,"subjects":["classics"],"comic_kind":null},{"title":"No id"}]}"""
    private val voting = ClubShowing(ClubStage.Voting, "February pick", 14, listOf(ShownBook(SpaceBook("b1", "Emma", listOf("Jane Austen")), "Classics · 474 pages")))

    @Test fun `an invite that was made to show the vote shows it`() = runBlocking {
        val backend = signedIn()
        fun answers(showing: String) = service.answer("rpc/preview_club_invite", """[{"club_id":"c1","club_name":"Night Owls","member_count":4,"role":"member","emblem":null,"motto":null,"showing":$showing}]""")
        answers(shows)
        assertEquals(InvitePreview("c1", "Night Owls", 4, ClubRole.Member, showing = voting), backend.previewInvite("N7J9Z83NQA"))
        for (unknown in listOf("null", "7", "{}", """{"stage":"auction","total":3,"books":[]}""")) {
            answers(unknown)
            assertEquals("what this app doesn't know leaves the invite as it is: $unknown", InvitePreview("c1", "Night Owls", 4, ClubRole.Member), backend.previewInvite("N7J9Z83NQA"))
        }
    }

    @Test fun `what a club shows, and the link to share it`() = runBlocking {
        val backend = signedIn()
        service.answer("rpc/club_showing", shows.dropLast(1) + ",\"can_share\":true}")
        assertEquals(voting.copy(canShare = true), backend.clubShowing("c1"))
        service.answer("rpc/share_club_link", "\"N7J9Z83NQA\"")
        assertEquals("N7J9Z83NQA", backend.shareClubLink("c1"))
        for (question in listOf("club_showing", "share_club_link")) assertEquals(json("""{"p_club":"c1"}"""), json(one("rpc/$question").body))
        service.answer("rpc/club_showing", "null")
        assertNull("nothing for who isn't in it", backend.clubShowing("c1"))
        service.answer("rpc/share_club_link", """{"code":"42501","message":"club_share_not_allowed"}""", 403)
        assertEquals(ClubCareBackend.NOT_YOURS, failure { backend.shareClubLink("c1") }.code)
    }

    private fun member(id: String, role: String, known: Boolean = true) =
        """{"user_id":"$id","role":"$role","joined_at":"2026-12-05T10:00:00+00:00","profile":${if (known) """{"username":"${id}_reads","display_name":"$id","avatar_url":null}""" else "null"}}"""

    private fun page(members: String) {
        service.answer("/rest/v1/clubs", """[{"id":"c1","name":"Night Owls","description":" Late readers "}]""")
        service.answer("emblem", """[{"emblem":$emblem,"motto":"Who reads wins","color":"#aa3355"}]""")
        service.answer("/rest/v1/club_memberships", members)
        service.answer(
            "/rest/v1/club_books",
            """[{"id":"cb2","status":"upcoming","book_id":"b2","started_at":null,"finish_by":null,"book":{"id":"b2","title":"Dune","authors":[],"cover_url":null}},
                {"id":"cb0","status":"upcoming","book_id":"b0","started_at":null,"finish_by":null,"book":null},
                {"id":"cb1","status":"current","book_id":"b1","started_at":"2026-12-10T10:00:00+00:00","finish_by":"2027-01-20","book":{"id":"b1","title":"Emma","authors":["Jane Austen"],"cover_url":null}}]""",
        )
        service.answer("status=eq.finished", """[{"id":"cb7","status":"finished","book":{"id":"b7","title":"Persuasion","authors":[]},"started_at":"2026-11-10T10:00:00+00:00","is_favorite":true,"read_year":2026,"read_month":12},{"id":"cb8","status":"finished","book":{"id":"b8","title":"Ulysses","authors":[]},"read_year":1998,"read_month":null}]""")
        service.answer("room_shelf", """[{"room_shelf":"oak","room_keepsakes":["cat"]}]""")
    }

    @Test fun `a club's page`() = runBlocking {
        val backend = signedIn()
        page(listOf(member("ana", "owner"), member(ME, "admin"), member("zed", "member", known = false)).toString())
        val club = backend.club("c1")!!
        assertEquals(
            Club(
                "c1", "Night Owls", ClubRole.Admin, "Late readers", owl.copy(color = "#aa3355"),
                listOf(
                    ClubMember("ana", ClubRole.Owner, "2026-12-05T10:00:00+00:00", Person("ana", "ana_reads", "ana")),
                    ClubMember(ME, ClubRole.Admin, "2026-12-05T10:00:00+00:00", Person(ME, "${ME}_reads", ME)),
                    ClubMember("zed", ClubRole.Member, "2026-12-05T10:00:00+00:00"),
                ),
                listOf(ClubBook("cb2", SpaceBook("b2", "Dune"), false), ClubBook("cb1", SpaceBook("b1", "Emma", listOf("Jane Austen")), true, "2026-12-10T10:00:00+00:00", "2027-01-20")),
                listOf(ClubBook("cb7", SpaceBook("b7", "Persuasion"), false, "2026-11-10T10:00:00+00:00", favorite = true, read = ReadWhen(2026, 12)), ClubBook("cb8", SpaceBook("b8", "Ulysses"), false, read = ReadWhen(1998))), RoomLook(ShelfStyle.Oak, listOf(Keepsake.Cat)),
            ),
            club,
        )
        assertEquals("cb1", club.current?.id)
        assertEquals("Former member", club.members.last().name)
        val members = one("/rest/v1/club_memberships")
        assertEquals(Reads.CLUB_MEMBER_COLUMNS.bare(), members.columns())
        assertEquals("eq.c1", members.param("club_id"))
        assertEquals("joined_at.asc", members.param("order")?.substringBefore(".nulls"))
        val books = service.asked("/rest/v1/club_books").first { it.param("status") != "eq.finished" }
        assertEquals(Reads.CLUB_BOOK_COLUMNS.bare(), books.columns())
        assertEquals("in.(current,upcoming)", books.param("status")?.replace("\"", ""))
        assertEquals("created_at.desc", books.param("order")?.substringBefore(".nulls"))
        val read = one("status=eq.finished")
        assertEquals(Reads.CLUB_BOOK_COLUMNS.bare(), read.columns())
        assertEquals("the one it read last, which isn't always the one added last", "read_year.desc.nullslast,read_month.desc.nullslast,started_at.desc.nullslast,created_at.desc", read.param("order")?.substringBeforeLast(".nullslast"))
        assertEquals(Reads.CLUB_ROOM_COLUMNS.bare(), one("room_shelf").columns())
    }

    @Test fun `a club is there without how its room looks`() = runBlocking {
        val backend = signedIn()
        page("[${member(ME, "member")}]")
        service.answer("room_shelf", """{"code":"42703","message":"no such column"}""", 400)
        assertEquals(RoomLook(), backend.club("c1")?.room)
    }

    @Test fun `a club you aren't in is no club`() = runBlocking {
        val backend = signedIn()
        page("[${member("ana", "owner")}]")
        assertNull("its rows without you among them", backend.club("c1"))
        service.answer("/rest/v1/clubs", "[]")
        service.answer("emblem", "[]")
        service.answer("/rest/v1/club_memberships", "[]")
        service.answer("/rest/v1/club_books", "[]")
        service.answer("status=eq.finished", "[]")
        service.answer("room_shelf", "[]")
        assertNull(backend.club("c1"))
        service.answer("/rest/v1/club_memberships", """{"code":"XX000","message":"no"}""", 500)
        assertEquals("not knowing isn't being gone", 500, failure { backend.club("c1") }.status)
    }

    @Test fun `who is where in its book`() = runBlocking {
        val backend = signedIn()
        fun row(id: String, percent: String, status: String, before: String = "0") =
            """{"user_id":"$id","progress_percent":$percent,"status":"$status","format":"ebook","week_ago_percent":$before,"updated_at":"2026-12-30T10:00:00+00:00"}"""
        service.answer("rpc/club_race", listOf(row("ana", "71.25", "reading", "30.5"), row("ben", "0", "want_to_read"), row("leo", "0", "finished", "90"), row("tom", "0", "reading"), row("ines", "12", "want_to_read")).toString())
        assertEquals(
            listOf(ClubPlace("ana", 71.25, weekAgo = 30.5), ClubPlace("leo", 100.0, true, weekAgo = 90.0), ClubPlace("tom", 0.0), ClubPlace("ines", 12.0, weekAgo = 0.0)),
            backend.clubPlaces("cb1"),
        )
        assertEquals("""{"p_club_book":"cb1"}""", one("rpc/club_race").body)
    }

    @Test fun `what it has read, and its members' weeks`() = runBlocking {
        val backend = signedIn()
        service.answer("rpc/club_room", """{"since":"2026-12-05T10:00:00+00:00","founder":"ana","books_read":3,"members":[{"id":"ana","this_year":2,"all_time":3}],"shared_count":0,"shared":[]}""")
        service.answer("rpc/club_leaderboard", """[{"user_id":"ana","days_this_week":3,"books_this_year":2,"streak":12}]""")
        assertEquals(3, backend.clubRoom("c1", zone)?.booksRead)
        assertEquals(listOf(Race.Week("ana", 3, 2, 12)), backend.clubWeeks("c1", zone))
        for (question in listOf("club_room", "club_leaderboard")) assertEquals(json("""{"p_club":"c1","p_tz":"America/New_York"}"""), json(one("rpc/$question").body))
        service.answer("rpc/club_room", "null")
        assertNull("the database tells a stranger nothing", backend.clubRoom("c1", zone))
    }

    @Test fun `the titles it hands out`() = runBlocking {
        val backend = signedIn()
        service.answer("rpc/club_superlatives", """{"enabled":true,"can_edit":false,"members":4,"since":"2026-10-03T00:00:00+00:00","titles":[{"key":"talker","amount":12,"holders":["ana","leo"]},{"key":"night_owl","amount":3,"holders":["ana"]}]}""")
        assertEquals(Superlatives(true, 4, listOf(HeldTitle(Superlative.Talker, 12, listOf("ana", "leo")))), backend.clubSuperlatives("c1"))
        assertEquals(json("""{"p_club":"c1"}"""), json(one("rpc/club_superlatives").body))
        service.answer("rpc/club_superlatives", "null")
        assertNull("the database tells a stranger nothing", backend.clubSuperlatives("c1"))
    }
}
