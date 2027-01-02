package live.bookworms.app.friends

import androidx.lifecycle.ViewModel
import androidx.lifecycle.viewModelScope
import java.time.Duration
import java.time.Instant
import java.time.ZoneId
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Job
import kotlinx.coroutines.async
import kotlinx.coroutines.coroutineScope
import kotlinx.coroutines.flow.MutableSharedFlow
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.SharedFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asSharedFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.flow.filterNotNull
import kotlinx.coroutines.launch
import kotlinx.coroutines.sync.Mutex
import kotlinx.coroutines.sync.withLock
import kotlinx.serialization.Serializable
import live.bookworms.app.data.Backend
import live.bookworms.app.data.BackendError
import live.bookworms.app.data.Cheered
import live.bookworms.app.data.EarnedTrophy
import live.bookworms.app.data.FriendLog
import live.bookworms.app.data.QuoteSave
import live.bookworms.app.data.ReadingNow
import live.bookworms.app.data.Reply
import live.bookworms.app.data.ReviewCard
import live.bookworms.app.data.SavedCopies
import live.bookworms.app.library.BookActions
import live.bookworms.app.library.Notes
import live.bookworms.app.library.Old
import live.bookworms.app.library.Outcome
import live.bookworms.app.library.outlasting
import live.bookworms.app.library.twice
import live.bookworms.app.library.unlessOffline
import live.bookworms.rules.Activity
import live.bookworms.rules.Cheer
import live.bookworms.rules.Cheers
import live.bookworms.rules.Days
import live.bookworms.rules.FriendBook
import live.bookworms.rules.GivenCheer
import live.bookworms.rules.Person
import live.bookworms.rules.ReceivedCheer
import live.bookworms.rules.Reviews
import live.bookworms.rules.SharedShelf
import live.bookworms.rules.SharedShelves
import live.bookworms.rules.ShelfViewer

/** One line of what friends do, or of who cheered you on. */
sealed interface FeedEntry {
    val id: String

    /** As the database writes it. */
    val at: String

    /** Where [person] got to that day, and how far they came by it. */
    data class Progress(val person: Person, val log: FriendLog, val gain: Double?) : FeedEntry {
        override val id get() = "log-${log.id}"
        override val at get() = log.at
    }

    data class Review(val card: ReviewCard) : FeedEntry {
        override val id get() = "review-${card.id}"
        override val at get() = card.at
    }

    /** The quotes [person] saved from a book that day. */
    data class Quotes(val person: Person, val book: FriendBook, val count: Int, override val at: String, override val id: String) : FeedEntry

    data class Trophy(val earned: EarnedTrophy) : FeedEntry {
        override val id get() = "trophy-${earned.id}"
        override val at get() = earned.at
    }

    /** A shelf a friend shared, with its first books. */
    data class Shelf(val shelf: SharedShelf) : FeedEntry {
        override val id get() = "shelf-${shelf.id}"
        override val at get() = shelf.sharedAt.orEmpty()
    }

    data class Cheered(val group: Cheers.Group) : FeedEntry {
        override val id get() = "$CHEERS${group.key}"
        override val at get() = group.latest.at
    }

    companion object {
        /** What the lines about cheers you got begin their ids with. */
        const val CHEERS = "cheers-"
    }
}

/** [whole]: every part of it has been asked, so what isn't there didn't happen. */
data class Feed(val entries: List<FeedEntry>, val trouble: Old? = null, val whole: Boolean = true)

/** What Home says of others: who has a book open, and who cheered you on since you last put that away. The newest first. Not all of them are your [friends]. */
data class HomeNews(val reading: List<ReadingNow> = emptyList(), val cheers: List<ReceivedCheer> = emptyList(), val friends: Set<String> = emptySet())

/** Without anything of whoever is [blocked]. */
internal fun ReviewCard.without(blocked: Set<String>) = copy(cheers = cheers.without(blocked), last = last?.takeIf { it.authorId !in blocked })
private fun List<GivenCheer>.without(blocked: Set<String>) = filter { it.from !in blocked }

