package live.bookworms.app.friends

import androidx.lifecycle.viewModelScope
import java.io.File
import java.time.ZoneId
import java.time.ZoneOffset
import kotlin.coroutines.CoroutineContext
import kotlin.coroutines.EmptyCoroutineContext
import kotlinx.coroutines.CompletableDeferred
import kotlinx.coroutines.CoroutineDispatcher
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.Runnable
import kotlinx.coroutines.async
import kotlinx.coroutines.cancel
import kotlinx.coroutines.flow.first
import kotlinx.coroutines.launch
import kotlinx.coroutines.runBlocking
import kotlinx.coroutines.test.StandardTestDispatcher
import kotlinx.coroutines.test.setMain
import kotlinx.coroutines.yield
import kotlinx.serialization.json.Json
import live.bookworms.app.MainNow
import live.bookworms.app.data.BackendError
import live.bookworms.app.data.FakeBackend
import live.bookworms.app.data.GuestbookNote
import live.bookworms.app.data.ME
import live.bookworms.app.data.SpineAnswer
import live.bookworms.app.data.TheirQuotes
import live.bookworms.app.data.copiesIn
import live.bookworms.app.library.BookActions
import live.bookworms.app.library.Layout
import live.bookworms.app.library.Notes
import live.bookworms.app.library.Old
import live.bookworms.app.library.Outcome
import live.bookworms.app.library.label
import live.bookworms.app.library.reading
import live.bookworms.app.library.row
import live.bookworms.app.stats.read
import live.bookworms.rules.BookKind
import live.bookworms.rules.GroupBy
import live.bookworms.rules.PageTheme
import live.bookworms.rules.Person
import live.bookworms.rules.ProfileBookcase
import live.bookworms.rules.ProfileSpace
import live.bookworms.rules.ReportReason
import live.bookworms.rules.ShelfOrder
import live.bookworms.rules.SpaceBook
import live.bookworms.rules.SpinePalette
import live.bookworms.rules.Trophy
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Rule
import org.junit.Test
import org.junit.rules.TemporaryFolder

/** What this phone knows of somebody's page. */
class PersonModelTest {
    @get:Rule val main = MainNow()
    @get:Rule val folder = TemporaryFolder()

    private val service = FakeBackend().withPeople().apply { anaShows() }
    private val copies by lazy { copiesIn(File(folder.root, "copies")) }
    private val notes = Notes()
    private val store by lazy { main.kept(FriendStore(service, copies, ME, notes) { NOON }) }

    private fun model(aside: CoroutineContext = EmptyCoroutineContext) = main.kept(PersonModel(service, store, copies, ME, "ana_reads", { ZoneOffset.UTC }, aside) { NOON })
    private fun kept() = runBlocking { copies.read(ME, FriendStore.pageOf("ana_reads"), PageCopy.serializer()) }
    private fun PersonModel.asks() = apply { runBlocking { load() } }
    private fun hides() {
        service.people = service.people.map { if (it.person.id == "ana") it.copy(seesShelf = false) else it }
    }

    @Test fun `it opens with what it knew, while it asks`() {
        model().asks()
        val hold = CompletableDeferred<Unit>()
        service.before = { hold.await() }
        val model = model()
        main.launch { model.load() }
        assertEquals(5, model.page.value.reading?.books?.size)
        assertEquals(1_204, model.page.value.reading?.summary?.allTime)
        assertEquals("Fantasy", model.page.value.numbers?.genres?.first()?.label)
        assertEquals("Reading now", model.view.value?.sections?.first()?.title)
        hold.complete(Unit)
    }

    @Test fun `what they stopped sharing is gone before anything else is asked`() {
        model().asks()
        hides()
        val model = model().asks()
        assertNull(model.page.value.reading)
        assertNull(model.page.value.numbers)
        assertNull(model.view.value)
        assertNull(kept()!!.reading)
        assertNull(kept()!!.numbers)
        assertEquals("asked once, when it was still shared", 1, service.asked.count { it == "reading ana" })
    }

