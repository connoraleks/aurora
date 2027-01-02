package live.bookworms.app.clubs

import java.io.File
import java.time.ZoneOffset
import kotlinx.coroutines.CompletableDeferred
import kotlinx.coroutines.runBlocking
import live.bookworms.app.MainNow
import live.bookworms.app.data.BackendError
import live.bookworms.app.data.FakeBackend
import live.bookworms.app.data.ME
import live.bookworms.app.data.copiesIn
import live.bookworms.app.friends.NOON
import live.bookworms.app.library.Notes
import live.bookworms.app.library.Old
import live.bookworms.app.library.row
import live.bookworms.rules.ClubPlace
import live.bookworms.rules.ClubRole
import live.bookworms.rules.SpaceBook
import live.bookworms.rules.VoteStatus
import live.bookworms.rules.VoteTurn
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Rule
import org.junit.Test
import org.junit.rules.TemporaryFolder

class ClubModelTest {
    @get:Rule val main = MainNow()
    @get:Rule val folder = TemporaryFolder()

    private val service = FakeBackend().withClubs()
    private val copies by lazy { copiesIn(File(folder.root, "copies")) }
    private val store by lazy { main.kept(ClubStore(service, copies, ME, Notes()) { NOON }) }
    private val offline = BackendError(null, "offline", "")
    private val refused = BackendError(500, "XX000", "no")

    private var blocked = emptySet<String>()
    private fun model(id: String = "tide") = main.kept(ClubModel(service, store, copies, ME, id, { blocked }) { ZoneOffset.UTC })
    private fun ClubModel.asks() = apply { runBlocking { load() } }
    private fun kept(id: String = "tide") = runBlocking { copies.read(ME, ClubStore.pageOf(id), ClubCopy.serializer()) }
    private fun members(change: (List<String>) -> List<String>) {
        service.clubPages = service.clubPages.mapValues { (_, club) -> club.copy(members = change(club.members.map { it.userId }).map { id -> club.members.first { it.userId == id } }) }
    }

    @Test fun `it knows the club, where everyone is in its book, and what they read`() {
        val page = model().asks().page.value
        assertEquals("Tidewater", page.club?.name)
        assertEquals(listOf(41.0, 71.4, 12.0), page.places?.map { it.percent })
        assertEquals(124, page.room?.booksRead)
        assertNull(page.old)
        assertTrue("clubPlaces cb-salt" in service.asked && "clubRoom tide Z" in service.asked)
    }

    @Test fun `what's new in its discussions, until you were there`() {
        service.fresh = mapOf("cb-salt" to 3, "cb-Emma" to 2)
        val model = model().asks()
        assertEquals(mapOf("cb-salt" to 3, "cb-Emma" to 2), model.page.value.fresh)
        model.seen("cb-salt")
        assertEquals(mapOf("cb-Emma" to 2), model.page.value.fresh)
        service.before = { if (it.startsWith("newComments")) throw refused }
        val page = model.asks().page.value
        assertEquals("what was new still is", mapOf("cb-Emma" to 2), page.fresh)
        assertNull("the page isn't out of date for that", page.old)
        assertEquals(emptyMap<String, Int>(), model().asks().page.value.fresh)
    }

    @Test fun `how many polls are open, how many books are wanted by several, and how many brought a list`() {
        service.withPolls().withWishes()
        assertEquals("without who isn't in it", ClubNumbers(openPolls = 2, inCommon = 3, lists = 2, vote = ClubTurn(null), free = 0, chat = ClubChat(null)), model().asks().page.value.numbers)
        service.polls = emptyMap()
        service.before = { if (it.startsWith("broughtLists") || it.startsWith("roundTurn")) throw refused }
        val page = model().asks().page.value
        assertEquals("the phone kept them, and what couldn't be asked is as it was", ClubNumbers(openPolls = 0, inCommon = 3, lists = 2, vote = ClubTurn(null), free = 0, chat = ClubChat(null)), page.numbers)
        assertNull("the page isn't out of date for that", page.old)
    }

    @Test fun `what its vote asks of you, also without a connection`() {
        service.withVote(VoteStatus.Voting)
        assertEquals(ClubTurn(VoteTurn(voting = true, done = false)), model().asks().page.value.numbers.vote)
        service.before = { throw BackendError(null, "offline", "") }
        assertEquals(ClubTurn(VoteTurn(voting = true, done = false)), model().asks().page.value.numbers.vote)
    }

    @Test fun `how many free books its library has, and what it had when only that fails`() {
        service.libraries = FakeBackend().withLibrary().libraries
        assertEquals(3, model().asks().page.value.numbers.free)
        service.before = { if (it.startsWith("libraryCount")) throw BackendError(500, "XX000", "no") }
        assertEquals(3, model().asks().page.value.numbers.free)
    }

