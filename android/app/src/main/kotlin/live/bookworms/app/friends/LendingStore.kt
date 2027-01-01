package live.bookworms.app.friends

import androidx.lifecycle.ViewModel
import androidx.lifecycle.viewModelScope
import java.time.Duration
import java.time.Instant
import kotlinx.coroutines.flow.Flow
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.SharingStarted
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.flow.combine
import kotlinx.coroutines.flow.conflate
import kotlinx.coroutines.flow.distinctUntilChanged
import kotlinx.coroutines.flow.drop
import kotlinx.coroutines.flow.filterNotNull
import kotlinx.coroutines.flow.map
import kotlinx.coroutines.flow.onStart
import kotlinx.coroutines.flow.stateIn
import kotlinx.coroutines.flow.update
import kotlinx.coroutines.launch
import kotlinx.coroutines.sync.Mutex
import kotlinx.coroutines.sync.withLock
import live.bookworms.app.data.BackendError
import live.bookworms.app.data.LendingBackend
import live.bookworms.app.library.Notes
import live.bookworms.app.library.Old
import live.bookworms.app.library.Outcome
import live.bookworms.app.library.outlasting
import live.bookworms.app.library.unlessOffline
import live.bookworms.rules.Borrowing
import live.bookworms.rules.CopyState
import live.bookworms.rules.FreeToSend
import live.bookworms.rules.FriendCopy
import live.bookworms.rules.FriendNotes
import live.bookworms.rules.Lending
import live.bookworms.rules.Loan
import live.bookworms.rules.LoanKind
import live.bookworms.rules.LoanLine
import live.bookworms.rules.LoanRequest
import live.bookworms.rules.MyCopy
import live.bookworms.rules.Waiter

/** What you lend, and what you have from friends or asked them for. Each is null until it's known, and maybe [old] when the last try to ask failed. */
data class KnownLoans(val lending: List<MyCopy>? = null, val borrowing: List<Borrowing>? = null, val old: Old? = null) {
    /** What's on that shelf of your Library. */
    fun knows(shelf: LoanKind): Boolean = when (shelf) { LoanKind.Lending -> lending != null; LoanKind.Borrowed -> borrowing != null }
}

/** What friends would lend you: everything, or the copies of one book. */
data class KnownShelf(val copies: List<FriendCopy>? = null, val old: Old? = null) {
    /** Null while it's asked what's on it. When that can't be asked, it still leads to the page. */
    val line: LoanLine? get() = when {
        copies != null -> Lending.row(copies)
        old == null -> null
        else -> Lending.row(emptyList()).copy(detail = if (old == Old.Offline) "Connect to see the shelf" else "Couldn't load the shelf")
    }
}

/** Free books you can send a friend. */
data class KnownFree(val books: List<FreeToSend>? = null, val old: Old? = null)

/**
 * The paper books friends lend each other, for every page that shows some of them, and the only thing that
 * changes them. Who has a copy, who waits for it and how far they are is the database's answer each time,
 * so nothing of it is kept on the phone and nothing shows before it's saved. When an answer gets lost the
 * loans are looked at, and what's so already is done.
 *
 * They're asked for again when your books change ([moves]) or your friends do. A book that came to you or
 * went back is in or out of your library, so that's [refresh]ed. Whoever you block is gone from all of it
 * from that moment on.
 */
class LendingStore(private val backend: LendingBackend, friends: FriendStore, val notes: Notes, moves: Flow<Unit>, private val refresh: suspend () -> Unit, private val now: () -> Instant = Instant::now) : ViewModel() {
    private val said = MutableStateFlow(KnownLoans())
    /** By the book they're copies of. All of it is under null. */
    private val saidOf = MutableStateFlow(emptyMap<String?, KnownShelf>())
    private val gratis = MutableStateFlow(KnownFree())
    private val blocked = friends.lists.filterNotNull().map { lists -> lists.blocked.mapTo(HashSet()) { it.id } }.onStart { emit(HashSet()) }

    val mine: StateFlow<KnownLoans> = combine(said, blocked) { all, blocked ->
        all.copy(lending = all.lending?.map { it.seen(blocked) }, borrowing = all.borrowing?.filter { it.owner?.id !in blocked })
    }.stateIn(viewModelScope, SharingStarted.Eagerly, KnownLoans())

