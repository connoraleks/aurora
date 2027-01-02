package live.bookworms.app.friends

import java.io.File
import kotlinx.coroutines.CompletableDeferred
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.CoroutineStart
import kotlinx.coroutines.async
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch
import kotlinx.coroutines.runBlocking
import kotlinx.coroutines.withTimeout
import kotlinx.coroutines.yield
import live.bookworms.app.MainNow
import live.bookworms.app.data.BackendError
import live.bookworms.app.data.Cheered
import live.bookworms.app.data.EarnedTrophy
import live.bookworms.app.data.FakeBackend
import live.bookworms.app.data.ME
import live.bookworms.app.data.Reply
import live.bookworms.app.data.ReviewCard
import live.bookworms.app.data.copiesIn
import live.bookworms.app.library.BookActions
import live.bookworms.app.library.Notes
import live.bookworms.app.library.Old
import live.bookworms.app.library.Outcome
import live.bookworms.rules.Cheer
import live.bookworms.rules.CheeredLog
import live.bookworms.rules.GivenCheer
import live.bookworms.rules.ReceivedCheer
import live.bookworms.rules.SharedShelf
import live.bookworms.rules.ShelfViewer
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Rule
import org.junit.Test
import org.junit.rules.TemporaryFolder

/** What friends do, what cheered you on, and what you say to it. */
class ActivityStoreTest {
    @get:Rule val main = MainNow()
    @get:Rule val folder = TemporaryFolder()

    private val service = FakeBackend().withActivity()
    private val copies by lazy { copiesIn(File(folder.root, "copies")) }
    private val notes = Notes()
    private var clock = NOON
    private lateinit var friends: FriendStore
    private fun store(): ActivityStore {
        friends = main.kept(FriendStore(service, copies, ME, notes) { clock })
        return main.kept(ActivityStore(service, friends, copies, ME, notes) { clock })
    }

    private val lost = BackendError(null, "offline", "")
    private val broken = BackendError(500, "", "")

    private fun opened(work: suspend CoroutineScope.(ActivityStore) -> Unit) = runBlocking {
        val store = store().apply { load(); loadHome() }
        service.asked.clear()
        work(store)
    }

    private suspend fun until(what: () -> Boolean) = withTimeout(2_000) { while (!what()) delay(5) }
    private fun person(id: String) = service.somebody(id)
    private fun fails(part: String, error: BackendError) {
        service.before = { if (it.startsWith(part)) throw error }
    }
    private fun asked(part: String) = service.asked.filter { it.startsWith(part) }

    private val ActivityStore.ids get() = feed.value!!.entries.map { it.id }
    private fun ActivityStore.review(id: String) = feed.value!!.entries.filterIsInstance<FeedEntry.Review>().single { it.card.id == id }.card
    private fun ActivityStore.log(id: Long) = feed.value!!.entries.filterIsInstance<FeedEntry.Progress>().single { it.log.id == id }.log
    private val mine = GivenCheer("fire", ME)
    private val whole = listOf("cheers-e:77", "review-r-ana", "quotes-q2", "log-8", "log-6", "review-r-leo", "cheers-r:mine")

    // The feed

    @Test fun `the newest first, a day's logs and quotes in one line, and a finish once`() = opened { store ->
        assertEquals(whole, store.ids)
        assertEquals(12.5, store.feed.value!!.entries.filterIsInstance<FeedEntry.Progress>().first().gain)
        assertEquals(2, store.feed.value!!.entries.filterIsInstance<FeedEntry.Quotes>().single().count)
        assertNull(store.feed.value!!.trouble)
        assertTrue(store.feed.value!!.whole)
    }

    @Test fun `nothing is known before the first answer`() {
        assertNull(store().feed.value)
    }

    @Test fun `last time's feed shows first`() = runBlocking {
        store().apply { load() }
        until { File(folder.root, "copies").walk().any { "activity" in it.name && it.extension == "json" } }
        val again = store()
        until { again.feed.value != null }
        assertEquals(whole, again.ids)
    }

