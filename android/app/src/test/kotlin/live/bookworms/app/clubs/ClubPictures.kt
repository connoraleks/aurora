package live.bookworms.app.clubs

import androidx.compose.ui.semantics.SemanticsActions
import androidx.compose.ui.test.ComposeUiTest
import androidx.compose.ui.test.ExperimentalTestApi
import androidx.compose.ui.test.hasClickAction
import androidx.compose.ui.test.hasScrollToNodeAction
import androidx.compose.ui.test.hasSetTextAction
import androidx.compose.ui.test.hasText
import androidx.compose.ui.test.isSelectable
import androidx.compose.ui.test.onFirst
import androidx.compose.ui.test.performScrollTo
import androidx.compose.ui.test.performScrollToNode
import androidx.compose.ui.test.performSemanticsAction
import androidx.compose.ui.test.performTextInput
import java.time.LocalDateTime
import java.time.ZoneId
import live.bookworms.app.data.ClubBook
import live.bookworms.app.data.ClubCard
import live.bookworms.app.data.ClubMember
import live.bookworms.app.data.ClubRound
import live.bookworms.app.data.FakeBackend
import live.bookworms.app.data.InvitePreview
import live.bookworms.app.data.ME
import live.bookworms.app.data.Me
import live.bookworms.app.data.Rsvp
import live.bookworms.app.data.Session
import live.bookworms.app.data.copiesHere
import live.bookworms.app.design.picture
import live.bookworms.app.friends.NOON
import live.bookworms.app.library.row
import live.bookworms.app.shell.Account
import live.bookworms.app.shell.ClubKey
import live.bookworms.app.shell.ClubPeopleKey
import live.bookworms.app.shell.ClubReportsKey
import live.bookworms.app.shell.ClubSettingsKey
import live.bookworms.app.shell.MainScreen
import live.bookworms.app.shell.Places
import live.bookworms.app.shell.Tab
import live.bookworms.rules.Bookplate
import live.bookworms.rules.ClubLook
import live.bookworms.rules.ClubPlace
import live.bookworms.rules.ClubRole
import live.bookworms.rules.ClubTab
import live.bookworms.rules.Coming
import live.bookworms.rules.Keepsake
import live.bookworms.rules.Person
import live.bookworms.rules.PlateFrame
import live.bookworms.rules.PlateInk
import live.bookworms.rules.PlateMotif
import live.bookworms.rules.ReadWhen
import live.bookworms.rules.RoomLook
import live.bookworms.rules.ShelfStyle
import live.bookworms.rules.SpaceBook
import live.bookworms.rules.VoteStatus
import live.bookworms.rules.WebLink
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner

@RunWith(RobolectricTestRunner::class)
class ClubPictures {
    private val service = FakeBackend(Session.SignedIn(ME, "sam@example.com", true)).withPolls().withWishes().withMeetings().apply {
        me = Me("Sam Reed", "sam")
        fresh = mapOf("cb-salt" to 3, "cb-Emma" to 2)
        clubs = clubs.map { if (it.id == "tide") it.copy(look = ClubLook(Bookplate(PlateFrame.entries.first(), PlateInk.entries.first(), PlateMotif.Feather, "TW"))) else it }
        books = listOf(row("The Salt Road", "reading", 41.0, "Ines Duarte", id = "salt").let { it.copy(book = it.book.copy(id = ROAD.id)) })
    }

    private fun app(name: String, to: String? = null) = picture(name, until = hasText("Your clubs"), then = {
        if (to != null) onAllNodes(hasScrollToNodeAction()).onFirst().performScrollToNode(hasText(to, substring = true))
    }) {
        MainScreen(service, copiesHere(), Account(ME, "sam@example.com"), Places().apply { clubs() }, { LocalDateTime.ofInstant(NOON, ZoneId.systemDefault()) }) {}
    }

    @Test fun `your clubs`() = app("clubs")

    @Test fun `while they pick a book`() {
        service.clubCards += "quiet" to ClubCard("quiet", round = ClubRound(voting = true, nominations = 3))
        service.votes = FakeBackend().withVote(VoteStatus.Voting).votes
        app("clubs-vote", "Voting is open")
    }

    @Test fun `and further down`() = app("clubs-end", "Got an invite link?")

    @OptIn(ExperimentalTestApi::class)
    private fun ComposeUiTest.typed(field: String, words: String) = onNode(hasSetTextAction() and hasText(field)).performTextInput(words)