    @Test fun `how they made their page is kept with it, and a copy from before that still opens`() {
        val rose = ProfileSpace(theme = PageTheme(accent = "rose"), topBooks = listOf(SpaceBook("b1", "Emma")))
        service.people = service.people.map { if (it.person.id == "ana") it.copy(space = rose) else it }
        model().asks()
        service.before = { throw BackendError(null, "offline", "") }
        val model = model().asks()
        assertEquals(rose, model.page.value.who?.space)
        assertEquals(Old.Offline, model.page.value.old)

        val old = Json.encodeToString(PageCopy.serializer(), kept()!!.let { it.copy(who = it.who.copy(space = ProfileSpace()), reading = it.reading!!.copy(quotes = TheirQuotes())) })
        assertFalse("nothing new in it", "space" in old || "quotes" in old)
        assertEquals(ProfileSpace(), Json.decodeFromString(PageCopy.serializer(), old).who.space)
    }

    // How others see your own bookcase

    private val offline = BackendError(null, "offline", "")
    private val sent get() = service.asked.filter { it.startsWith("savePageBookcase") }
    private fun yours() = main.kept(PersonModel(service, store, copies, ME, "sam", { ZoneOffset.UTC }, EmptyCoroutineContext) { NOON }).asks()
    private fun keptYours() = runBlocking { copies.read(ME, FriendStore.pageOf("sam"), PageCopy.serializer()) }!!.reading!!.bookcase.arranged
    private fun titles(model: PersonModel) = model.view.value!!.sections.map { it.title }

    @Test fun `your bookcase changes for others at once, and stays once it's saved`() = runBlocking {
        service.books = listOf(row("Emma", "finished", 100.0, "Jane Austen", finished = "2026-02-01"), row("Persuasion", "finished", 100.0, "Jane Austen", finished = "2025-02-01"))
        val model = yours()
        val gate = CompletableDeferred<Unit>()
        service.before = { if (it.startsWith("savePageBookcase")) gate.await() }
        val saving = async { model.arrange { it.grouped(GroupBy.Author) } }
        yield()
        assertEquals(GroupBy.Author, model.arranged.value?.arrange)
        assertTrue(titles(model).any { "Austen" in it })
        assertEquals("not kept before it's saved", GroupBy.Status, keptYours().arrange)
        gate.complete(Unit)
        assertEquals(Outcome.Saved, saving.await())
        assertEquals(listOf("""savePageBookcase {"bookcase_arrange":"author"}"""), sent)
        assertEquals(GroupBy.Author, model.arranged.value?.arrange)
        assertEquals(GroupBy.Author, keptYours().arrange)
    }

    @Test fun `hiding the dates takes the years with them`() = runBlocking {
        service.pageBookcase = ProfileBookcase(GroupBy.Year)
        val model = yours()
        assertEquals(Outcome.Saved, model.arrange { it.showingDates(false) })
        assertEquals(listOf("""savePageBookcase {"bookcase_arrange":"status","bookcase_show_dates":false}"""), sent)
    }

    @Test fun `what didn't save goes back, and what you changed right after stays`() = runBlocking {
        val model = yours()
        val gate = CompletableDeferred<Unit>()
        val later = CompletableDeferred<Unit>()
        service.before = {
            if ("bookcase_arrange" in it) {
                gate.await()
                throw BackendError(500, "XX000", "no")
            }
            if ("bookcase_stack" in it) later.await()
        }
        val first = async { model.arrange { it.grouped(GroupBy.Author) } }
        val second = async { model.arrange { it.copy(stackSeries = true) } }
        yield()
        assertEquals(ProfileBookcase(GroupBy.Author, stackSeries = true), model.arranged.value)
        gate.complete(Unit)
        assertEquals(Outcome.Failed(BookActions.DIDNT_SAVE), first.await())
        assertEquals("still shown while it saves", ProfileBookcase(stackSeries = true), model.arranged.value)
        later.complete(Unit)
        assertEquals(Outcome.Saved, second.await())
        assertEquals(ProfileBookcase(stackSeries = true), model.arranged.value)
        assertEquals(ProfileBookcase(stackSeries = true), service.pageBookcase)
    }