    @Test fun `without a connection the last feed says it may be old`() = opened { store ->
        service.before = { throw lost }
        store.load(force = true)
        assertEquals(whole, store.ids)
        assertEquals(Old.Offline, store.feed.value!!.trouble)
    }

    @Test fun `without a connection and without a copy nothing says that it's quiet`() = runBlocking {
        service.before = { throw lost }
        val store = store().apply { load() }
        assertEquals(emptyList<String>(), store.ids)
        assertFalse(store.feed.value!!.whole)
        assertEquals(Old.Offline, store.feed.value!!.trouble)
    }

    private val stamp get() = EarnedTrophy(5, person("ana"), "bookworm", 3, 5, yearly = false, before(100), listOf(GivenCheer("clap", "leo")))
    private val ActivityStore.trophy get() = feed.value!!.entries.filterIsInstance<FeedEntry.Trophy>().singleOrNull()?.earned

    @Test fun `what a friend earned stands among the rest, and a cheer on it shows at once`() {
        service.feats = listOf(stamp)
        opened { store ->
            assertEquals(listOf("cheers-e:77", "review-r-ana", "quotes-q2", "trophy-5"), store.ids.take(4))
            val hold = CompletableDeferred<Unit>()
            service.before = {
                if (it.startsWith("cheer ")) {
                    hold.await()
                    throw broken
                }
            }
            store.cheer(Cheered.Trophy(5), Cheer.Fire, give = true)
            assertEquals(listOf("clap", "fire"), store.trophy!!.cheers.map { it.emoji })
            hold.complete(Unit)
            until { store.trophy!!.cheers.size == 1 }
            assertEquals("Couldn't send that cheer.", notes.now.value?.text)
        }
    }

    @Test fun `an answer about trophies from after a cheer decides`() {
        service.feats = listOf(stamp)
        opened { store ->
            store.cheer(Cheered.Trophy(5), Cheer.Fire, give = true)
            until { asked("cheer ").isNotEmpty() && service.feats.single().cheers.size == 2 }
            service.feats = listOf(stamp)
            store.load(force = true)
            assertEquals(1, store.trophy!!.cheers.size)
        }
    }

    @Test fun `whoever you block or unfriend goes with what they earned and gave for it`() {
        service.feats = listOf(stamp, stamp.copy(id = 6, user = person("leo"), cheers = emptyList()))
        opened { store ->
            assertEquals(Outcome.Saved, friends.block(person("leo")))
            assertEquals(5L, store.trophy!!.id)
            assertEquals(emptyList<GivenCheer>(), store.trophy!!.cheers)
            assertEquals(Outcome.Saved, friends.end(person("ana")))
            assertNull(store.trophy)
        }
    }

    @Test fun `a copy from before there were trophies still opens`() = runBlocking {
        store().apply { load() }
        fun copy() = File(folder.root, "copies").walk().single { "activity" in it.name && it.extension == "json" }
        until { runCatching { "trophies" in copy().readText() }.getOrDefault(false) }
        val old = Regex(""","trophies":\[]""").replace(copy().readText(), "")
        assertFalse("trophies" in old)
        copy().writeText(old)
        val again = store()
        until { again.feed.value != null }
        assertEquals(whole, again.ids)
        assertFalse("nobody asked what they earned", again.feed.value!!.whole)
    }

    @Test fun `a part that doesn't come keeps what it had, and the others are fresh`() = opened { store ->
        service.feats = listOf(stamp)
        service.shelfPages = listOf(cozy)
        store.load(force = true)
        for ((part, kept) in listOf("shelfFeed" to "shelf-cozy", "friendLogs" to "log-8", "reviewFeed" to "review-r-leo", "quoteSaves" to "quotes-q2", "trophyFeed" to "trophy-5", "cheersReceived" to "cheers-e:77")) {
            fails(part, broken)
            store.load(force = true)
            assertTrue(part, kept in store.ids)
            assertEquals(part, Old.Failed, store.feed.value!!.trouble)
        }
        service.before = {}
        store.load(force = true)
        assertNull(store.feed.value!!.trouble)
    }