    private val shelves: Flow<Map<String?, KnownShelf>> = combine(saidOf, blocked) { all, blocked ->
        all.mapValues { (_, one) -> one.copy(copies = one.copies?.filter { it.owner.id !in blocked }?.map { it.seen(blocked) }) }
    }

    /** Everything friends would lend. */
    val shelf: StateFlow<KnownShelf> = shelves.map { it[null] ?: KnownShelf() }.stateIn(viewModelScope, SharingStarted.Eagerly, KnownShelf())

    /** Their copies of each book that was asked about, by its id. */
    val offers: StateFlow<Map<String?, KnownShelf>> = shelves.map { it - null }.stateIn(viewModelScope, SharingStarted.Eagerly, emptyMap())

    val free: StateFlow<KnownFree> = gratis.asStateFlow()

    private fun MyCopy.seen(blocked: Set<String>) =
        copy(loan = loan?.run { if (person?.id in blocked) copy(person = null, percent = null) else this }, waiting = waiting.filter { it.person?.id !in blocked })

    private fun FriendCopy.seen(blocked: Set<String>): FriendCopy {
        val hidden = holder?.id in blocked
        return copy(holder = holder.takeUnless { hidden }, percent = percent.takeUnless { hidden }, waiting = waiting.map { if (it.person?.id in blocked) it.copy(person = null) else it })
    }

    // One question at a time. What was saved is laid over the answers in turn, so an older one never undoes it.
    private val turn = Mutex()
    private val askedAt = HashMap<Any?, Instant>()

    init {
        viewModelScope.launch {
            moves.conflate().collect {
                askedAt.clear()
                if (said.value.run { lending?.isNotEmpty() == true || borrowing?.isNotEmpty() == true }) load(force = true)
            }
        }
        viewModelScope.launch {
            friends.lists.filterNotNull().map { lists -> lists.friends.mapTo(HashSet()) { it.id } }.distinctUntilChanged().drop(1).conflate().collect {
                askedAt.clear()
                if (said.value != KnownLoans()) load(force = true)
                for (book in saidOf.value.keys) loadShelf(book, force = true)
            }
        }
    }

    private suspend fun turned(what: Any?, force: Boolean, ask: suspend () -> Boolean) = viewModelScope.launch {
        turn.withLock {
            if (!force && askedAt[what].let { it != null && Duration.between(it, now()) < FriendStore.GAP }) return@withLock
            val at = now()
            askedAt -= what
            if (ask()) askedAt[what] = at
        }
    }.join()

    /** Yours and what you borrow. Not again when they were just asked, unless [force]. What can't be asked stays as it was. */
    suspend fun load(force: Boolean = false) = turned(MINE, force, ::askMine)

    suspend fun loadShelf(force: Boolean = false) = loadShelf(null, force)

    /** The copies of one book, in any edition. */
    suspend fun loadOffers(bookId: String, force: Boolean = false) = loadShelf(bookId, force)

    private suspend fun loadShelf(bookId: String?, force: Boolean) = turned(bookId, force) { askShelf(bookId) }

    suspend fun loadFree(force: Boolean = false) = turned(FREE, force) {
        try {
            gratis.value = KnownFree(backend.freeToShare())
            true
        } catch (e: BackendError) {
            gratis.update { it.copy(old = e.old()) }
            false
        }
    }

    private suspend fun askMine(): Boolean {
        var old: Old? = null
        suspend fun <T> heard(ask: suspend () -> T): T? = try {
            ask()
        } catch (e: BackendError) {
            old = e.old()
            null
        }
        val lending = heard { backend.myLending() }
        val borrowing = heard { backend.myBorrowing() }
        place { KnownLoans(lending ?: it.lending, borrowing ?: it.borrowing, old) }
        return old == null
    }

    /** Your library is asked again when a friend's book came or went. */
    private fun place(becomes: (KnownLoans) -> KnownLoans) {
        fun KnownLoans.here() = borrowing?.filter { it.lent }?.mapTo(HashSet()) { it.id }
        val before = said.value.here()
        said.update(becomes)
        if (before != null && before != said.value.here()) viewModelScope.launch { refresh() }
    }