    @Test fun `an answer about your bookcase that got lost is asked for`() = runBlocking {
        val model = yours()
        service.after = { if (it.startsWith("savePageBookcase")) throw offline }
        assertEquals("it had arrived", Outcome.Saved, model.arrange { it.grouped(GroupBy.Author) })
        assertEquals(GroupBy.Author, model.arranged.value?.arrange)
        service.before = { if (it == "pageBookcase") throw offline }
        assertEquals(Outcome.Failed(BookActions.OFFLINE), model.arrange { it.copy(stackSeries = true) })
        assertEquals("as last known", false, model.arranged.value?.stackSeries)
        // It was saved after all, so the next one takes it off again rather than thinking it's off.
        service.before = {}
        service.after = {}
        assertEquals(Outcome.Saved, model.arrange { it.copy(stackSeries = false) })
        assertEquals("""savePageBookcase {"bookcase_stack_series":false}""", sent.last())
        assertFalse(service.pageBookcase.stackSeries)
    }

    @Test fun `a page that comes meanwhile doesn't take your change off the screen`() = runBlocking {
        val model = yours()
        val gate = CompletableDeferred<Unit>()
        service.before = { if (it == "reading $ME") gate.await() }
        val again = async { model.load() }
        yield()
        val change = async { model.arrange { it.grouped(GroupBy.Author) } }
        yield()
        assertEquals(GroupBy.Author, model.arranged.value?.arrange)
        gate.complete(Unit)
        again.await()
        assertEquals(Outcome.Saved, change.await())
        assertEquals(GroupBy.Author, model.arranged.value?.arrange)
    }

    @Test fun `a private book of theirs goes at the next answer`() {
        val model = model().asks()
        service.anaShows { it.copy(books = it.books.filter { row -> row.id != "Emma" }) }
        model.asks()
        assertFalse(model.view.value!!.sections.any { section -> section.books.any { it.row.id == "Emma" } })
        assertFalse(kept()!!.reading!!.books.any { it.id == "Emma" })
    }

    @Test fun `somebody else who took that name doesn't get their books`() {
        model().asks()
        service.people = service.people.map { if (it.person.id == "ana") it.copy(person = Person("new", "ana_reads", "Somebody New")) else it }
        service.before = { if (it.startsWith("reading ")) throw BackendError(500, "500", "no") }
        val model = model().asks()
        assertEquals("new", model.page.value.who?.person?.id)
        assertNull(model.page.value.reading)
        assertNull(kept()!!.reading)
    }

    @Test fun `books that can't be asked stay, and say that they're old`() {
        val model = model().asks()
        service.before = { if (it.startsWith("reading ")) throw BackendError(null, "offline", "") }
        model.asks()
        assertEquals(5, model.page.value.reading?.books?.size)
        assertEquals(Old.Offline, model.page.value.old)
        service.before = {}
        model.asks()
        assertNull(model.page.value.old)
    }

    @Test fun `numbers of nobody's stay when only they fail, and go when there are none`() {
        val model = model().asks()
        service.before = { if (it.startsWith("numbersTeaser")) throw BackendError(500, "500", "no") }
        model.asks()
        assertEquals("Fantasy", model.page.value.numbers?.genres?.first()?.label)
        assertNull(model.page.value.old)
        service.before = {}
        service.teaser = null
        model.asks()
        assertNull(model.page.value.numbers)
    }

    // Their trophies

    private val worm = Trophy("bookworm", "milestones", listOf(1, 5, 10), value = 6.0, levels = listOf(1, 2), earnedAt = "2026-12-20T10:00:00Z")

    @Test fun `their trophies come with the page, and are kept with it`() {
        service.boards = mapOf("ana" to listOf(worm))
        assertEquals(listOf(worm), model().asks().page.value.trophies)
        val hold = CompletableDeferred<Unit>()
        service.before = { hold.await() }
        val model = model()
        main.launch { model.load() }
        assertEquals(listOf(worm), model.page.value.trophies)
        hold.complete(Unit)
    }

    @Test fun `trophies that can't be asked leave the page whole`() {
        service.boards = mapOf("ana" to listOf(worm))
        val model = model().asks()
        service.before = { if (it.startsWith("trophies")) throw BackendError(500, "500", "no") }
        model.asks()
        assertEquals(listOf(worm), model.page.value.trophies)
        assertNull(model.page.value.old)
        assertNull("never asked with an answer", main.kept(PersonModel(service, store, copies, ME, "leo_reads", { ZoneOffset.UTC }, EmptyCoroutineContext) { NOON }).asks().page.value.trophies)
    }