    @Test fun `it asks again after ten seconds, or when you ask for it`() = opened { store ->
        store.load()
        assertEquals(emptyList<String>(), asked("reviewFeed"))
        clock = clock.plusSeconds(10)
        store.load()
        store.load(force = true)
        assertEquals(2, asked("reviewFeed").size)
    }

    @Test fun `what a new friend did stands there once they're your friend, without asking for it`() = opened { store ->
        service.reviewed = service.reviewed + ReviewCard("r-ines", person("ines"), SALT, "finished", before(5), finishedOn = "2026-12-31")
        val saved = CompletableDeferred<Unit>()
        service.before = { if (it.startsWith("acceptFriend")) saved.await() }
        val accepting = async { friends.accept(person("ines")) }
        until { asked("acceptFriend").isNotEmpty() }
        assertEquals("the database says no until it's saved", emptyList<String>(), asked("reviewFeed"))
        saved.complete(Unit)
        assertEquals(Outcome.Saved, accepting.await())
        until { "review-r-ines" in store.ids }
        assertEquals(1, asked("reviewFeed").size)
    }

    @Test fun `whoever you just turned down is no reason to ask again`() = opened { store ->
        assertEquals(Outcome.Saved, friends.end(person("ines")))
        assertEquals(Outcome.Saved, friends.end(person("leo")))
        delay(50)
        assertEquals(emptyList<String>(), asked("reviewFeed"))
        assertFalse("review-r-leo" in store.ids)
    }

    @Test fun `whoever you block goes at once, with their cheers, and out of the copy`() = opened { store ->
        assertEquals(Outcome.Saved, friends.block(person("leo")))
        assertEquals(listOf("review-r-ana", "quotes-q2", "log-8", "log-6", "cheers-r:mine"), store.ids)
        assertTrue(store.home.value.reading.isEmpty())
        until { File(folder.root, "copies").walk().filter { "activity" in it.name && it.extension == "json" }.none { "Leo Park" in it.readText() } }
    }

    @Test fun `what they said and gave under another friend's review goes too`() {
        service.replies = mapOf("r-ana" to listOf(Reply("a1", service.somebody("leo"), "First!", before(20))))
        opened { store ->
            fun card() = store.feed.value!!.entries.filterIsInstance<FeedEntry.Review>().single { it.card.id == "r-ana" }.card
            assertEquals("First!", card().last?.body)
            assertEquals(Outcome.Saved, friends.block(person("leo")))
            assertEquals(null, card().last)
            assertEquals(emptyList<GivenCheer>(), card().cheers)
            until { File(folder.root, "copies").walk().filter { "activity" in it.name && it.extension == "json" }.none { "First!" in it.readText() } }
        }
    }

    @Test fun `whoever isn't your friend anymore goes, and comes back when that didn't save`() = opened { store ->
        val hold = CompletableDeferred<Unit>()
        service.before = {
            if (it.startsWith("endFriendship")) {
                hold.await()
                throw broken
            }
        }
        val ending = async { friends.end(person("ana")) }
        until { asked("endFriendship").isNotEmpty() }
        assertEquals(listOf("cheers-e:77", "review-r-leo", "cheers-r:mine"), store.ids)
        hold.complete(Unit)
        assertTrue(ending.await() is Outcome.Failed)
        assertEquals(whole, store.ids)
    }

    // Cheers

    @Test fun `a cheer shows at once and stays`() = opened { store ->
        store.cheer(Cheered.Log(8), Cheer.Fire, give = true)
        store.cheer(Cheered.Review("r-ana"), Cheer.Fire, give = true)
        assertEquals(listOf(mine), store.log(8).cheers)
        assertEquals(listOf(GivenCheer("clap", "leo"), mine), store.review("r-ana").cheers)
        assertEquals(listOf("cheer log 8 fire true", "cheer review r-ana fire true"), asked("cheer "))
        store.load(force = true)
        assertEquals(listOf(mine), store.log(8).cheers)
        store.cheer(Cheered.Log(8), Cheer.Fire, give = false)
        assertEquals(emptyList<GivenCheer>(), store.log(8).cheers)
    }

