package live.bookworms.app.library

import java.io.File
import kotlinx.coroutines.CompletableDeferred
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.async
import kotlinx.coroutines.delay
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.launch
import kotlinx.coroutines.runBlocking
import kotlinx.coroutines.withTimeout
import live.bookworms.app.MainNow
import live.bookworms.app.data.BackendError
import live.bookworms.app.data.FakeBackend
import live.bookworms.app.data.ME
import live.bookworms.app.data.MyShelf
import live.bookworms.app.data.ShelfRow
import live.bookworms.app.data.copiesIn
import live.bookworms.rules.Person
import live.bookworms.rules.SharedShelf
import live.bookworms.rules.ShelfAudience
import live.bookworms.rules.ShelfViewer
import live.bookworms.rules.SpaceBook
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Rule
import org.junit.Test
import org.junit.rules.TemporaryFolder

/** The shelves you make yourself, and all that changes them. */
class MyShelvesTest {
    @get:Rule val main = MainNow()
    @get:Rule val folder = TemporaryFolder()

    private val service = FakeBackend().apply {
        books = listOf("a", "b", "c", "d").map { row("Book $it", id = it) }
        mine = listOf(MyShelf("s1", "Cozy", "For rain", listOf("a", "b")), MyShelf("s2", "Loaned", null, listOf("a")))
    }
    private val copies by lazy { copiesIn(File(folder.root, "copies")) }
    private val books = MutableStateFlow<List<ShelfRow>?>(null)
    private val notes = Notes()
    private fun store() = main.kept(MyShelves(service, books, { runCatching { service.library() }.onSuccess { books.value = it } }, copies, ME, notes))

    private val lost = BackendError(null, "offline", "")
    private val broken = BackendError(500, "", "")

    private fun opened(work: suspend CoroutineScope.(MyShelves) -> Unit) = runBlocking {
        books.value = service.books
        val store = store().apply { load() }
        until { store.all.value != null }
        service.asked.clear()
        work(store)
    }

    private suspend fun until(what: () -> Boolean) = withTimeout(2_000) { while (!what()) delay(5) }
    private fun MyShelves.named(name: String) = all.value!!.single { it.name == name }
    private fun MyShelves.on(name: String) = named(name).books
    private fun fails(part: String, error: BackendError) {
        service.before = { if (it.startsWith(part)) throw error }
    }
    private fun loses(part: String) {
        service.after = { if (it.startsWith(part)) throw lost }
    }

    @Test fun `last time's when there's no connection, and none is not what a failure looks like`() = runBlocking {
        service.before = { throw lost }
        assertNull(store().apply { load() }.all.value)
        service.before = {}
        store().load()
        service.before = { throw lost }
        val again = store().apply { load() }
        until { again.all.value?.map { it.name } == listOf("Cozy", "Loaned") }
    }

    @Test fun `a book shows on its shelf at once, and Undo takes off only what was put on`() = opened { store ->
        val answer = CompletableDeferred<Unit>()
        service.before = { if (it.startsWith("putOnShelf")) answer.await() }
        val cozy = store.named("Cozy")
        val putting = async { store.put(cozy, listOf("b", "c", "d"), tell = true) }
        until { store.on("Cozy") == listOf("c", "d", "a", "b") }
        assertEquals("a second tap does nothing", Outcome.Busy, store.put(cozy, listOf("b", "c", "d"), tell = true))
        answer.complete(Unit)
        assertEquals(Outcome.Saved, putting.await())
        assertEquals("only the new ones are sent", listOf("putOnShelf s1 c,d"), service.asked)
        assertEquals("Added 2 books to Cozy", notes.now.value?.text)
        notes.undo()
        until { service.asked.last() == "takeOffShelf s1 c,d" && store.on("Cozy") == listOf("a", "b") }
    }