    @Test fun `once they share nothing their trophies go, from the copy too`() {
        service.boards = mapOf("ana" to listOf(worm))
        val model = model().asks()
        hides()
        service.asked.clear()
        model.asks()
        assertNull(model.page.value.trophies)
        assertNull(kept()!!.trophies)
        assertFalse("trophies ana" in service.asked)
    }

    @Test fun `the year is the one where you are`() {
        val model = main.kept(PersonModel(service, store, copies, ME, "ana_reads", { ZoneId.of("Pacific/Kiritimati") }, EmptyCoroutineContext) { NOON })
        model.asks()
        assertEquals(2027, service.readingYear)
    }

    // The page can be shown at any place on it

    @Test fun `it's settled once all was asked, and their books are laid out`() {
        val hold = CompletableDeferred<Unit>()
        service.before = { if (it.startsWith("reading")) hold.await() }
        val model = model()
        main.launch { model.load() }
        assertNotNull(model.page.value.who)
        assertFalse("their books are still to come", model.settled.value)
        hold.complete(Unit)
        assertTrue(model.settled.value)
        assertNotNull(model.view.value)
    }

    @Test fun `it isn't settled while their books are being laid out`() {
        val later = StandardTestDispatcher()
        val model = model(later).asks()
        assertNotNull(model.page.value.reading)
        val early = model.settled.value
        later.scheduler.runCurrent()
        assertFalse(early)
        assertNotNull(model.view.value)
        assertTrue(model.settled.value)
    }

    @Test fun `it isn't settled by what it knew a moment ago`() {
        // As on a phone, who gives way waits for the main thread's next turn, and everybody else goes on at once.
        val turns = ArrayDeque<Runnable>()
        Dispatchers.setMain(object : CoroutineDispatcher() {
            override fun isDispatchNeeded(context: CoroutineContext) = false
            override fun dispatch(context: CoroutineContext, block: Runnable) {
                turns += block
            }
        })
        fun takeTurns() {
            while (turns.isNotEmpty()) turns.removeFirst().run()
        }
        val later = StandardTestDispatcher()
        val model = model(later)
        takeTurns()
        model.asks()
        takeTurns()
        val early = model.settled.value
        later.scheduler.runCurrent()
        takeTurns()
        assertFalse(early)
        assertTrue(model.settled.value)
        assertNotNull(model.view.value)
    }

    @Test fun `it's settled too when nothing could be asked`() {
        service.before = { throw offline }
        assertTrue(model().asks().settled.value)
    }

    // Their guestbook

    private val lost = BackendError(504, "timeout", "")
    private val no = BackendError(500, "XX000", "no")
    private fun note(id: String, words: String, by: String?) = GuestbookNote(id, words, before(60), by?.let { if (it == ME) service.you else service.somebody(it) })
    private fun signed(vararg notes: GuestbookNote) {
        service.guestbooks = mapOf("ana" to notes.toList())
    }
    private fun fails(question: String, with: BackendError) {
        service.before = { if (it.startsWith(question)) throw with }
    }
    private fun said(notes: List<GuestbookNote>?) = notes?.map { it.body }

    @Test fun `the notes come with the page, and are kept with it`() {
        signed(note("n1", "Hello!", "leo"))
        val model = model()
        assertNull("nobody knows yet", model.page.value.notes)
        model.asks()
        assertEquals(listOf("Hello!"), said(model.page.value.notes))
        assertEquals(listOf("Hello!"), said(kept()!!.notes))
        val old = Json.encodeToString(PageCopy.serializer(), kept()!!.copy(notes = null))
        assertFalse("nothing new in it", "notes" in old)
        assertNull(Json.decodeFromString(PageCopy.serializer(), old).notes)
    }

    @Test fun `a friend who keeps their library has a guestbook all the same, with what you wrote`() {
        hides()
        signed(note("n1", "Hello!", "leo"), note("n2", "Read Emma.", ME))
        assertEquals(listOf("Read Emma."), said(model().asks().page.value.notes))
    }