    @Test fun `an answer from before a cheer was saved doesn't undo it, and one from after it decides`() = opened { store ->
        val hold = CompletableDeferred<Unit>()
        service.after = { if (it == "reviewFeed") hold.await() }
        val loading = launch { store.load(force = true) }
        until { asked("reviewFeed").isNotEmpty() }
        store.cheer(Cheered.Review("r-leo"), Cheer.Fire, give = true)
        hold.complete(Unit)
        loading.join()
        assertEquals(listOf(mine), store.review("r-leo").cheers)
        // Taken back on the website meanwhile.
        service.after = {}
        service.reviewed = service.reviewed.map { it.copy(cheers = emptyList()) }
        store.load(force = true)
        assertEquals(emptyList<GivenCheer>(), store.review("r-leo").cheers)
    }

    @Test fun `the last tap wins, one after the other`() = opened { store ->
        val hold = CompletableDeferred<Unit>()
        service.before = { if (it.startsWith("cheer ")) hold.await() }
        fun tap(give: Boolean) = store.cheer(Cheered.Log(8), Cheer.Fire, give)
        tap(true)
        tap(false)
        assertEquals(emptyList<GivenCheer>(), store.log(8).cheers)
        hold.complete(Unit)
        assertEquals(listOf("cheer log 8 fire true", "cheer log 8 fire false"), asked("cheer "))
        assertEquals(emptyList<GivenCheer>(), store.log(8).cheers)
    }

    @Test fun `give, take and give again before it was saved is one cheer`() = opened { store ->
        val hold = CompletableDeferred<Unit>()
        service.before = { if (it.startsWith("cheer ")) hold.await() }
        for (give in listOf(true, false, true)) store.cheer(Cheered.Log(8), Cheer.Fire, give)
        hold.complete(Unit)
        assertEquals(listOf("cheer log 8 fire true"), asked("cheer "))
        assertEquals(listOf(mine), store.log(8).cheers)
        assertEquals(listOf(mine), service.friendsLogs.first { it.id == 8L }.cheers)
    }

    @Test fun `two kinds at once are two cheers`() = opened { store ->
        for (kind in listOf(Cheer.Fire, Cheer.Party)) store.cheer(Cheered.Log(8), kind, give = true)
        assertEquals(setOf("fire", "party"), store.log(8).cheers.map { it.emoji }.toSet())
    }

    @Test fun `a cheer may earn you something once it's saved`() = opened { store ->
        var saves = 0
        val counting = launch(start = CoroutineStart.UNDISPATCHED) { notes.saves.collect { saves++ } }
        fails("cheer ", broken)
        store.cheer(Cheered.Log(8), Cheer.Fire, give = true)
        yield()
        assertEquals(0, saves)
        service.before = {}
        store.cheer(Cheered.Log(8), Cheer.Fire, give = true)
        until { saves == 1 }
        counting.cancel()
    }

    @Test fun `a cheer that isn't taken goes back and says so`() = opened { store ->
        fails("cheer ", BackendError(403, "42501", ""))
        store.cheer(Cheered.Log(8), Cheer.Fire, give = true)
        assertEquals(emptyList<GivenCheer>(), store.log(8).cheers)
        assertEquals("Couldn't send that cheer.", notes.now.value?.text)
        assertEquals("A refusal isn't asked twice", 1, asked("cheer ").size)
    }

    @Test fun `taking back one that you gave before stays given when it fails, and says when you're offline`() = opened { store ->
        store.cheer(Cheered.Log(8), Cheer.Fire, give = true)
        fails("cheer ", lost)
        store.cheer(Cheered.Log(8), Cheer.Fire, give = false)
        assertEquals(listOf(mine), store.log(8).cheers)
        assertEquals(BookActions.OFFLINE, notes.now.value?.text)
    }

    @Test fun `a cheer whose answer got lost is tried once more`() = opened { store ->
        var times = 0
        service.after = { if (it.startsWith("cheer ") && times++ == 0) throw lost }
        store.cheer(Cheered.Log(8), Cheer.Fire, give = true)
        assertEquals(2, asked("cheer ").size)
        assertEquals(listOf(mine), store.log(8).cheers)
        assertNull(notes.now.value)
    }