/** A review with what's under it, asked for [at] that time (Ticks). */
class Thread(val card: ReviewCard, val replies: List<Reply>, val at: Long)

/** A shelf's page, asked for [at] that time (Ticks). */
class ShelfThread(val shelf: SharedShelf, val at: Long)

/**
 * What friends do, for every page, and the only thing that changes it: the feed, Home's two
 * places, and the cheers and answers you give. A cheer shows at once, on every page. A cheer or an
 * answer goes on when the page that sent it goes away, and ends when you sign out.
 */
class ActivityStore(
    private val backend: Backend,
    private val friends: FriendStore,
    private val copies: SavedCopies,
    val userId: String,
    private val notes: Notes,
    private val zone: () -> ZoneId = ZoneId::systemDefault,
    private val now: () -> Instant = Instant::now,
) : ViewModel() {
    /** A day's last log of a friend in a book. */
    @Serializable
    private data class Day(val log: FriendLog, val gain: Double?)

    @Serializable
    private data class Saves(val last: QuoteSave, val count: Int)

    /** What's kept on the phone. A part is null until it was asked. */
    @Serializable
    private data class Known(val days: List<Day>? = null, val reviews: List<ReviewCard>? = null, val quotes: List<Saves>? = null, val cheers: List<ReceivedCheer>? = null, val trophies: List<EarnedTrophy>? = null, val shelves: List<SharedShelf>? = null) {
        val isWhole get() = days != null && reviews != null && quotes != null && cheers != null && trophies != null && shelves != null
    }

    private var known: Known? = null

    /** When its logs, trophies, reviews and shelves were asked for, and those reviews and shelves that were asked for again since. Before any question for the copy. */
    private var logsAt = 0L
    private var trophiesAt = 0L
    private var reviewsAt = 0L
    private var shelvesAt = 0L
    private val asked = HashMap<String, Long>()
    private val shelvesAsked = HashMap<String, Long>()

    private var trouble: Old? = null
    private var kept: Known? = null
    private var writing: Job? = null

    private val drawn = MutableStateFlow<Feed?>(null)

    /** Null until something is known. */
    val feed: StateFlow<Feed?> = drawn.asStateFlow()

    private var reading = emptyList<ReadingNow>()
    private var cheers = emptyList<ReceivedCheer>()

    /** Cheers up to here are put away, on any device, or by the tap that's being saved. */
    private var cleared: Instant? = null
    private var tapped: Instant? = null
    private val news = MutableStateFlow(HomeNews())
    val home: StateFlow<HomeNews> = news.asStateFlow()

    private val away = MutableSharedFlow<Unit>(extraBufferCapacity = 1)

    /** Each time you put the cheers on Home away. Their news is read with that. */
    val cheersPutAway: SharedFlow<Unit> = away.asSharedFlow()

    private val laid = MutableStateFlow(Cheering(userId))

    /** What you gave and took back, to lay over whatever a page asked for itself. */
    val cheering: StateFlow<Cheering> = laid.asStateFlow()

    /** One question at a time, so an older answer never comes in after a newer one. */
    private val turn = Mutex()
    private val homeTurn = Mutex()
    private var loadedAt: Instant? = null

    /** Whose doings were asked for, the last time. */
    private var askedOf: Set<String>? = null

    private val fromLastTime = viewModelScope.launch {
        copies.read(userId, COPY, Known.serializer())?.let {
            if (known == null) {
                known = it
                kept = it
                draw()
            }
        }
    }

    init {
        // Whoever isn't your friend anymore goes with everything of theirs.
        viewModelScope.launch {
            friends.lists.filterNotNull().collect {
                draw()
                drawHome()
            }
        }
        // Somebody who just became one is asked for at once: the page stays open while you accept them.
        viewModelScope.launch {
            fun isNew(ids: Set<String>) = askedOf?.containsAll(ids) == false
            friends.saved.collect { ids -> if (isNew(ids)) turn.withLock { if (isNew(ids)) ask(force = false) } }
        }
    }

    // Asking

    /** Not again when it was just asked, unless [force]. What can't be asked stays as it was. */
    suspend fun load(force: Boolean = false) = viewModelScope.launch {
        fromLastTime.join()
        turn.withLock {
            val last = loadedAt
            if (force || last == null || Duration.between(last, now()) >= FriendStore.GAP) ask(force)
        }
    }.join()

    private suspend fun ask(force: Boolean) {
        friends.load(force)
        val logs = friends.logs()
        val ids = friends.lists.value?.friends?.map { it.id }
        trouble = friends.trouble.value ?: logs?.lost
        if (ids != null) coroutineScope {
            askedOf = friends.saved.value
            val at = Ticks.next()
            val reviews = part { backend.reviewFeed(ids) }
            val quotes = part { backend.quoteSaves(ids) }
            val trophies = part { backend.trophyFeed(ids) }
            val got = part { backend.cheersReceived(HISTORY_DAYS, HISTORY) }
            val shelves = part { backend.shelfFeed(ids) }
            val before = known ?: Known()
            val fresh = Known(logs?.rows?.let(::days) ?: before.days, reviews.await() ?: before.reviews, quotes.await()?.let(::saves) ?: before.quotes, got.await() ?: before.cheers, trophies.await() ?: before.trophies, shelves.await() ?: before.shelves)
            logs?.takeIf { it.rows != null }?.let { logsAt = it.at }
            if (trophies.await() != null) trophiesAt = at
            if (reviews.await() != null) {
                reviewsAt = at
                asked.clear()
            }
            if (shelves.await() != null) {
                shelvesAt = at
                shelvesAsked.clear()
            }
            known = fresh
            if (trouble == null) loadedAt = now()
        }
        draw(answered = true)
    }

    private fun <T : Any> CoroutineScope.part(ask: suspend () -> T) = async {
        try {
            ask()
        } catch (e: BackendError) {
            trouble = trouble ?: if (e.isOffline) Old.Offline else Old.Failed
            null
        }
    }

    private fun days(logs: List<FriendLog>) = Activity.collapse(logs.map { it.line() }, zone().id).map { Day(logs[it.index], it.gain) }
    private fun saves(quotes: List<QuoteSave>) = Activity.quotes(quotes.map { Activity.Save(it.at, it.user.id, it.book.id) }, zone().id).map { Saves(quotes[it.index], it.count) }
    private fun FriendLog.line() = Activity.Log(percent, at, userId, book.id)

    /** For Home: who reads now, and the cheers that aren't put away. */
    suspend fun loadHome() = viewModelScope.launch {
        homeTurn.withLock {
            coroutineScope {
                val open = async { orNull { backend.readingNow(null) } }
                val got = async { orNull { backend.cheersReceived(HOME_DAYS, HOME_CHEERS) } }
                // Null is an answer here: nothing was ever put away.
                val away = async { orNull { listOf(backend.cheersCleared()) } }
                open.await()?.let { reading = it }
                val (fresh, until) = got.await() to away.await()
                if (fresh != null && until != null) {
                    cheers = fresh
                    cleared = until.single()?.let(Days::instant)
                }
            }
            drawHome()
        }
    }.join()

    private suspend fun <T> orNull(ask: suspend () -> T): T? = try {
        ask()
    } catch (_: BackendError) {
        null
    }

    // Showing

    private fun Known.without(lists: FriendLists): Known {
        val (yours, blocked) = lists.friends.mapTo(HashSet()) { it.id } to lists.blocked.mapTo(HashSet()) { it.id }
        return Known(
            days?.filter { it.log.userId in yours }?.map { it.copy(log = it.log.copy(cheers = it.log.cheers.without(blocked))) },
            reviews?.filter { it.user.id in yours }?.map { it.without(blocked) },
            quotes?.filter { it.last.user.id in yours },
            cheers?.filter { it.from.id !in blocked },
            trophies?.filter { it.user.id in yours }?.map { it.copy(cheers = it.cheers.without(blocked)) },
            shelves?.filter { it.owner.id in yours }?.map { it.without(blocked) },
        )
    }

    /** [answered]: a question was asked, so even nothing is something to say. */
    private fun draw(answered: Boolean = drawn.value != null) {
        val lists = friends.lists.value
        val shown = lists?.let { known?.without(it) }
        if (shown == null) {
            if (answered) drawn.value = Feed(emptyList(), trouble, whole = false)
            return
        }
        keep(shown)
        val people = lists.friends.associateBy { it.id }
        val cards = shown.reviews.orEmpty().map { it.copy(cheers = laid.value.over(Cheered.Review(it.id), it.cheers, asked[it.id] ?: reviewsAt)) }
        val days = shown.days.orEmpty()
        val left = Activity.withoutCards(days.map { it.log.line() }, cards.mapTo(HashSet()) { it.user.id to it.book.id })
        val entries = left.map { days[it] }.map { (log, gain) -> FeedEntry.Progress(people.getValue(log.userId), log.copy(cheers = laid.value.over(Cheered.Log(log.id), log.cheers, logsAt)), gain) } +
            cards.map(FeedEntry::Review) +
            shown.quotes.orEmpty().map { (last, count) -> FeedEntry.Quotes(last.user, last.book, count, last.at, "quotes-${last.id}") } +
            shown.trophies.orEmpty().map { FeedEntry.Trophy(it.copy(cheers = laid.value.over(Cheered.Trophy(it.id), it.cheers, trophiesAt))) } +
            shown.shelves.orEmpty().map { FeedEntry.Shelf(it.copy(cheers = laid.value.over(Cheered.Shelf(it.id), it.cheers, shelvesAsked[it.id] ?: shelvesAt))) } +
            Cheers.group(shown.cheers.orEmpty()).map(FeedEntry::Cheered)
        drawn.value = Feed(entries.sortedByDescending { Days.instant(it.at) }, trouble, shown.isWhole)
    }

    private fun keep(shown: Known) {
        if (shown == kept) return
        kept = shown
        writing?.cancel()
        writing = viewModelScope.launch { copies.write(userId, COPY, Known.serializer(), shown) }
    }

    private fun drawHome() {
        val blocked = friends.lists.value?.blocked.orEmpty().mapTo(HashSet()) { it.id }
        val until = listOfNotNull(cleared, tapped).maxOrNull()
        news.value = HomeNews(reading.filter { it.userId !in blocked }, cheers.filter { it.from.id !in blocked && (until == null || Days.instant(it.at) > until) }, friends.lists.value?.friends.orEmpty().mapTo(HashSet()) { it.id })
    }

    // Cheering

    private val taps = Taps<CheerSpot, Boolean>(viewModelScope, notes, NOT_SENT, ::lay) { spot, give -> backend.cheer(spot.on, spot.cheer, give) }

    /** Gives one or takes it back. */
    fun cheer(on: Cheered, cheer: Cheer, give: Boolean) = taps.tap(CheerSpot(on, cheer), give)

    private fun lay(spot: CheerSpot, what: Tapped<Boolean>?) {
        laid.value = laid.value.with(spot, what)
        draw()
    }

    /** The line of the feed about the newest cheer you got. One that Home has and the feed doesn't yet is asked for first. */
    suspend fun newestCheer(): String? {
        fun newest() = feed.value?.entries?.firstOrNull { it is FeedEntry.Cheered }
        val (told, due) = newest() to home.value.cheers.firstOrNull()
        if (told == null || due != null && Days.instant(told.at) < Days.instant(due.at)) load(force = true)
        return newest()?.id
    }

    /** Puts the cheers on Home away, on your other devices too. New ones show again. */
    suspend fun clearCheers(): Outcome {
        val before = tapped
        tapped = news.value.cheers.maxOfOrNull { Days.instant(it.at) } ?: return Outcome.Saved
        drawHome()
        return viewModelScope.outlasting(notes) {
            try {
                twice { backend.clearCheers() }
                away.tryEmit(Unit)
                Outcome.Saved
            } catch (e: BackendError) {
                tapped = before
                drawHome()
                Outcome.Failed(BookActions.DIDNT_SAVE.unlessOffline(e))
            }
        }
    }

    // Answering

    /** Null when the review is gone. The feed knows it too then. Fails with a [BackendError]. */
    suspend fun thread(copyId: String): Thread? {
        val at = Ticks.next()
        val fresh = backend.review(copyId)
        known = known?.let { all -> all.copy(reviews = all.reviews?.mapNotNull { if (it.id == copyId) fresh?.card else it }) }
        asked[copyId] = at
        draw()
        return fresh?.let { Thread(it.card, it.replies, at) }
    }

    private val once = SaidOnce()

    /**
     * Puts [words] under a review. When the answer gets lost they're looked for among the replies,
     * and [known] are those that were there before.
     */
    suspend fun answer(copyId: String, words: String, known: Set<String>): Outcome {
        val said = words.trim()
        val mine = suspend { orNull { thread(copyId)?.replies.orEmpty().filter { it.author.id == userId }.associate { it.id to it.body } } }
        return viewModelScope.outlasting(notes) { once.say(copyId, said, known, mine, { it.forReader ?: Reviews.replyError("").unlessOffline(it) }) { backend.answer(copyId, said) } }
    }

    /** Yours, or anybody's under your review. */
    suspend fun removeReply(copyId: String, id: String): Outcome = take(id, { thread(copyId)?.replies.orEmpty().map { it.id } }) { backend.removeReply(id) }

    /** A shelf's page. Null when it's gone. The feed knows it too then. Fails with a [BackendError]. */
    suspend fun shelf(id: String): ShelfThread? {
        val at = Ticks.next()
        val fresh = backend.sharedShelf(id)
        val row = fresh?.takeIf { it.viewer == ShelfViewer.Friend }?.row()
        known = known?.let { all -> all.copy(shelves = all.shelves?.mapNotNull { if (it.id == id) row else it }) }
        shelvesAsked[id] = at
        draw()
        return fresh?.let { ShelfThread(it, at) }
    }

    /** As [answer], under a shelf. */
    suspend fun answerShelf(id: String, words: String, known: Set<String>): Outcome {
        val said = words.trim()
        val mine = suspend { orNull { shelf(id)?.shelf?.replies.orEmpty().filter { it.author.id == userId }.associate { it.id to it.body } } }
        return viewModelScope.outlasting(notes) { once.say("shelf $id", said, known, mine, { it.forReader ?: SharedShelves.replyError("").unlessOffline(it) }) { backend.answerShelf(id, said) } }
    }

    /** Yours, or anybody's under your shelf. */
    suspend fun removeShelfReply(shelfId: String, id: String): Outcome = take(id, { shelf(shelfId)?.shelf?.replies.orEmpty().map { it.id } }) { backend.removeShelfReply(id) }

    private suspend fun take(id: String, left: suspend () -> List<String>, remove: suspend () -> Unit): Outcome = viewModelScope.outlasting(notes) {
        try {
            remove()
            Outcome.Saved
        } catch (e: BackendError) {
            val gone = (e.isUnsure || e.code == BackendError.GONE) && orNull { id !in left() } == true
            if (gone) Outcome.Saved else Outcome.Failed("Couldn't remove that reply. Try again.".unlessOffline(e))
        }
    }

    private companion object {
        const val COPY = "activity"
        const val NOT_SENT = "Couldn't send that cheer."

        // The iPhone app's.
        const val HISTORY_DAYS = 30
        const val HISTORY = 60
        const val HOME_DAYS = 14
        const val HOME_CHEERS = 12
    }
}