    @Test fun `once they share nothing with you only your own notes stay, before anything else is asked`() {
        signed(note("n1", "Hello!", "leo"), note("n2", "Read Emma.", ME))
        model().asks()
        hides()
        fails("guestbook", offline)
        val model = model().asks()
        assertEquals(listOf("Read Emma."), said(model.page.value.notes))
        assertEquals(listOf("Read Emma."), said(kept()!!.notes))
        service.people = service.people.map { if (it.person.id == "ana") it.copy(person = Person("new", "ana_reads", "Somebody New")) else it }
        assertNull("they aren't on somebody else's page", model().asks().page.value.notes)
    }

    @Test fun `notes that can't be asked leave the rest, and the page says it's old`() {
        signed(note("n1", "Hello!", "leo"))
        fails("guestbook", offline)
        val model = model().asks()
        assertNull(model.page.value.notes)
        assertEquals(5, model.page.value.reading?.books?.size)
        assertEquals(Old.Offline, model.page.value.old)
        service.before = {}
        model.asks()
        fails("guestbook", offline)
        model.asks()
        assertEquals(listOf("Hello!"), said(model.page.value.notes))
        fails("reading ", no)
        signed(note("n3", "Newer", "leo"))
        model.asks()
        assertEquals("books that can't be asked leave the notes", listOf("Newer"), said(model.page.value.notes))
        assertEquals(Old.Failed, model.page.value.old)
        assertEquals(listOf("Newer"), said(kept()!!.notes))
    }

    @Test fun `a note goes up once, also when the answer gets lost`() = runBlocking {
        val model = model().asks()
        assertEquals(Outcome.Saved, model.sign("Read Emma."))
        assertEquals("it's there when that's said", listOf("Read Emma."), said(model.page.value.notes))
        service.after = { if (it == "signGuestbook") throw lost }
        assertEquals(Outcome.Saved, model.sign(" Read it now. "))
        assertEquals(1, service.asked.count { "Read it now." in it })
        // The same words from before aren't it.
        service.after = {}
        fails("signGuestbook", lost)
        assertEquals(Outcome.Failed("Couldn't post that note. Try again."), model.sign("Read Emma."))
    }

    @Test fun `when it can't be looked for either, the next try looks first`() = runBlocking {
        val model = model().asks()
        service.after = { if (it == "signGuestbook") throw lost }
        fails("guestbook", offline)
        assertEquals(Outcome.Failed("Couldn't post that note. Try again."), model.sign("Read Emma."))
        assertEquals("still nobody knows, so nothing is sent", Outcome.Failed(BookActions.OFFLINE), model.sign("Read Emma."))
        service.before = {}
        service.after = {}
        model.asks()
        assertEquals(Outcome.Saved, model.sign("Read Emma."))
        assertEquals(1, service.guestbooks.getValue("ana").size)
    }

    @Test fun `what the database says against a note is said`() = runBlocking {
        val model = model().asks()
        service.refusesNotes = "guestbook_rate_limit"
        assertEquals(Outcome.Failed("You've left a lot of notes today. Try again tomorrow."), model.sign("Read Emma."))
        fails("signGuestbook", offline)
        assertEquals(Outcome.Failed(BookActions.OFFLINE), model.sign("Read Emma."))
    }

    @Test fun `a note is taken down, and one that's gone already is too`() = runBlocking {
        signed(note("n1", "Oops", ME), note("n2", "Hm", "leo"))
        val model = model().asks()
        assertEquals(Outcome.Saved, model.removeNote("n1"))
        assertEquals(listOf("Hm"), said(model.page.value.notes))
        assertEquals(Outcome.Saved, model.removeNote("n1"))
        fails("removeNote", BackendError(404, BackendError.GONE, ""))
        assertEquals(Outcome.Failed("Couldn't remove that note. Try again."), model.removeNote("n2"))
        fails("removeNote", offline)
        assertEquals(Outcome.Failed(BookActions.OFFLINE), model.removeNote("n2"))
        service.before = {}
        service.after = { if (it == "removeNote") throw lost }
        assertEquals("the answer got lost", Outcome.Saved, model.removeNote("n2"))
    }