    // Home

    @Test fun `who reads now and who cheered you on`() = opened { store ->
        assertEquals(listOf("leo"), store.home.value.reading.map { it.person.id })
        assertEquals(listOf(Cheer.Fire, Cheer.Party), store.home.value.cheers.map { it.cheer })
    }

    @Test fun `cheers you put away on another device stay away, and newer ones show`() = opened { store ->
        service.clearedAt = before(30)
        store.loadHome()
        assertTrue(store.home.value.cheers.isEmpty())
        service.cheersGot = listOf(ReceivedCheer(person("ana"), Cheer.Clap, before(1), log = CheeredLog(77, 40.0, EMMA))) + service.cheersGot
        store.loadHome()
        assertEquals(listOf(Cheer.Clap), store.home.value.cheers.map { it.cheer })
        assertTrue("the feed has them all", "cheers-r:mine" in store.ids)
    }

    @Test fun `what can't be asked stays on Home as it was`() = opened { store ->
        for (part in listOf("readingNow", "cheersReceived", "cheersCleared")) {
            fails(part, broken)
            store.loadHome()
            assertEquals(part, 1 to 2, store.home.value.run { reading.size to cheers.size })
        }
    }

    @Test fun `putting your cheers away shows at once, and they come back when it didn't save`() = opened { store ->
        val hold = CompletableDeferred<Unit>()
        service.before = {
            if (it == "clearCheers") {
                hold.await()
                throw broken
            }
        }
        val clearing = async { store.clearCheers() }
        until { "clearCheers" in service.asked }
        assertTrue(store.home.value.cheers.isEmpty())
        hold.complete(Unit)
        assertEquals(Outcome.Failed(BookActions.DIDNT_SAVE), clearing.await())
        assertEquals(2, store.home.value.cheers.size)
        service.before = {}
        assertEquals(Outcome.Saved, store.clearCheers())
        service.before = { if (it == "cheersCleared") throw broken }
        store.loadHome()
        assertTrue("also by an answer that doesn't know yet", store.home.value.cheers.isEmpty())
    }

    // Answers

    @Test fun `a review with its replies brings the feed up to date`() = opened { store ->
        service.replies = mapOf("r-ana" to listOf(Reply("a1", person("leo"), "Twice!", before(5))))
        val thread = store.thread("r-ana")!!
        assertEquals(listOf("a1"), thread.replies.map { it.id })
        assertEquals(1, store.review("r-ana").replies)
        service.reviewed = service.reviewed.filter { it.id != "r-ana" }
        assertNull(store.thread("r-ana"))
        assertFalse("review-r-ana" in store.ids)
    }

    @Test fun `an answer goes up once`() = opened { store ->
        assertEquals(Outcome.Saved, store.answer("r-ana", "Me too.", emptySet()))
        assertEquals(listOf("Me too."), service.replies["r-ana"]!!.map { it.body })
    }

    @Test fun `an answer whose reply got lost is looked for before anything is said`() = opened { store ->
        service.after = { if (it.startsWith("answer") || it == "answer") throw lost }
        assertEquals(Outcome.Saved, store.answer("r-ana", "Me too. ", emptySet()))
        assertEquals(1, asked("answer ").size)
        fails("answer ", lost)
        assertEquals("the same words from before aren't it", Outcome.Failed(BookActions.OFFLINE), store.answer("r-ana", "Me too.", setOf("mine-0")))
    }

    @Test fun `when it can't be looked for either, the next try looks first`() = opened { store ->
        service.after = { if (it == "answer") throw lost }
        fails("review ", lost)
        assertEquals(Outcome.Failed(BookActions.OFFLINE), store.answer("r-ana", "Me too.", emptySet()))
        service.before = {}
        service.after = {}
        assertEquals("the page has it by now, among those that were there", Outcome.Saved, store.answer("r-ana", "Me too.", setOf("mine-0")))
        assertEquals(1, service.replies["r-ana"]!!.size)
    }