    private suspend fun askShelf(bookId: String?): Boolean = try {
        val copies = backend.friendsLending(bookId)
        saidOf.update { it + (bookId to KnownShelf(copies)) }
        true
    } catch (e: BackendError) {
        saidOf.update { it + (bookId to (it[bookId] ?: KnownShelf()).copy(old = e.old())) }
        false
    }

    private fun BackendError.old() = if (isOffline) Old.Offline else Old.Failed
    private fun BackendError.why() = forReader ?: FriendNotes.says("").unlessOffline(this)

    // Yours

    private fun yours(copyId: String) = said.value.lending?.find { it.copyId == copyId }
    private fun lentAs(loanId: String) = said.value.lending?.find { it.loan?.id == loanId }
    private fun held(id: String) = said.value.borrowing?.find { it.id == id }
    private fun KnownLoans.with(copyId: String, becomes: (MyCopy) -> MyCopy?) = copy(lending = lending?.mapNotNull { if (it.copyId == copyId) becomes(it) else it })

    /** Puts a copy on the lending shelf or changes how it's lent, or takes it [on] no more, and with it whoever waits. No [days] is no date. */
    suspend fun lend(copyId: String, on: Boolean, days: Int?, note: String?): Outcome {
        val words = note.tidy()
        return change(
            copyId, { if (on) yours(copyId).let { it?.on == true && it.remindDays == days && it.note == words } else yours(copyId)?.on != true },
            { all -> all.with(copyId) { if (on) it.copy(on = true, remindDays = days, note = words) else it.copy(on = false, kept = false, waiting = emptyList()).takeIf { off -> off.loan != null } } },
        ) { backend.setLending(copyId, on, days, words) }
    }

    /** You're done with it yourself, so friends can ask for it again. */
    suspend fun ready(copyId: String): Outcome = change(copyId, { yours(copyId)?.kept == false }, { all -> all.with(copyId) { it.copy(kept = false) } }) { backend.readyToLend(copyId) }

    /** Lends it to who asked, or says not now, which can be taken back. */
    suspend fun answer(request: LoanRequest, yes: Boolean): Outcome {
        val copyId = said.value.lending?.find { copy -> copy.waiting.any { it.id == request.id } }?.copyId
        var told = false
        fun waits() = said.value.lending.orEmpty().any { copy -> copy.waiting.any { it.id == request.id } }
        return change(
            copyId ?: request.id, { if (yes) lentAs(request.id) != null else !waits() },
            { all ->
                if (copyId == null) return@change all
                all.with(copyId) {
                    val left = it.waiting.filter { one -> one.id != request.id }
                    if (yes) it.copy(waiting = left, kept = false, loan = Loan(request.id, request.person, null, false, null)) else it.copy(waiting = left)
                }
            },
        ) {
            try {
                backend.answerLoan(request.id, yes)
                told = true
            } catch (e: BackendError) {
                told = e.isUnsure
                throw e
            }
        }.also { if (it == Outcome.Saved && told && !yes) notes.show(Lending.SAID_NOT_NOW) { viewModelScope.launch { ask(request, copyId ?: request.id) } } }
    }

    /** Puts them back where they were in line. Nothing is open anymore that could say it failed. */
    private suspend fun ask(request: LoanRequest, copyId: String) {
        val back = change(
            copyId, { yours(copyId)?.waiting?.any { it.id == request.id } == true },
            { all -> all.with(copyId) { it.copy(waiting = (it.waiting + request).sortedBy { one -> one.askedAt }) } },
        ) { backend.undoNotNow(request.id) }
        if (back is Outcome.Failed) notes.show(back.words)
    }

    /** Asks who has it to bring it back. They hear of it once. */
    suspend fun askBack(loanId: String, note: String?): Outcome = lentAs(loanId)?.copyId.let { copyId ->
        change(
            copyId ?: loanId, { lentAs(loanId)?.loan?.askedBack == true },
            { all -> if (copyId == null) all else all.with(copyId) { it.copy(kept = it.on, loan = it.loan?.copy(askedBack = true)) } },
        ) { backend.askForBack(loanId, note.tidy()) }
    }

