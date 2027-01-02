package live.bookworms.app.friends

import androidx.lifecycle.ViewModel
import androidx.lifecycle.viewModelScope
import java.time.Instant
import java.time.ZoneId
import kotlin.coroutines.CoroutineContext
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.async
import kotlinx.coroutines.awaitAll
import kotlinx.coroutines.coroutineScope
import kotlinx.coroutines.flow.Flow
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.SharingStarted
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.flow.combine
import kotlinx.coroutines.flow.distinctUntilChanged
import kotlinx.coroutines.flow.first
import kotlinx.coroutines.flow.map
import kotlinx.coroutines.flow.mapNotNull
import kotlinx.coroutines.flow.stateIn
import kotlinx.coroutines.flow.update
import kotlinx.coroutines.launch
import kotlinx.coroutines.sync.Mutex
import kotlinx.coroutines.sync.withLock
import kotlinx.coroutines.withContext
import kotlinx.serialization.Serializable
import kotlinx.serialization.json.Json
import live.bookworms.app.book.reported
import live.bookworms.app.data.Backend
import live.bookworms.app.data.BackendError
import live.bookworms.app.data.GuestbookNote
import live.bookworms.app.data.SavedCopies
import live.bookworms.app.data.Someone
import live.bookworms.app.data.TheirReading
import live.bookworms.app.data.changes
import live.bookworms.app.library.BookActions
import live.bookworms.app.library.ColorSearch
import live.bookworms.app.library.Layout
import live.bookworms.app.library.LibraryView
import live.bookworms.app.library.Old
import live.bookworms.app.library.Outcome
import live.bookworms.app.library.unlessOffline
import live.bookworms.rules.BookKind
import live.bookworms.rules.Guestbook
import live.bookworms.rules.NumbersTeaser
import live.bookworms.rules.Person
import live.bookworms.rules.PinChoice
import live.bookworms.rules.ProfileBookcase
import live.bookworms.rules.ReportReason
import live.bookworms.rules.ShelfOrder
import live.bookworms.rules.ShelfSection
import live.bookworms.rules.SpinePalette
import live.bookworms.rules.Trophy

/**
 * Somebody's page as it's known: [who] is null until then. [gone]: there's nobody by that name, or
 * nobody you may see. [met]: whose page it was, also when it's gone. Their [reading] is only there
 * while they let you see it, and their [numbers] once they've finished a book. The [notes] in their
 * guestbook are those you may read, and null until they were asked. So are their [trophies].
 */
data class KnownPerson(
    val who: Someone? = null, val gone: Boolean = false, val old: Old? = null, val met: Person? = who?.person,
    val reading: TheirReading? = null, val numbers: NumbersTeaser? = null, val notes: List<GuestbookNote>? = null,
    val trophies: List<Trophy>? = null,
)

/** What's kept on the phone of somebody's page, all in one place so that all of it goes at once. */
@Serializable
internal data class PageCopy(
    val who: Someone, val reading: TheirReading? = null, val numbers: NumbersTeaser? = null, /** The shelves you folded. */ val folded: List<String> = emptyList(),
    val notes: List<GuestbookNote>? = null, val trophies: List<Trophy>? = null,
)