    @Test fun `what the database says against an answer is said`() = opened { store ->
        service.refusesReplies = "review_reply_rate_limit"
        assertEquals(Outcome.Failed("You've written a lot of replies today. Try again tomorrow."), store.answer("r-ana", "Me too.", emptySet()))
    }

    @Test fun `taking a reply down, once`() = opened { store ->
        service.replies = mapOf("r-ana" to listOf(Reply("a1", service.you, "Oops", before(5)), Reply("a2", person("leo"), "Hm", before(4))))
        assertEquals(Outcome.Saved, store.removeReply("r-ana", "a1"))
        assertEquals("gone already is gone", Outcome.Saved, store.removeReply("r-ana", "a1"))
        fails("removeReply", BackendError(404, BackendError.GONE, ""))
        assertEquals(Outcome.Failed("Couldn't remove that reply. Try again."), store.removeReply("r-ana", "a2"))
        fails("removeReply", lost)
        assertEquals(Outcome.Failed(BookActions.OFFLINE), store.removeReply("r-ana", "a2"))
    }

    // Shelves

    private val cozy get() = SharedShelf(
        "cozy", "Cozy for beginners", sharedAt = before(100), owner = person("ana"), viewer = ShelfViewer.Friend, count = 1, books = listOf(SharedShelf.Entry(null, ROADS, suggestedBy = person("leo"))),
        cheers = listOf(GivenCheer("clap", "leo")), replies = listOf(SharedShelf.Said("a1", person("leo"), "No Emma?", before(50))), canAnswer = true,
    )
    private val ActivityStore.shelf get() = feed.value!!.entries.filterIsInstance<FeedEntry.Shelf>().singleOrNull()?.shelf
    private fun shared(work: suspend CoroutineScope.(ActivityStore) -> Unit) {
        service.shelfPages = listOf(cozy)
        opened(work)
    }

    @Test fun `a shelf a friend shared stands among the rest, and a cheer on it shows at once`() = shared { store ->
        assertEquals(listOf("cheers-e:77", "review-r-ana", "quotes-q2", "shelf-cozy"), store.ids.take(4))
        assertEquals(1 to "No Emma?", store.shelf!!.run { replyCount to lastReply?.body })
        val hold = CompletableDeferred<Unit>()
        service.before = {
            if (it.startsWith("cheer ")) {
                hold.await()
                throw broken
            }
        }
        store.cheer(Cheered.Shelf("cozy"), Cheer.Fire, give = true)
        assertEquals(listOf("clap", "fire"), store.shelf!!.cheers.map { it.emoji })
        hold.complete(Unit)
        until { store.shelf!!.cheers.size == 1 }
        assertEquals("Couldn't send that cheer.", notes.now.value?.text)
    }

    @Test fun `an answer about a shelf from after a cheer decides`() = shared { store ->
        suspend fun cheered() {
            store.cheer(Cheered.Shelf("cozy"), Cheer.Fire, give = true)
            until { service.shelfPages.single().cheers.size == 2 }
            assertEquals(2, store.shelf!!.cheers.size)
            service.shelfPages = listOf(cozy)
        }
        cheered()
        store.load(force = true)
        assertEquals("the feed's", 1, store.shelf!!.cheers.size)
        cheered()
        store.shelf("cozy")
        assertEquals("its page's", 1, store.shelf!!.cheers.size)
    }

    @Test fun `a shelf goes with its friend, and what a blocked person did on one goes too, out of the copy as well`() = shared { store ->
        assertEquals(Outcome.Saved, friends.block(person("leo")))
        assertEquals(listOf(emptyList<GivenCheer>(), null, null), store.shelf!!.run { listOf(cheers, lastReply, books.single().suggestedBy) })
        until { File(folder.root, "copies").walk().filter { "activity" in it.name && it.extension == "json" }.none { "No Emma?" in it.readText() } }
        assertEquals(Outcome.Saved, friends.end(person("ana")))
        assertNull(store.shelf)
    }