    @Test fun `one book, on and off, with a way back each time`() = opened { store ->
        store.put(store.named("Loaned"), listOf("c"), tell = true)
        assertEquals("Added to Loaned", notes.now.value?.text)
        store.take(store.named("Loaned"), listOf("c", "d"), tell = true)
        assertEquals("Taken off Loaned", notes.now.value?.text)
        assertEquals(listOf("a"), store.on("Loaned"))
        notes.undo()
        until { store.on("Loaned") == listOf("c", "a") && service.mine[1].books == listOf("c", "a") }
        assertEquals(listOf("Cozy", "Loaned"), store.holding("a").map { it.name })
        assertEquals(listOf("Loaned"), store.holding("c").map { it.name })
    }

    @Test fun `Undo puts it back in its place`() = opened { store ->
        service.mine = listOf(MyShelf("s1", "Cozy", null, listOf("a", "b", "c")))
        store.load()
        store.take(store.named("Cozy"), listOf("b"), tell = true)
        notes.undo()
        until { store.on("Cozy") == listOf("a", "b", "c") && service.mine.single().books == listOf("a", "b", "c") }
    }

    @Test fun `it goes back with its note, also among books that moved since`() = opened { store ->
        service.mine = listOf(MyShelf("s1", "Cozy", null, listOf("a", "b", "c")))
        service.shelfPages = listOf(SharedShelf("s1", "Cozy", owner = service.you, viewer = ShelfViewer.Owner, count = 3))
        service.noteOnShelf("s1", "b", "So warm.")
        store.load()
        store.take(store.named("Cozy"), listOf("b"), tell = true, said = "Mort is off this shelf.")
        assertEquals("Mort is off this shelf.", notes.now.value?.text)
        store.arrange(store.named("Cozy"), listOf("c", "a"))
        service.asked.clear()
        notes.undo()
        until { service.asked.isNotEmpty() && service.mine.single().books.size == 3 }
        assertEquals("putBackOnShelf s1 b", service.asked.first())
        assertEquals("So warm.", service.sharedShelf("s1")!!.books.first { it.copyId == "b" }.note)
        until { store.on("Cozy") == service.mine.single().books }
    }

    @Test fun `without an answer to where they stood they go back all the same`() = opened { store ->
        service.mine = listOf(MyShelf("s1", "Cozy", null, listOf("a", "b", "c")))
        store.load()
        loses("take")
        store.take(store.named("Cozy"), listOf("b"), tell = true)
        service.after = {}
        notes.undo()
        until { store.on("Cozy") == listOf("a", "b", "c") && service.mine.single().books == listOf("a", "b", "c") }
    }

    @Test fun `those that left your library meanwhile don't keep the others off it`() = opened { store ->
        service.mine = listOf(MyShelf("s1", "Cozy", null, listOf("a", "b", "c")))
        store.load()
        store.take(store.named("Cozy"), listOf("a", "b"), tell = true)
        service.books = service.books.filter { it.id != "a" }
        notes.undo()
        until { service.mine.single().books.toSet() == setOf("b", "c") && store.on("Cozy").toSet() == setOf("b", "c") }
    }

    @Test fun `who sees a shelf shows at once, and goes back when it didn't save`() = opened { store ->
        val answer = CompletableDeferred<Unit>()
        service.before = {
            if (it.startsWith("changeAudience")) {
                answer.await()
                throw broken
            }
        }
        val saving = async { store.show("s1", ShelfAudience.Private) }
        until { store.named("Cozy").audience == "private" }
        answer.complete(Unit)
        assertEquals(Outcome.Failed(BookActions.DIDNT_SAVE), saving.await())
        assertEquals("library", store.named("Cozy").audience)
        service.before = {}
        loses("changeAudience")
        assertEquals("the answer got lost, not the change", Outcome.Saved, store.show("s1", ShelfAudience.Private))
        assertEquals("private", store.named("Cozy").audience)
        assertEquals("the name is as it was", "Cozy" to "For rain", service.mine[0].run { name to description })
    }