/** Somebody's page, by their [username]. It opens with what this phone last saw of it. */
class PersonModel(
    private val backend: Backend, internal val store: FriendStore, private val copies: SavedCopies, private val userId: String, private val username: String,
    private val zone: () -> ZoneId = ZoneId::systemDefault, private val aside: CoroutineContext = Dispatchers.Default, internal val clock: () -> Instant = Instant::now,
) : ViewModel() {
    private val now = MutableStateFlow(KnownPerson())
    val page: StateFlow<KnownPerson> = now.asStateFlow()

    /** How to give them a book they want. */
    internal val gifts = Gifts(viewModelScope) { backend.gift(it, username) }

    private val look = MutableStateFlow(TheirLook())
    private val laid = MutableStateFlow<LibraryView?>(null)
    private val asked = MutableStateFlow(false)

    /** What [laid] was made of. */
    private val shown = MutableStateFlow<TheirReading?>(null)
    private val still = MutableStateFlow(false)

    /** All of the page was asked for since it opened, whatever came of it, and is laid out. Nothing above a place on it moves it away anymore. */
    val settled: StateFlow<Boolean> = still.asStateFlow()

    /** What you changed of how others see your bookcase and isn't saved yet, in turn. */
    private val changing = MutableStateFlow<List<(ProfileBookcase) -> ProfileBookcase>>(emptyList())

    /** An answer got lost, and how your bookcase stands couldn't be asked since. */
    private var inDoubt = false

    /** Their books on their shelves. Null until they're known, and when they aren't for you to see. */
    val view: StateFlow<LibraryView?> = laid.asStateFlow()

    private val colors = ColorSearch(viewModelScope, { backend.spineColors(now.value.who?.person?.id.others()) }, { now.value.reading?.books.orEmpty() })
    val palettes: StateFlow<Map<String, SpinePalette>> = colors.palettes

    private val copy = FriendStore.pageOf(username)

    /** One question at a time, so what you may see is never what you could see before. */
    private val turn = Mutex()

    init {
        viewModelScope.launch {
            val books = TheirBooks()
            combine(now.map { it.reading }.distinctUntilChanged(), changing, look) { reading, changes, look -> reading?.after(changes) to look }
                .collect { (reading, look) ->
                    laid.value = reading?.let { withContext(aside) { books.view(it, look) } }
                    shown.value = reading
                }
        }
        viewModelScope.launch {
            // Each says by itself that it changed, so what's compared is how they all stand now.
            combine(asked, now, shown) { _, _, _ -> }.first { asked.value && now.value.reading == shown.value }
            still.value = true
        }
        // Whoever you block is off the page at once, and out of its copy.
        viewModelScope.launch {
            store.lists.map { it?.blocked.orEmpty() }.distinctUntilChanged().collect {
                val had = now.value.notes
                val left = had?.unblocked()
                if (left == had) return@collect
                now.update { known -> known.copy(notes = left) }
                keep()
            }
        }
    }

    /** How their bookcase is arranged for others. On your own page a change shows before it's saved. */
    val arranged: StateFlow<ProfileBookcase?> = combine(now, changing) { known, changes -> known.reading?.after(changes)?.bookcase?.arranged }.stateIn(viewModelScope, SharingStarted.Eagerly, null)

    /** The groups others see that can come first. A change to them shows before it's saved. */
    val pins: Flow<List<PinChoice>> = combine(now.map { it.reading }.distinctUntilChanged(), changing) { reading, changes -> reading?.after(changes) }.mapNotNull { it }
        .map { reading -> withContext(aside) { reading.bookcase.arranged.choices(TheirBooks().view(reading, TheirLook()).sections.map { ShelfSection(it.key, it.title, emptyList()) }) } }

    private fun TheirReading.after(changes: List<(ProfileBookcase) -> ProfileBookcase>) =
        if (changes.isEmpty()) this else copy(bookcase = bookcase.arranged(changes.fold(bookcase.arranged) { at, change -> change(at) }))

    /** Changes how others see your bookcase. It shows at once, and goes back when it didn't save. */
    suspend fun arrange(change: (ProfileBookcase) -> ProfileBookcase): Outcome {
        changing.update { it + change }
        return store.outlasting {
            turn.withLock {
                try {
                    if (inDoubt) stands(backend.pageBookcase())
                    val had = now.value.reading?.bookcase?.arranged ?: return@withLock Outcome.Failed(BookActions.DIDNT_SAVE)
                    val next = change(had)
                    try {
                        backend.savePageBookcase(had, next)
                        stands(next)
                    } catch (e: BackendError) {
                        if (!e.isUnsure) throw e
                        inDoubt = true
                        val there = try {
                            backend.pageBookcase()
                        } catch (_: BackendError) {
                            throw e
                        }
                        stands(there)
                        if (there.changes(next).keys.any(had.changes(next)::contains)) throw e
                    }
                    Outcome.Saved
                } catch (e: BackendError) {
                    Outcome.Failed(if (e.isOffline) BookActions.OFFLINE else BookActions.DIDNT_SAVE)
                } finally {
                    changing.update { it - change }
                }
            }
        }
    }

    /** Your bookcase stands like this on your account. */
    private suspend fun stands(bookcase: ProfileBookcase) {
        inDoubt = false
        now.update { known -> known.copy(reading = known.reading?.let { it.copy(bookcase = it.bookcase.arranged(bookcase)) }) }
        keep()
    }

    /** Whether it's your own page. */
    fun isYours(person: Person): Boolean = person.id == userId

    /** Your own books are asked for as nobody else's. */
    private fun String?.others() = takeIf { it != userId }

    /** Each time the page comes up: what they let you see may have changed. */
    suspend fun load() = viewModelScope.launch {
        turn.withLock {
            if (now.value == KnownPerson()) {
                copies.read(userId, copy, PageCopy.serializer())?.let { last ->
                    look.update { it.copy(folded = last.folded) }
                    now.value = KnownPerson(last.who, reading = last.reading, numbers = last.numbers, notes = last.notes?.unblocked(), trophies = last.trophies)
                }
            }
            try {
                val fresh = backend.someone(username)
                if (fresh == null) {
                    now.update { KnownPerson(gone = true, met = it.met) }
                    copies.remove(userId, copy)
                    return@withLock
                }
                // What isn't shared anymore goes before anything else is asked.
                val same = now.value.takeIf { it.who?.person?.id == fresh.person.id }
                val seen = same?.takeIf { fresh.seesShelf }
                // Your own notes are always yours to read.
                now.value = KnownPerson(fresh, reading = seen?.reading, numbers = seen?.numbers, notes = seen?.notes ?: same?.notes?.filter { it.author?.id == userId }, trophies = seen?.trophies)
                keep()
                // One that fails leaves the other.
                val failed = coroutineScope {
                    listOf(async { failure { readNotes(fresh.person.id) } }, async { failure { if (fresh.seesShelf) read(fresh.person.id) } }).awaitAll()
                }
                failed.firstNotNullOfOrNull { it }?.let { throw it }
            } catch (e: BackendError) {
                old(e)
            } finally {
                asked.value = true
            }
        }
    }.join()

    private suspend fun failure(ask: suspend () -> Unit): BackendError? = try {
        ask()
        null
    } catch (e: BackendError) {
        e
    }

    private suspend fun readNotes(id: String) {
        val fresh = backend.guestbook(id)
        now.update { it.copy(notes = fresh.unblocked()) }
        keep()
    }

    private fun List<GuestbookNote>.unblocked(): List<GuestbookNote> {
        val blocked = store.lists.value?.blocked.orEmpty().mapTo(HashSet()) { it.id }
        return filter { it.author?.id !in blocked }
    }

    private suspend fun read(id: String) = coroutineScope {
        val here = zone()
        // The page is whole without these.
        val besides = listOf(
            async { failure { backend.numbersTeaser(here, id.others()).let { fresh -> now.update { it.copy(numbers = fresh) } } } },
            async { failure { backend.trophies(id).let { fresh -> now.update { it.copy(trophies = fresh) } } } },
        )
        val reading = backend.reading(id, clock().atZone(here).year, here)
        inDoubt = false
        now.update { it.copy(reading = reading) }
        keep()
        besides.awaitAll()
        keep()
    }

    /** Nothing is kept of somebody you're blocking. */
    private suspend fun keep() {
        val known = now.value
        val who = known.who ?: return
        if (store.standing(who.person.id) != Standing.Blocked) copies.write(userId, copy, PageCopy.serializer(), PageCopy(who, known.reading, known.numbers, look.value.folded, known.notes, known.trophies))
    }

    fun again() {
        viewModelScope.launch { load() }
    }

    suspend fun report(person: Person, reason: ReportReason, details: String): Outcome = reported { backend.report(person.id, reason, details) }

    // Their guestbook

    private val once = SaidOnce()

    /** The notes, asked again. Null when they can't be, or when there's nobody here. */
    private suspend fun notesNow(): List<GuestbookNote>? = turn.withLock {
        val id = now.value.who?.person?.id ?: return@withLock null
        if (failure { readNotes(id) } == null) now.value.notes else null
    }

    /** A change to them was saved. When they can't be asked now, the page says that it's old. */
    private suspend fun shows() = turn.withLock {
        val id = now.value.who?.person?.id ?: return@withLock
        failure { readNotes(id) }?.let(::old)
    }

    private fun old(e: BackendError) = now.update { it.copy(old = if (e.isOffline) Old.Offline else Old.Failed) }

    private fun List<GuestbookNote>.yours() = filter { it.author?.id == userId }.associate { it.id to it.body }

    /** Leaves a note. It's on the page once the database has it. */
    suspend fun sign(words: String): Outcome {
        val person = now.value.who?.person ?: return Outcome.Failed(Guestbook.error(""))
        val said = words.trim()
        return store.outlasting {
            val before = now.value.notes ?: notesNow().orEmpty()
            once.say(person.id, said, before.yours().keys, { notesNow()?.yours() }, { it.forReader ?: Guestbook.error("").unlessOffline(it) }) { backend.signGuestbook(person.id, said) }.also { if (it == Outcome.Saved) shows() else notesNow() }
        }
    }

    /** Takes a note down: one of yours, or anybody's on your page. */
    suspend fun removeNote(id: String): Outcome = store.outlasting {
        try {
            backend.removeNote(id)
            now.update { it.copy(notes = it.notes?.filterNot { note -> note.id == id }) }
            keep()
            shows()
            Outcome.Saved
        } catch (e: BackendError) {
            val gone = (e.isUnsure || e.code == BackendError.GONE) && notesNow()?.none { it.id == id } == true
            if (gone) Outcome.Saved else Outcome.Failed("Couldn't remove that note. Try again.".unlessOffline(e))
        }
    }

    suspend fun reportNote(id: String, reason: ReportReason, details: String): Outcome = reported { backend.reportNote(id, reason, details.trim().ifEmpty { null }) }

    /** Friends may see more, so the page is asked again. */
    suspend fun accept(person: Person): Outcome = store.accept(person).also { if (it == Outcome.Saved) load() }

    /** And others less. */
    suspend fun end(person: Person): Outcome = store.end(person).also { if (it == Outcome.Saved) load() }

    // How you look at their bookcase

    fun show(layout: Layout) = look.update { it.copy(layout = layout) }

    fun kind(kind: BookKind?) = look.update { it.copy(kind = kind) }

    fun openShelf(id: String?) = look.update { it.copy(shelf = id) }

    fun sort(order: ShelfOrder) = look.update { it.copy(order = order) }

    fun fold(key: String) {
        look.update { it.copy(folded = if (key in it.folded) it.folded - key else it.folded + key) }
        viewModelScope.launch { keep() }
    }

    fun findColors() = colors.find()

    /** What's open, for when Android closes the app. */
    fun left(): String = Json.encodeToString(look.value.run { Left(layout, kind, shelf, order) })

    fun back(left: String) {
        val was = Json.decodeFromString<Left>(left)
        look.update { it.copy(layout = was.layout, kind = was.kind, shelf = was.shelf, order = was.order) }
    }

    @Serializable
    private data class Left(val layout: Layout, val kind: BookKind?, val shelf: String?, val order: ShelfOrder)
}