    @Test fun `a copy from before there were shelves still opens`() = runBlocking {
        store().apply { load() }
        fun copy() = File(folder.root, "copies").walk().single { "activity" in it.name && it.extension == "json" }
        until { runCatching { "shelves" in copy().readText() }.getOrDefault(false) }
        val old = copy().readText().replace(""","shelves":[]""", "")
        assertFalse("shelves" in old)
        copy().writeText(old)
        val again = store()
        until { again.feed.value != null }
        assertEquals(whole, again.ids)
        assertFalse("nobody asked what they shared", again.feed.value!!.whole)
    }

    @Test fun `last time's shelves show first`() = runBlocking {
        service.shelfPages = listOf(cozy)
        store().apply { load() }
        until { File(folder.root, "copies").walk().any { "activity" in it.name && it.extension == "json" && runCatching { "Cozy" in it.readText() }.getOrDefault(false) } }
        val again = store()
        until { again.feed.value != null }
        assertEquals("No Emma?", again.shelf?.lastReply?.body)
    }

    @Test fun `opening a shelf brings its row up to date, and takes it away when it's gone`() = shared { store ->
        service.shelfPages = listOf(cozy.copy(name = "Cozier", replies = cozy.replies + SharedShelf.Said("a2", person("ana"), "It's coming", before(5))))
        val page = store.shelf("cozy")!!
        assertEquals(listOf("a1", "a2"), page.shelf.replies.map { it.id })
        assertEquals(listOf("Cozier", 2, emptyList<SharedShelf.Said>()), store.shelf!!.run { listOf(name, replyCount, replies) })
        fails("sharedShelf", lost)
        assertTrue(runCatching { store.shelf("cozy") }.exceptionOrNull() is BackendError)
        assertEquals("what can't be asked isn't gone", "Cozier", store.shelf!!.name)
        service.before = {}
        service.shelfPages = emptyList()
        assertNull(store.shelf("cozy"))
        assertNull(store.shelf)
    }

    @Test fun `a shelf nobody shared is no row`() = shared { store ->
        service.shelfPages += cozy.copy(id = "quiet", sharedAt = null)
        assertEquals("quiet", store.shelf("quiet")!!.shelf.id)
        assertEquals("cozy", store.shelf!!.id)
    }

    @Test fun `an answer under a shelf goes up once, also when the answer got lost`() = shared { store ->
        service.after = { if (it.startsWith("answerShelf")) throw lost }
        assertEquals(Outcome.Saved, store.answerShelf("cozy", "Emma isn't cozy. ", setOf("a1")))
        assertEquals(listOf("No Emma?", "Emma isn't cozy."), service.shelfPages.single().replies.map { it.body })
        fails("sharedShelf", lost)
        assertEquals(Outcome.Failed(BookActions.OFFLINE), store.answerShelf("cozy", "Not at all.", setOf("a1")))
        service.before = {}
        service.after = {}
        assertEquals("the page has it by now", Outcome.Saved, store.answerShelf("cozy", "Not at all.", setOf("a1", "said-3")))
        assertEquals(3, service.shelfPages.single().replies.size)
    }

    @Test fun `what the database says against a reply under a shelf is said`() = shared { store ->
        service.refusesShelves = "shelf_reply_rate_limit"
        assertEquals(Outcome.Failed("You've written a lot of replies today. Try again tomorrow."), store.answerShelf("cozy", "Me too.", emptySet()))
        service.refusesShelves = null
        fails("answerShelf", broken)
        assertEquals(Outcome.Failed("Couldn't post your reply. Try again."), store.answerShelf("cozy", "Me too.", emptySet()))
    }

    @Test fun `taking a reply under a shelf down, once`() = shared { store ->
        assertEquals(Outcome.Saved, store.removeShelfReply("cozy", "a1"))
        assertEquals("gone already is gone", Outcome.Saved, store.removeShelfReply("cozy", "a1"))
        service.shelfPages = listOf(cozy)
        fails("removeShelfReply", BackendError(404, BackendError.GONE, ""))
        assertEquals(Outcome.Failed("Couldn't remove that reply. Try again."), store.removeShelfReply("cozy", "a1"))
        fails("removeShelfReply", lost)
        assertEquals(Outcome.Failed(BookActions.OFFLINE), store.removeShelfReply("cozy", "a1"))
    }
}