    /** It's back where it belongs: yours, or a friend's. */
    suspend fun back(loanId: String): Outcome {
        val copyId = lentAs(loanId)?.copyId ?: held(loanId)?.copyId
        return change(
            copyId ?: loanId, { lentAs(loanId) == null && held(loanId) == null },
            { all -> all.copy(lending = all.lending?.mapNotNull { if (it.loan?.id == loanId) it.copy(loan = null).takeIf { home -> home.on } else it }, borrowing = all.borrowing?.filter { it.id != loanId }) },
            { copy: FriendCopy -> if (copy.copyId == copyId) copy.copy(state = if (held(loanId)?.askedBack == true) CopyState.Kept else CopyState.Home, withMe = false, dueOn = null) else copy }.takeIf { lentAs(loanId) == null },
        ) { backend.returnLoan(loanId) }
    }

    // A friend's

    /** Two more weeks with a friend's book. Which day that is, the database says. */
    suspend fun longer(loanId: String): Outcome {
        val before = held(loanId)
        return change(before?.copyId ?: loanId, { held(loanId)?.dueOn.orEmpty() > before?.dueOn.orEmpty() }, { it }, { it }) { backend.keepLonger(loanId) }
    }

    /** Asks a friend for their copy, or joins its waitlist. */
    suspend fun ask(copyId: String, message: String?): Outcome {
        var request = ""
        val copy = saidOf.value.values.firstNotNullOfOrNull { shelf -> shelf.copies?.find { it.copyId == copyId } }
        fun waits() = said.value.borrowing?.any { it.copyId == copyId } == true
        return change(
            copyId, ::waits,
            { all -> if (copy == null) all else all.copy(borrowing = all.borrowing?.plus(Borrowing(request, false, copyId, copy.owner, copy.book))) },
            { if (it.copyId == copyId) it.copy(myRequest = request, waiting = it.waiting + Waiter(null, true, now().toString())) else it },
        ) { request = backend.askToBorrow(copyId, message.tidy()) }
    }

    /** Takes your request back, or leaves the waitlist. */
    suspend fun cancel(requestId: String): Outcome = change(
        held(requestId)?.copyId ?: requestId, { held(requestId)?.lent != false },
        { all -> all.copy(borrowing = all.borrowing?.filter { it.id != requestId || it.lent }) },
        { copy -> if (copy.myRequest == requestId) copy.copy(myRequest = null, waiting = copy.waiting.filter { !it.me }) else copy },
    ) { backend.cancelLoan(requestId) }

    private fun String?.tidy() = this?.trim()?.ifEmpty { null }

    private val busy = mutableSetOf<String>()

    /**
     * One change at a time to each copy. It [becomes] that also when nothing can be asked after it, and on the
     * shelf when it's a friend's copy ([onShelf]). After a no it's looked at, and it's done when it [isSo] already.
     */
    private suspend fun change(
        copyId: String, isSo: () -> Boolean, becomes: (KnownLoans) -> KnownLoans, onShelf: ((FriendCopy) -> FriendCopy)? = null, work: suspend () -> Unit,
    ): Outcome {
        if (!busy.add(copyId)) return Outcome.Busy
        return viewModelScope.outlasting(notes) {
            try {
                val no = try {
                    work()
                    null
                } catch (e: BackendError) {
                    e
                }
                turn.withLock {
                    if (no == null) {
                        // The shelf first: it can depend on what you had.
                        if (onShelf != null) saidOf.update { all -> all.mapValues { (_, one) -> one.copy(copies = one.copies?.map(onShelf)) } }
                        place(becomes)
                    }
                    val heard = askMine()
                    if (onShelf != null) for ((book, one) in saidOf.value) if (book == null || one.copies?.any { it.copyId == copyId } == true) askShelf(book)
                    if (no == null || heard && isSo()) Outcome.Saved else Outcome.Failed(no.why())
                }
            } finally {
                busy -= copyId
            }
        }
    }

    private companion object {
        /** What was asked, beside the book of some copies. */
        val MINE = Any()
        val FREE = Any()
    }
}