    private fun club(name: String, until: String = "Tidewater", id: String = "tide", tab: ClubTab? = null, to: String? = null) = picture(name, until = hasText(until), then = {
        if (tab != null) opens(tab)
        if (to != null) onNode(hasText(to)).performScrollTo()
    }) {
        MainScreen(service, copiesHere(), Account(ME, "sam@example.com"), Places().apply { clubs(); open(ClubKey(id)) }, { LocalDateTime.ofInstant(NOON, ZoneId.systemDefault()) }) {}
    }

    @OptIn(ExperimentalTestApi::class)
    private fun ComposeUiTest.opens(tab: ClubTab) {
        onNode(isSelectable() and hasText(tab.label)).performSemanticsAction(SemanticsActions.OnClick)
        waitForIdle()
    }

    private fun wears(look: ClubLook) {
        service.clubPages = service.clubPages.mapValues { (_, club) -> club.copy(look = look) }
    }

    @Test fun `a club's page`() = club("club")

    @Test fun `with its emblem, its color and a crowd`() {
        wears(ClubLook(Bookplate(PlateFrame.entries.first(), PlateInk.entries.last(), PlateMotif.Feather, "TW"), "One more chapter", "#2f6f8f"))
        val more = (1..6).map { Person("m$it", "m$it", "Reader $it") }
        service.clubPages = service.clubPages.mapValues { (_, club) -> club.copy(members = club.members + more.map { ClubMember(it.id, ClubRole.Member, "2026-12-20T10:00:00+00:00", it) }) }
        service.places = service.places.mapValues { (_, all) -> all + more.map { ClubPlace(it.id, 12.0) } + ClubPlace("left", 40.0) }
        club("club-color")
    }

    @Test fun `and its vote waits for you`() {
        service.votes = FakeBackend().withVote(VoteStatus.Voting).votes
        club("club-your-turn", to = "Polls")
    }

    @Test fun `when it meets next, once you said you come`() {
        service.withReports()
        service.meetings = service.meetings.map { if (it.id == "m-1") it.copy(rsvps = it.rsvps + Rsvp(ME, Coming.Going)) else it }
        club("club-meets", to = "Polls")
    }

    /** With covers, which aren't loaded here: the plain ones across the top have no words. */
    private fun sixBooks() {
        val whens = listOf(ReadWhen(2026, 11), ReadWhen(2026, 9), ReadWhen(2026, 6), ReadWhen(2025, 12), ReadWhen(2024), ReadWhen())
        val books = listOf("Persuasion", "Ulysses", "Emma", "The Left Hand of Darkness", "Beowulf", "Dracula", "Silas Marner").zip(whens + ReadWhen(2019, 3)) { title, read ->
            ClubBook("cb-$title", SpaceBook("b-$title", title, coverUrl = "https://covers.example/$title.jpg"), current = false, favorite = title == "Silas Marner", read = read)
        }
        service.clubPages += "tide" to service.clubPages.getValue("tide").copy(finished = books, room = RoomLook(ShelfStyle.Walnut, listOf(Keepsake.Cat, Keepsake.Globe)))
    }

    @Test fun `what it read together`() {
        sixBooks()
        club("club-room", tab = ClubTab.Shelf)
    }

    @Test fun `and that in numbers, with its library`() {
        sixBooks()
        club("club-shelf", tab = ClubTab.Shelf, to = "Wishlists")
    }

    @Test fun `before it finished one`() {
        service.clubPages += "tide" to service.clubPages.getValue("tide").copy(finished = emptyList())
        club("club-room-empty", tab = ClubTab.Shelf)
    }

    @Test fun `and who read those`() = club("club-common", tab = ClubTab.Shelf, to = "Three of you have read Middlemarch")

    @Test fun `and its members`() = club("club-members", tab = ClubTab.Members)

    @Test fun `what it earned, and next year's goal`() {
        service.goals = mapOf("tide" to listOf(PAGES))
        service.withQuests()
        club("club-trophies", tab = ClubTab.Members, to = "0 of 50,000 pages")
    }

    private fun people(name: String, to: String? = null) = picture(name, until = hasText("People"), then = {
        if (to != null) onNode(hasText(to)).performScrollTo()
    }) {
        MainScreen(service, copiesHere(), Account(ME, "sam@example.com"), Places().apply { clubs(); open(ClubKey("tide")); open(ClubPeopleKey("tide")) }, { LocalDateTime.ofInstant(NOON, ZoneId.systemDefault()) }) {}
    }

    @Test fun `everyone in it`() = people("club-people")

    @Test fun `and who read most`() = people("club-leaderboard", "This week")

    @Test fun `one without a book`() = club("club-bookless", "Quiet Pages", "quiet")