    @Test fun `what it earned and how far its goal is, without who added what`() {
        service.withGoal().withQuests()
        val page = model().asks().page.value
        assertEquals(listOf("q-dec", "q-nov", "q-half"), page.quests?.map { it.id })
        assertEquals(GoalLine(2026, SIXTY.goal), page.goal)
        assertEquals(page.quests to page.goal, kept()?.quests to kept()?.goal)
        service.goals = emptyMap()
        service.before = { if (it.startsWith("clubQuests")) throw refused }
        val next = model().asks().page.value
        assertEquals("the phone kept them", 3, next.quests?.size)
        assertEquals("nothing set, and it's December", GoalLine(2027), next.goal)
        assertNull("the page isn't out of date for that", next.old)
    }

    @Test fun `numbers nobody could ask are none that it knows`() {
        service.withPolls().withWishes()
        service.before = { if (listOf("broughtLists", "wishesInCommon", "openPolls", "roundTurn", "libraryCount", "clubChat").any(it::startsWith)) throw refused }
        assertEquals(ClubNumbers(), model().asks().page.value.numbers)
    }

    @Test fun `whoever you blocked brings nothing`() {
        service.withPolls().withWishes()
        blocked = setOf("leo")
        assertEquals(ClubNumbers(openPolls = 2, inCommon = 0, lists = 1, vote = ClubTurn(null), free = 0, chat = ClubChat(null)), model().asks().page.value.numbers)
    }

    @Test fun `what you read while it was being asked isn't new again`() {
        service.fresh = mapOf("cb-salt" to 3, "cb-Emma" to 2)
        val model = model().asks()
        for (answer in listOf({}, { throw refused })) {
            val hold = CompletableDeferred<Unit>()
            service.before = { if (it.startsWith("newComments")) { hold.await(); answer() } }
            main.launch { model.load() }
            model.seen("cb-salt")
            hold.complete(Unit)
            assertEquals(mapOf("cb-Emma" to 2), model.page.value.fresh)
        }
        service.before = {}
        assertEquals("what came since is", mapOf("cb-salt" to 3, "cb-Emma" to 2), model.asks().page.value.fresh)
    }

    @Test fun `the first time all of it comes at once, so nothing on the page moves`() {
        val hold = CompletableDeferred<Unit>()
        service.before = { if (it.startsWith("clubPlaces")) hold.await() }
        val model = model()
        main.launch { model.load() }
        assertNull(model.page.value.club)
        hold.complete(Unit)
        assertEquals("Tidewater", model.page.value.club?.name)
        assertEquals(3, model.page.value.places?.size)
    }

    @Test fun `it opens with what it knew, while it asks`() {
        model().asks()
        val hold = CompletableDeferred<Unit>()
        service.before = { hold.await() }
        val model = model()
        main.launch { model.load() }
        assertEquals("Tidewater", model.page.value.club?.name)
        assertEquals(3, model.page.value.places?.size)
        assertEquals(21, model.page.value.room?.sharedCount)
        hold.complete(Unit)
    }

    @Test fun `without a connection what it knew stays, and says how old it is`() {
        model().asks()
        service.before = { throw offline }
        val page = model().asks().page.value
        assertEquals("Tidewater", page.club?.name)
        assertEquals(Old.Offline, page.old)
        assertFalse("not being asked isn't being out", page.gone)
        assertEquals("Tidewater", kept()?.club?.name)
    }

    @Test fun `and one never seen says why it isn't there`() {
        service.before = { throw refused }
        val page = model().asks().page.value
        assertNull(page.club)
        assertEquals(Old.Failed, page.old)
        assertFalse(page.gone)
    }

    @Test fun `places that can't be asked aren't said to be none`() {
        service.before = { if (it.startsWith("clubPlaces")) throw refused }
        val page = model().asks().page.value
        assertEquals("Tidewater", page.club?.name)
        assertNull(page.places)
        assertEquals(124, page.room?.booksRead)
        assertEquals(Old.Failed, page.old)
    }

    @Test fun `once you're out it's gone, and so is its copy`() {
        runBlocking { store.load() }
        val model = model().asks()
        service.clubs = service.clubs.filter { it.id != "tide" }
        val left = mutableListOf<String>()
        main.launch { store.gone.collect { left += it.words } }
        model.asks()
        assertTrue(model.page.value.gone)
        assertNull(model.page.value.club)
        assertNull(model.page.value.places)
        assertNull(kept())
        assertEquals("your clubs hear of it, which closes its pages", listOf("You're not in Tidewater anymore."), left)
        assertTrue(store.lists.value!!.clubs.none { it.id == "tide" })
    }