    @Test fun `a shelf's numbers show at once, and go back when they didn't save`() = opened { store ->
        val answer = CompletableDeferred<Unit>()
        service.before = {
            if (it.startsWith("numberShelf")) {
                answer.await()
                throw broken
            }
        }
        val saving = async { store.number("s1", true) }
        until { store.named("Cozy").numbered }
        answer.complete(Unit)
        assertEquals(Outcome.Failed(BookActions.DIDNT_SAVE), saving.await())
        assertEquals(false, store.named("Cozy").numbered)
        service.before = {}
        loses("numberShelf")
        assertEquals("the answer got lost, not the change", Outcome.Saved, store.number("s1", true))
        service.after = {}
        assertEquals(Outcome.Saved, store.number("s1", false))
        assertEquals(false, service.mine[0].numbered)
    }

    // A copy of somebody's

    private val beach get() = SharedShelf("theirs", "Cozy", owner = Person("ana", "ana", "Ana"), viewer = ShelfViewer.Friend, count = 1, books = listOf(SharedShelf.Entry(null, SpaceBook("book-a", "Book a"))))
    private fun copying(work: suspend CoroutineScope.(MyShelves) -> Unit) {
        service.shelfPages = listOf(beach)
        opened(work)
    }

    @Test fun `a copy of somebody's shelf stands among yours, with its books`() = copying { store ->
        var made: String? = null
        assertEquals(Outcome.Saved, store.copyOf("theirs", "Cozy") { made = it })
        val copy = store.named("Cozy (copy)")
        assertEquals(made, copy.id)
        assertEquals(listOf("a"), copy.books)
    }

    @Test fun `a copy whose answer got lost is found, by its name and by not having been there`() = copying { store ->
        loses("copyShelf")
        var made: String? = null
        assertEquals(Outcome.Saved, store.copyOf("theirs", "Cozy") { made = it })
        assertEquals(store.named("Cozy (copy)").id, made)
        assertEquals(1, service.asked.count { it == "copyShelf theirs" })
    }

    @Test fun `a copy that wasn't made isn't taken for a shelf of that name you had`() = copying { store ->
        fails("copyShelf", lost)
        var made: String? = null
        assertEquals(Outcome.Failed(BookActions.OFFLINE), store.copyOf("theirs", "Cozy") { made = it })
        assertNull(made)
    }

    @Test fun `when it can't be looked for either, the next try looks before it makes another`() = copying { store ->
        service.after = { if (it == "copyShelf") throw lost }
        service.before = { if (it == "shelves") throw lost }
        assertEquals(Outcome.Failed(BookActions.OFFLINE), store.copyOf("theirs", "Cozy") {})
        assertEquals("still nobody can say", Outcome.Failed(BookActions.OFFLINE), store.copyOf("theirs", "Cozy") {})
        service.before = {}
        service.after = {}
        var made: String? = null
        assertEquals(Outcome.Saved, store.copyOf("theirs", "Cozy") { made = it })
        assertEquals(1, service.asked.count { it == "copyShelf theirs" })
        assertEquals(store.named("Cozy (copy)").id, made)
        assertEquals("one more is what you asked for now", Outcome.Saved, store.copyOf("theirs", "Cozy") {})
        assertEquals(1, store.all.value!!.count { it.name == "Cozy (copy 2)" })
    }

    @Test fun `why there's no copy is said in words, and one that's gone says so`() = copying { store ->
        service.refusesShelves = "shelf_copy_name"
        assertEquals(Outcome.Failed("Rename one of your copies of this shelf first."), store.copyOf("theirs", "Cozy") {})
        service.refusesShelves = null
        service.shelfPages = emptyList()
        assertEquals(Outcome.Failed("That shelf isn't there anymore."), store.copyOf("theirs", "Cozy") {})
        fails("copyShelf", broken)
        assertEquals(Outcome.Failed("Couldn't save a copy. Try again."), store.copyOf("theirs", "Cozy") {})
    }