    @OptIn(ExperimentalTestApi::class)
    private fun settings(name: String, id: String = "tide", then: ComposeUiTest.() -> Unit = {}) = picture(name, until = hasText("Members ·", substring = true), then = then) {
        MainScreen(service, copiesHere(), Account(ME, "sam@example.com"), Places().apply { clubs(); open(ClubKey(id)); open(ClubSettingsKey(id)) }, { LocalDateTime.ofInstant(NOON, ZoneId.systemDefault()) }) {}
    }

    @Test fun `its settings`() = settings("club-settings")

    @OptIn(ExperimentalTestApi::class)
    @Test fun `the owner's end of them`() = settings("club-settings-end") { onNode(hasText("Delete Tidewater…")).performScrollTo() }

    @Test fun `a member's`() = settings("club-settings-member", "quiet")

    @OptIn(ExperimentalTestApi::class)
    @Test fun `deleting it`() = settings("club-delete") {
        onNode(hasText("Delete Tidewater…")).performSemanticsAction(SemanticsActions.OnClick)
        waitUntil(timeoutMillis = 5_000) { waitForIdle(); onAllNodes(hasText("Delete the club")).fetchSemanticsNodes().isNotEmpty() }
    }

    @Test fun `what was reported`() {
        service.withReports()
        picture("club-reports", until = hasText("Ana Reyes reported", substring = true)) {
            MainScreen(service, copiesHere(), Account(ME, "sam@example.com"), Places().apply { clubs(); open(ClubKey("tide")); open(ClubReportsKey("tide")) }, { LocalDateTime.ofInstant(NOON, ZoneId.systemDefault()) }) {}
        }
    }

    @Test fun `reports that wait, on its page`() {
        service.withReports()
        club("club-to-look-at")
    }

    @OptIn(ExperimentalTestApi::class)
    @Test fun `inviting people`() = picture("club-invite", until = hasText("Tidewater"), then = {
        opens(ClubTab.Members)
        onNode(hasClickAction() and hasText("Invite")).performSemanticsAction(SemanticsActions.OnClick)
        waitUntil(timeoutMillis = 5_000) { mainClock.advanceTimeBy(100); waitForIdle(); onAllNodes(hasText("Priya Nair")).fetchSemanticsNodes().isNotEmpty() }
    }) { MainScreen(service, copiesHere(), Account(ME, "sam@example.com"), Places().apply { clubs(); open(ClubKey("tide")) }, { LocalDateTime.ofInstant(NOON, ZoneId.systemDefault()) }) {} }

    @OptIn(ExperimentalTestApi::class)
    @Test fun `starting one`() = picture("clubs-start", until = hasText("Your clubs"), then = {
        onAllNodes(hasScrollToNodeAction()).onFirst().performScrollToNode(hasText("Start a club"))
        onNode(hasText("Start a club")).performSemanticsAction(SemanticsActions.OnClick)
        waitUntil(timeoutMillis = 5_000) { waitForIdle(); onAllNodes(hasText("Create club")).fetchSemanticsNodes().isNotEmpty() }
        typed("Club name", "Night Owls")
    }) { MainScreen(service, copiesHere(), Account(ME, "sam@example.com"), Places().apply { clubs() }, { LocalDateTime.ofInstant(NOON, ZoneId.systemDefault()) }) {} }

    @Test fun `joining one`() {
        service.invites = mapOf("ABCDE23456" to InvitePreview("owls", "Night Owls", 6, ClubRole.Admin, ClubLook(Bookplate(PlateFrame.entries.last(), PlateInk.entries.last(), PlateMotif.Coffee), motto = "One more chapter")))
        picture("clubs-join", until = hasText("Join club")) {
            MainScreen(service, copiesHere(), Account(ME, "sam@example.com"), Places().apply { follow(WebLink.Join("ABCDE23456")) }, { LocalDateTime.ofInstant(NOON, ZoneId.systemDefault()) }) {}
        }
    }

    @OptIn(ExperimentalTestApi::class)
    @Test fun `yours in Search`() = picture("search-clubs", until = hasText("Add another way"), then = {
        onNode(hasClickAction() and hasText("Clubs")).performScrollTo().performSemanticsAction(SemanticsActions.OnClick)
        onNode(hasSetTextAction()).performTextInput("a month")
        waitUntil(timeoutMillis = 5_000) { mainClock.advanceTimeBy(100); waitForIdle(); onAllNodes(hasText("Tidewater")).fetchSemanticsNodes().isNotEmpty() }
    }) { MainScreen(service, copiesHere(), Account(ME, "sam@example.com"), Places().apply { select(Tab.Search) }, { LocalDateTime.ofInstant(NOON, ZoneId.systemDefault()) }) {} }

    @Test fun `in no club yet`() {
        service.clubs = emptyList()
        service.clubCards = emptyMap()
        service.invitations = emptyList()
        app("clubs-none")
    }
}