    @Test fun `a club you're back in is there again`() {
        val was = service.clubs
        service.clubs = emptyList()
        val model = model().asks()
        assertTrue(model.page.value.gone)
        service.clubs = was
        model.asks()
        assertFalse(model.page.value.gone)
        assertEquals("Tidewater", model.page.value.club?.name)
    }

    @Test fun `when your clubs say you're out, its page starts from nothing the next time`() {
        runBlocking { store.load() }
        val model = model().asks()
        val was = service.clubs
        service.clubs = emptyList()
        runBlocking { store.load(force = true) }
        assertTrue("without asking itself", model.page.value.gone)
        assertNull(model.page.value.club)
        service.clubs = was
        val hold = CompletableDeferred<Unit>()
        service.before = { hold.await() }
        main.launch { model.load() }
        assertEquals("nothing of before is shown while it asks", KnownClub(), model.page.value)
        hold.complete(Unit)
        assertEquals("Tidewater", model.page.value.club?.name)
    }

    @Test fun `an answer from before you were out isn't shown or kept`() {
        runBlocking { store.load() }
        val model = model().asks()
        val hold = CompletableDeferred<Unit>()
        service.before = { if (it.startsWith("clubRoom")) hold.await() }
        main.launch { model.load() }
        service.clubs = emptyList()
        runBlocking { store.load(force = true) }
        hold.complete(Unit)
        assertEquals(KnownClub(gone = true), model.page.value)
        assertNull(kept())
    }

    @Test fun `who left is off the line before anything else is asked`() {
        val model = model().asks()
        members { it - "ana" }
        service.before = { if (it.startsWith("clubPlaces") || it.startsWith("clubRoom")) throw offline }
        model.asks()
        assertEquals(listOf(ME, "leo"), model.page.value.places?.map { it.userId })
        assertEquals(setOf(ME, "leo"), model.page.value.room?.members?.keys)
        assertEquals(listOf(ME, "leo"), kept()?.places?.map { it.userId })
    }

    @Test fun `the places in the last book aren't places in the next one`() {
        val model = model().asks()
        service.clubPages = service.clubPages.mapValues { (_, club) -> club.copy(books = club.books.map { it.copy(id = "cb-emma", book = SpaceBook("emma", "Emma")) }) }
        service.before = { if (it.startsWith("clubPlaces")) throw offline }
        model.asks()
        assertEquals("Emma", model.page.value.club?.current?.book?.title)
        assertNull(model.page.value.places)
    }

    @Test fun `without a book nobody's place is asked for`() {
        val page = model("quiet").asks().page.value
        assertEquals("Quiet Pages", page.club?.name)
        assertEquals(emptyList<ClubPlace>(), page.places)
        assertTrue(service.asked.none { it.startsWith("clubPlaces") })
        assertNull(page.old)
    }

    // Your own place

    private val all = listOf(ClubPlace("ana", 71.0), ClubPlace(ME, 41.0))
    private fun after(status: String, percent: Double) = all.withYours(ME, row("The Salt Road", status, percent))

    @Test fun `your library says where you are`() {
        assertEquals(55.0, after("reading", 55.0).last().percent, 0.0)
        assertEquals(listOf("ana", ME), after("reading", 55.0).map { it.userId })
        assertEquals("one you had just begun", listOf("ana", ME), listOf(all.first()).withYours(ME, row("The Salt Road", "reading", 0.0)).map { it.userId })
    }

    @Test fun `finished is all of it, whatever was logged last`() = assertEquals(ClubPlace(ME, 100.0, finished = true), after("finished", 80.0).last())

    @Test fun `without the book, or not begun, you have no place`() {
        assertEquals(listOf("ana"), all.withYours(ME, null).map { it.userId })
        assertEquals(listOf("ana"), after("want_to_read", 0.0).map { it.userId })
        assertEquals("but one you put aside keeps it", 2, after("want_to_read", 12.0).size)
    }

    // What members reported

    @Test fun `who runs it knows how many reports wait`() {
        service.withReports()
        assertEquals(4, model().asks().page.value.reports)
        service.clubPages = service.clubPages.mapValues { (_, club) -> club.copy(role = ClubRole.Member) }
        service.asked.clear()
        assertEquals(0, model().asks().page.value.reports)
        assertFalse(service.asked.any { it.startsWith("openReports") })
    }

    @Test fun `reports that can't be counted keep what was known, and nothing else is out of date for it`() {
        service.withReports()
        val model = model().asks()
        service.before = { if (it.startsWith("openReports")) throw refused }
        model.asks()
        assertEquals(4, model.page.value.reports)
        assertNull(model.page.value.old)
        assertEquals(0, model().asks().page.value.reports)
    }
}