    @Test fun `a shelf's books in your order, at once, and back when it didn't save`() = opened { store ->
        val answer = CompletableDeferred<Unit>()
        service.before = {
            if (it.startsWith("orderBooks")) {
                answer.await()
                throw broken
            }
        }
        val saving = async { store.arrange(store.named("Cozy"), listOf("b", "a")) }
        until { store.on("Cozy") == listOf("b", "a") }
        answer.complete(Unit)
        assertEquals(Outcome.Failed(BookActions.DIDNT_SAVE), saving.await())
        assertEquals(listOf("a", "b"), store.on("Cozy"))
        service.before = {}
        loses("orderBooks")
        assertEquals("a lost answer is looked for", Outcome.Saved, store.arrange(store.named("Cozy"), listOf("b", "a")))
        assertEquals(listOf("b", "a"), store.on("Cozy"))
    }

    @Test fun `back to what's still being saved, it's the last change that stands`() = opened { store ->
        val answer = CompletableDeferred<Unit>()
        service.before = { answer.await() }
        val cozy = store.named("Cozy")
        val changes = listOf<Pair<suspend () -> Outcome, List<String>>>(
            suspend { store.arrange(cozy, listOf("b", "a")) } to listOf("b", "a"),
            suspend { store.arrange(cozy, listOf("a", "b")) } to listOf("a", "b"),
            suspend { store.arrange(cozy, listOf("b", "a")) } to listOf("b", "a"),
            suspend { store.put(cozy, listOf("c"), tell = false) } to listOf("c", "b", "a"),
            suspend { store.take(cozy, listOf("c"), tell = false) } to listOf("b", "a"),
            suspend { store.put(cozy, listOf("c"), tell = false) } to listOf("c", "b", "a"),
            suspend { store.take(cozy, listOf("c"), tell = false) } to listOf("b", "a"),
        ).map { (change, then) -> async { change() }.also { until { store.on("Cozy") == then } } }
        assertEquals("the same once more", Outcome.Busy, store.take(cozy, listOf("c"), tell = false))
        answer.complete(Unit)
        assertEquals(List(7) { Outcome.Saved }, changes.map { it.await() })
        assertEquals(listOf("b", "a"), service.mine.first().books)
    }

    @Test fun `those that stand there already ask nothing`() = opened { store ->
        assertEquals(Outcome.Saved, store.put(store.named("Cozy"), listOf("b", "a"), tell = true))
        assertEquals("Already on Cozy", notes.now.value?.text)
        assertNull(notes.now.value?.undo)
        assertEquals(Outcome.Saved, store.take(store.named("Cozy"), listOf("d"), tell = false))
        assertEquals(emptyList<String>(), service.asked)
    }

    @Test fun `one another device put there meanwhile isn't counted, nor taken off by Undo`() = opened { store ->
        service.mine = service.mine.map { it.copy(books = listOf("c") + it.books) }
        store.put(store.named("Cozy"), listOf("c", "d"), tell = true)
        assertEquals("Added 1 book to Cozy", notes.now.value?.text)
        notes.undo()
        until { service.asked.last() == "takeOffShelf s1 d" }
    }

    @Test fun `what didn't save goes back, and it says why`() = opened { store ->
        val before = store.all.value
        for ((error, words) in listOf(broken to BookActions.DIDNT_SAVE, lost to BookActions.OFFLINE)) {
            for (what in listOf("put", "take", "change", "remove", "order", "add")) fails(what, error).also {
                val cozy = store.named("Cozy")
                val outcome = when (what) {
                    "put" -> store.put(cozy, listOf("c"), tell = true)
                    "take" -> store.take(cozy, listOf("a"), tell = true)
                    "change" -> store.change(cozy.id, "Cosy", null)
                    "remove" -> store.remove(cozy.id)
                    "order" -> store.order(listOf("s2", "s1"))
                    else -> store.make("New")
                }
                assertEquals(what, Outcome.Failed(words), outcome)
                until { store.all.value == before }
            }
        }
        assertNull(notes.now.value)
    }