    @Test fun `a note on its way goes on when the page goes away, and what went wrong is told`() {
        for (refused in listOf(false, true)) {
            val model = model().asks()
            val hold = CompletableDeferred<Unit>()
            service.before = {
                if (it.startsWith("signGuestbook")) {
                    hold.await()
                    if (refused) throw offline
                }
            }
            model.viewModelScope.launch { model.sign("Read Emma.") }
            model.viewModelScope.cancel()
            hold.complete(Unit)
            assertEquals(listOf("Read Emma."), said(service.guestbooks.getValue("ana")))
            assertEquals(if (refused) BookActions.OFFLINE else null, notes.now.value?.text)
        }
    }

    @Test fun `once the database said yes the page shows it, or says it's old`() = runBlocking {
        signed(note("n1", "Oops", ME), note("n2", "Hm", "leo"))
        val model = model().asks()
        fails("guestbook", offline)
        assertEquals(Outcome.Saved, model.removeNote("n1"))
        assertEquals(listOf("Hm"), said(model.page.value.notes))
        assertEquals(listOf("Hm"), said(kept()!!.notes))
        assertEquals(Old.Offline, model.page.value.old)
        service.before = {}
        model.asks()
        assertNull(model.page.value.old)
        fails("guestbook", offline)
        assertEquals(Outcome.Saved, model.sign("Read Emma."))
        assertEquals("so nobody writes it again", Old.Offline, model.page.value.old)
    }

    @Test fun `a note can be reported`() = runBlocking {
        assertEquals(Outcome.Saved, model().asks().reportNote("n1", ReportReason.entries.first(), "  "))
        assertTrue("reportNote n1 ${ReportReason.entries.first().key} null" in service.asked)
    }

    @Test fun `notes of whoever you block go at once, from the copy too`() {
        signed(note("n1", "Hello!", "leo"), note("n2", "Read Emma.", ME))
        runBlocking { store.load() }
        val model = model().asks()
        fails("guestbook", offline)
        runBlocking { store.block(service.somebody("leo")) }
        assertEquals(listOf("Read Emma."), said(model.page.value.notes))
        assertEquals(listOf("Read Emma."), said(kept()!!.notes))
    }

    @Test fun `once they're blocked no copy is written`() {
        val hold = CompletableDeferred<Unit>()
        val model = model().asks()
        runBlocking { store.load() }
        service.before = { if (it.startsWith("reading ")) hold.await() }
        main.launch { model.load() }
        runBlocking { store.block(service.people[0].person) }
        assertNull(kept())
        hold.complete(Unit)
        main.after(1_000)
        assertNull(kept())
    }

    @Test fun `the colors of their covers are asked for by who they are, and not again`() {
        service.anaShows { it.copy(books = listOf(row("Dune", cover = "https://a/1.jpg"), row("Emma", cover = "https://a/2.jpg"))) }
        val model = model().asks()
        val red = SpinePalette("#440000", "#ffffff", "#ffffff")
        service.spines += SpineAnswer(mapOf("https://a/1.jpg" to red, "https://a/2.jpg" to red), 0)
        model.findColors()
        model.findColors()
        assertEquals(setOf("https://a/1.jpg", "https://a/2.jpg"), model.palettes.value.keys)
        assertEquals(1, service.asked.count { it == "spineColors of ana" })
    }

    @Test fun `folding is kept with the page, and goes with it`() {
        val model = model().asks()
        model.fold("reading")
        assertEquals(listOf("reading"), kept()!!.folded)
        assertTrue(model.view.value!!.sections.first { it.key == "reading" }.folded)
        assertEquals(listOf("reading"), model().asks().view.value!!.sections.filter { it.folded }.map { it.key })
        model.fold("reading")
        assertEquals(emptyList<String>(), kept()!!.folded)
    }

    @Test fun `what's open comes back after Android closed the app`() {
        val model = model().asks()
        model.openShelf("f")
        model.kind(BookKind.Comics)
        model.show(Layout.List)
        model.sort(ShelfOrder.Title)
        val again = model().apply { back(model.left()) }.asks()
        val view = again.view.value!!
        assertEquals(listOf("Favorites", BookKind.Comics, Layout.List, ShelfOrder.Title), listOf(view.shelf?.name, view.kind, view.layout, view.shelf?.order))
    }
}