    @Test fun `a lost answer is looked up`() = opened { store ->
        for (part in listOf("put", "take", "change", "order", "remove", "add")) loses(part).also {
            val outcome = when (part) {
                "put" -> store.put(store.named("Cozy"), listOf("c", "d"), tell = true).also { assertEquals("Added 2 books to Cozy", notes.now.value?.text) }
                "take" -> store.take(store.named("Cozy"), listOf("a"), tell = true)
                "change" -> store.change(store.named("Cozy").id, "Cosy", null)
                "order" -> store.order(listOf("s2", "s1"))
                "remove" -> store.remove(store.named("Loaned").id)
                else -> store.make("New")
            }
            assertEquals(part, Outcome.Saved, outcome)
            when (part) {
                "put" -> until { store.on("Cozy") == listOf("c", "d", "a", "b") }
                "take" -> until { store.on("Cozy") == listOf("c", "d", "b") }
                "change" -> until { store.all.value!!.map { it.name to it.description } == listOf("Cosy" to null, "Loaned" to null) }
                "remove" -> until { store.all.value!!.map { it.name } == listOf("Cosy") }
                "order" -> until { store.all.value!!.map { it.id } == listOf("s2", "s1") }
                "add" -> until { store.all.value!!.map { it.name } == listOf("Cosy", "New") }
            }
        }
        assertEquals("not made twice", 1, service.asked.count { it.startsWith("addShelf") })
    }

    @Test fun `when no answer comes at all, trying again finds the shelf that got made`() = opened { store ->
        service.after = { if (it == "addShelf") throw lost }
        fails("shelves", lost)
        assertEquals(Outcome.Failed(BookActions.OFFLINE), store.make("Beach", listOf("c")))
        service.after = {}
        service.before = {}
        assertEquals(Outcome.Saved, store.make("beach", listOf("c"), tell = true))
        assertEquals(1, service.mine.count { it.name.equals("Beach", ignoreCase = true) })
        assertEquals(listOf("c"), service.mine.last().books)
        assertEquals("a name that's really taken still is", Outcome.Failed("You already have a shelf with that name."), store.make("beach"))
    }

    @Test fun `a name that's taken on another device shows whose it is`() = opened { store ->
        service.mine += MyShelf("s9", "Beach")
        assertEquals(Outcome.Failed("You already have a shelf with that name."), store.make("Beach", listOf("c")))
        until { store.all.value!!.any { it.id == "s9" } }
        assertEquals("nothing was put on it", emptyList<String>(), service.mine.last().books)
        service.mine += MyShelf("s10", "Winter")
        assertEquals(Outcome.Failed("You already have a shelf with that name."), store.change("s1", "Winter", null))
        until { store.all.value!!.any { it.id == "s10" } }
    }

    @Test fun `a book that's gone doesn't keep the others off, and isn't called a shelf`() = opened { store ->
        service.books = service.books.filter { it.id != "d" }
        assertEquals(Outcome.Saved, store.put(store.named("Loaned"), listOf("b", "c", "d"), tell = true))
        assertEquals(listOf("b", "c", "a"), service.mine[1].books)
        assertEquals("Added 2 books to Loaned", notes.now.value?.text)
        until { store.on("Loaned") == listOf("b", "c", "a") }

        service.books = service.books.filter { it.id != "c" }
        assertEquals(Outcome.Failed("This book isn't in your library anymore."), store.put(store.named("Cozy"), listOf("c"), tell = true))
        until { store.on("Cozy") == listOf("a", "b") }
        assertEquals("a new shelf gets those that are left", Outcome.Saved, store.make("Beach", listOf("b", "c"), tell = true))
        assertEquals(listOf("b"), service.mine.last().books)
    }

    @Test fun `when it can't be told what's gone, it says it didn't save`() = opened { store ->
        service.books = service.books.filter { it.id != "d" }
        fails("library", lost)
        assertEquals(Outcome.Failed(BookActions.DIDNT_SAVE), store.put(store.named("Loaned"), listOf("b", "d"), tell = true))
    }

    @Test fun `a new shelf, with the books that were picked for it`() = opened { store ->
        var made: MyShelf? = null
        assertEquals(Outcome.Saved, store.make("Beach", listOf("c", "d"), tell = true) { made = it })
        assertEquals("shelf-Beach", made?.id)
        until { store.on("Beach") == listOf("c", "d") }
        assertEquals("Added 2 books to Beach", notes.now.value?.text)
        notes.clear()
        store.make("Empty")
        assertNull("nothing to say of an empty one", notes.now.value)
    }

    @Test fun `a shelf that got made without its books says so`() = opened { store ->
        fails("putOnShelf", broken)
        assertEquals(Outcome.Saved, store.make("Beach", listOf("c"), tell = true))
        assertEquals("The shelf is made, but the books aren't on it yet. Pick it under “Add to shelf…”.", notes.now.value?.text)
        until { store.on("Beach").isEmpty() }
    }

    @Test fun `a taken name, a hundred shelves, and one that's gone`() = opened { store ->
        assertEquals(Outcome.Failed("You already have a shelf with that name."), store.make("cozy"))
        assertEquals(Outcome.Failed("You already have a shelf with that name."), store.change(store.named("Loaned").id, "Cozy", null))
        until { store.all.value!!.map { it.name } == listOf("Cozy", "Loaned") }
        fails("addShelf", BackendError(400, "P0001", "You can have up to 100 shelves."))
        assertEquals(Outcome.Failed("You can have up to 100 shelves."), store.make("New"))
        service.before = {}
        val cozy = store.named("Cozy")
        service.mine = service.mine.drop(1)
        assertEquals(Outcome.Failed("That shelf isn't there anymore."), store.put(cozy, listOf("c"), tell = true))
        until { store.all.value!!.map { it.name } == listOf("Loaned") }
        assertEquals(Outcome.Saved, store.remove(cozy.id))
    }

    @Test fun `one after the other, in the order you made them`() = opened { store ->
        val answer = CompletableDeferred<Unit>()
        service.before = { if (it.startsWith("putOnShelf")) answer.await() }
        val cozy = store.named("Cozy")
        val putting = async { store.put(cozy, listOf("c"), tell = false) }
        until { "c" in store.on("Cozy") }
        val taking = async { store.take(cozy, listOf("c"), tell = false) }
        until { "c" !in store.on("Cozy") }
        assertEquals(listOf("putOnShelf s1 c"), service.asked)
        answer.complete(Unit)
        assertEquals(listOf(Outcome.Saved, Outcome.Saved), listOf(putting.await(), taking.await()))
        assertEquals(listOf("putOnShelf s1 c", "takeOffShelf s1 c"), service.asked)
        until { store.on("Cozy") == listOf("a", "b") }
    }

    @Test fun `a load that answers late doesn't undo a change`() = opened { store ->
        val answer = CompletableDeferred<Unit>()
        service.after = { if (it == "shelves") answer.await() }
        val loading = launch { store.load() }
        until { "shelves" in service.asked }
        store.put(store.named("Loaned"), listOf("b"), tell = false)
        until { store.on("Loaned") == listOf("b", "a") }
        answer.complete(Unit)
        loading.join()
        until { service.asked.count { it == "shelves" } == 2 && store.on("Loaned") == listOf("b", "a") }
    }

    @Test fun `a book that left your library leaves the shelves`() = opened { store ->
        books.value = service.books.filter { it.id != "a" }
        until { store.on("Cozy") == listOf("b") && store.on("Loaned").isEmpty() }
        assertTrue(store.holding("a").isEmpty())
    }
}
