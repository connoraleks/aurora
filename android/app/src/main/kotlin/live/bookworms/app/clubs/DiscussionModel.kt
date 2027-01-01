package live.bookworms.app.clubs

import androidx.lifecycle.ViewModel
import androidx.lifecycle.viewModelScope
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Deferred
import kotlinx.coroutines.async
import kotlinx.coroutines.coroutineScope
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.SharingStarted
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.collectLatest
import kotlinx.coroutines.flow.combine
import kotlinx.coroutines.flow.conflate
import kotlinx.coroutines.flow.distinctUntilChanged
import kotlinx.coroutines.flow.drop
import kotlinx.coroutines.flow.filterNotNull
import kotlinx.coroutines.flow.map
import kotlinx.coroutines.flow.merge
import kotlinx.coroutines.flow.stateIn
import kotlinx.coroutines.flow.update
import kotlinx.coroutines.launch
import kotlinx.coroutines.sync.Mutex
import kotlinx.coroutines.sync.withLock
import live.bookworms.app.book.reported
import live.bookworms.app.data.Backend
import live.bookworms.app.data.BackendError
import live.bookworms.app.data.ClubCareBackend
import live.bookworms.app.data.CoverOption
import live.bookworms.app.data.NewComment
import live.bookworms.app.data.ShelfRow
import live.bookworms.app.data.Talk
import live.bookworms.app.friends.FriendStore
import live.bookworms.app.friends.SaidOnce
import live.bookworms.app.friends.Tapped
import live.bookworms.app.friends.Taps
import live.bookworms.app.friends.Ticks
import live.bookworms.app.friends.on
import live.bookworms.app.library.Notes
import live.bookworms.app.library.Old
import live.bookworms.app.library.Outcome
import live.bookworms.app.library.ShelfModel
import live.bookworms.app.library.outlasting
import live.bookworms.app.library.twice
import live.bookworms.app.library.unlessOffline
import live.bookworms.app.usage.Counts
import live.bookworms.app.usage.NoCounts
import live.bookworms.rules.Chapter
import live.bookworms.rules.Chapters
import live.bookworms.rules.Comment
import live.bookworms.rules.Discussion
import live.bookworms.rules.DiscussionKind
import live.bookworms.rules.FinishTime
import live.bookworms.rules.Given
import live.bookworms.rules.LastHere
import live.bookworms.rules.Passage
import live.bookworms.rules.ReportReason
import live.bookworms.rules.Signal
import live.bookworms.rules.Spot
import live.bookworms.rules.SpotKind

/**
 * A discussion as it's known: [talk] is null until then, and is never kept on the phone. [gone]: the
 * book was taken off, or you aren't in the club. [old] when the last try to ask failed. Who took how
 * long ([times]), what's new and the [chapters] are left out while they can't be asked.
 */
data class KnownTalk(val talk: Talk? = null, val news: LastHere = LastHere(), val times: List<FinishTime> = emptyList(), val chapters: List<Chapter> = emptyList(), val gone: Boolean = false, val old: Old? = null)

/** What you're writing. */
sealed interface Writing {
    /** Something new, about a [spot]. */
    data class About(val spot: Spot) : Writing

    /** On a [passage], to [answers] when somebody said something about it already. */
    data class Under(val passage: Passage, val answers: Comment?) : Writing

    /** An answer, open from [anchor] percent on. */
    data class To(val comment: Comment, val anchor: Double, val label: String?) : Writing
}

/**
 * What a club says about one of its books, as far as you've read. The database decides what that is.
 * What this phone knows to be past your place, or from somebody you blocked, goes before it answers.
 * What you say goes up once, also when the answer gets lost.
 */
class DiscussionModel(
    private val backend: Backend, private val club: ClubModel, private val clubs: ClubStore, private val shelf: ShelfModel, friends: FriendStore,
    val clubId: String, private val clubBookId: String, private val me: String, val notes: Notes, private val counts: Counts = NoCounts,
) : ViewModel() {
    /** What the database said, asked for [at] that time (Ticks). [chapters] are null until they're known. */
    private data class Answer(val page: KnownTalk = KnownTalk(), val chapters: List<Chapter>? = null, val at: Long = 0)

    /** A reaction of yours to a comment or a passage. */
    private data class Mark(val id: String, val kind: String, val passage: Boolean)

    private val said = MutableStateFlow(Answer())
    private val laid = MutableStateFlow(emptyMap<Mark, Tapped<Boolean>>())
    private val blocked = friends.lists.map { lists -> lists?.blocked.orEmpty().mapTo(HashSet<String>()) { it.id } }.distinctUntilChanged()

    val page: StateFlow<KnownTalk> = combine(said, laid, shelf.books, blocked) { answer, laid, books, blocked ->
        val talk = answer.page.talk?.let { talk -> talk.with(laid, answer.at).upTo(if (books == null) talk.reached else books.find { it.bookId == talk.book.id }.reached(), blocked) }
        answer.page.copy(talk = talk, times = answer.page.times.filter { it.id !in blocked }, chapters = answer.chapters.orEmpty())
    }.stateIn(viewModelScope, SharingStarted.Eagerly, KnownTalk())

    /** One question at a time, so an older answer never comes in after a newer one. */
    private val turn = Mutex()

    /** How often you were put out of the club. What was asked before that isn't yours to see. */
    private var outs = 0

    private val once = SaidOnce()

    /** Where the last thing you said was to go. */
    private var placed: Writing? = null
    private var posting = false

    init {
        viewModelScope.launch {
            club.page.map { it.gone }.distinctUntilChanged().collect { if (it) {
                outs++
                said.value = Answer(KnownTalk(gone = true))
            } }
        }
        viewModelScope.launch {
            said.map { it.page.talk?.book?.id }.distinctUntilChanged().filterNotNull().collectLatest { book ->
                val chapters = shelf.chapterChanges(book).drop(1).map { said.update { it.copy(chapters = null) } }
                merge(shelf.spoilerChanges(book), blocked.drop(1).map {}, chapters).conflate().collect { load() }
            }
        }
    }

    /** Each time the page comes up. */
    suspend fun load() = viewModelScope.launch {
        turn.withLock { ask() }
        // Out of the club all its pages close, and your clubs say so.
        if (said.value.page.gone) club.load()
    }.join()

    /** Once more, because somebody asked. */
    fun again() {
        viewModelScope.launch { load() }
    }

    private suspend fun ask() = coroutineScope {
        val before = outs
        val at = Ticks.next()
        val times = orNull { backend.clubFinishTimes(clubBookId) }
        val guess = said.value.page.talk?.book?.id ?: club.page.value.club?.run { books + finished }?.find { it.id == clubBookId }?.book?.id
        val early = if (said.value.chapters == null && guess != null) orNull { chaptersOf(guess) } else null
        val talk = try {
            backend.discussion(clubBookId)
        } catch (e: BackendError) {
            if (outs == before) said.update { it.copy(page = it.page.copy(old = if (e.isOffline) Old.Offline else Old.Failed)) }
            return@coroutineScope
        }
        // You were there once it's on your screen: before that what's new would be lost.
        val news = if (talk == null || outs != before) null else quietly { backend.visitDiscussion(clubBookId) }
        val took = times.await()
        val chapters = if (talk == null) null else early?.await() ?: said.value.chapters ?: if (guess == null) orNull { chaptersOf(talk.book.id) }.await() else null
        if (outs != before) return@coroutineScope
        if (talk == null) {
            said.value = Answer(KnownTalk(gone = true))
            return@coroutineScope
        }
        val was = said.value.page
        said.value = Answer(KnownTalk(talk, news ?: was.news, took ?: was.times), chapters, at)
        if (news != null) {
            clubs.seen(clubBookId)
            club.seen(clubBookId)
        }
        // You read on somewhere else. Until your library knows, what that opened stays off the page.
        val row = shelf.byBook(talk.book.id)?.let { shelf.saved(it.id) }
        if (shelf.books.value != null && row.reached() != talk.reached) viewModelScope.launch { shelf.load(force = true) }
    }

    private suspend fun chaptersOf(bookId: String) = backend.chapters(bookId).let { Chapters.merge(it.text, it.audio, it.audioSeconds?.toDouble()) }

    private fun <T : Any> CoroutineScope.orNull(ask: suspend () -> T): Deferred<T?> = async { quietly(ask) }

    private suspend fun <T : Any> quietly(ask: suspend () -> T): T? = try {
        ask()
    } catch (_: BackendError) {
        null
    }

    private fun ShelfRow?.reached(): Double = if (this == null) 0.0 else Discussion.reached(percent, status, spoilerShield)

    /** Without what's past [reach], which waits then, and without what the [blocked] said. Yours stays. */
    private fun Talk.upTo(reach: Double, blocked: Set<String>): Talk {
        val (here, past) = comments.filter { it.authorId !in blocked }.partition { it.authorId == me || it.anchor <= reach }
        val waits = past.filter { !it.deleted }
        val about = here.mapNotNullTo(HashSet()) { it.passageId }
        return copy(
            comments = here.map { comment -> if (blocked.isEmpty()) comment else comment.copy(reactions = comment.reactions.filter { it.userId !in blocked }) },
            passages = passages.filter { it.anchor <= reach || it.id in about },
            locked = locked + waits.size, nextLocked = (waits.map { it.anchor } + listOfNotNull(nextLocked)).minOrNull(),
        )
    }

    // What you say

    suspend fun post(to: Writing, words: String): Outcome {
        val text = words.trim()
        if (posting || text.isEmpty()) return Outcome.Busy
        posting = true
        return viewModelScope.outlasting(notes) {
            try {
                put(to, text)
            } finally {
                posting = false
            }
        }
    }

    private suspend fun put(to: Writing, words: String): Outcome {
        val mine = said.value.page.talk?.comments.orEmpty().filter { it.authorId == me }.mapTo(HashSet()) { it.id }
        // Something new is the same also when it's about another place by the second try.
        val place = when (to) {
            is Writing.About -> "new"
            is Writing.Under -> "on ${to.passage.id}"
            is Writing.To -> "to ${to.comment.id}"
        }
        // After a no the page is asked for once you've read why: it may not be yours anymore, and the words would go with it.
        val wrong = { e: BackendError -> e.forReader ?: Discussion.postProblem(e.code).unlessOffline(e) }
        val first = placed
        var sent = false
        val outcome = once.say(place, words, mine, { quietly { backend.yourComments(clubBookId) } }, wrong) {
            sent = true
            placed = to
            when (to) {
                is Writing.About -> if (to.spot.kind == SpotKind.Book) backend.comment(clubBookId, NewComment(words, to.spot.to, to.spot.label)) else backend.markPassage(clubBookId, to.spot, words)
                is Writing.Under -> backend.comment(clubBookId, NewComment(words, to.passage.anchor, to.passage.label, to.answers?.id, to.passage.id))
                is Writing.To -> backend.comment(clubBookId, NewComment(words, to.anchor, to.label, to.comment.id))
            }
        }
        if (outcome == Outcome.Saved) counts.count(Signal.discussionPosted(if (to is Writing.To || to is Writing.Under && to.answers != null) DiscussionKind.Reply else DiscussionKind.Comment))
        // It may be open to more readers than you want by now.
        if (outcome == Outcome.Saved && !sent && first != to) notes.show("That had gone up already, where you first put it.")
        if (outcome == Outcome.Saved) load()
        return outcome
    }

    suspend fun edit(id: String, words: String): Outcome {
        val text = words.trim()
        return change(id, { if (it?.deleted == true) "That comment was deleted." else "Couldn't save that edit. Try again." }, { it?.body == text && !it.deleted }) { backend.editComment(id, text) }
    }

    /** What answers it stays. */
    suspend fun delete(id: String): Outcome = change(id, { "Couldn't delete that comment. Try again." }, { it == null || it.deleted }) { backend.deleteComment(id) }

    /** From everybody but who runs the club and who wrote it, or for everybody again. */
    suspend fun hide(id: String, on: Boolean): Outcome {
        val failed = "Couldn't ${if (on) "hide" else "show"} that comment. Try again."
        return change(id, { if (runsIt()) failed else "Only club admins can hide comments." }, { it != null && (it.hiddenAt != null) == on }) { if (on) backend.hideComment(id) else backend.showComment(id) }
    }

    private fun runsIt() = club.page.value.club?.role?.isAdmin != false

    /** Changes a comment. When it isn't known whether that went well the discussion says so: [done] gets the comment as it is now, and [words] are for the reader when it isn't. */
    private suspend fun change(id: String, words: (Comment?) -> String, done: (Comment?) -> Boolean, save: suspend () -> Unit): Outcome = viewModelScope.outlasting(notes) {
        try {
            save()
            load()
            Outcome.Saved
        } catch (e: BackendError) {
            load()
            if (e.code == ClubCareBackend.NOT_YOURS) club.load()
            val now = said.value.page
            val comment = now.talk?.comments?.find { it.id == id }
            if (now.talk != null && now.old == null && done(comment)) Outcome.Saved else Outcome.Failed(words(comment).unlessOffline(e))
        }
    }

    suspend fun report(id: String, reason: ReportReason, details: String): Outcome = reported { backend.reportComment(id, reason, details.trim().ifEmpty { null }) }

    /** The covers there are for the book. */
    suspend fun covers(): List<CoverOption> = backend.coverOptions(said.value.page.talk?.book?.id ?: return emptyList())

    /** The cover the club shows for the book. Null follows its owner's. */
    suspend fun setCover(coverUrl: String?): Outcome = viewModelScope.outlasting(notes) {
        try {
            twice { backend.setClubCover(clubBookId, coverUrl) }
            load()
            club.load()
            clubs.load(force = true)
            Outcome.Saved
        } catch (e: BackendError) {
            if (e.code == ClubCareBackend.NOT_YOURS) club.load()
            Outcome.Failed((if (runsIt()) "Couldn't change the cover. Try again." else "Only club admins can choose the club's cover.").unlessOffline(e))
        }
    }

    // Reactions

    private val taps = Taps<Mark, Boolean>(viewModelScope, notes, "Couldn't save that reaction. Try again.", ::lay) { mark, on ->
        try {
            if (mark.passage) backend.reactToPassage(mark.id, mark.kind, on) else backend.react(mark.id, mark.kind, on)
        } catch (e: BackendError) {
            // What it was on may be gone.
            if (e.code == ClubCareBackend.NOT_YOURS) again()
            throw e
        }
        if (mark.passage && on) counts.count(Signal.discussionPosted(DiscussionKind.Reaction))
    }

    fun react(comment: Comment, kind: String, on: Boolean) = taps.tap(Mark(comment.id, kind, passage = false), on)
    fun react(passage: Passage, kind: String, on: Boolean) = taps.tap(Mark(passage.id, kind, passage = true), on)

    private fun lay(mark: Mark, what: Tapped<Boolean>?) = laid.update { if (what == null) it - mark else it + (mark to what) }

    /** With the reactions that an answer asked for [at] that time doesn't know of. */
    private fun Talk.with(laid: Map<Mark, Tapped<Boolean>>, at: Long): Talk {
        val newer = laid.filterValues { it.isNewerThan(at) }.entries.groupBy({ it.key.id }, { it.key.kind to it.value.on })
        if (newer.isEmpty()) return this
        return copy(
            comments = comments.map { comment -> newer[comment.id]?.fold(comment) { it, (kind, on) -> it.copy(reactions = it.reactions - Given(kind, me) + listOfNotNull(Given(kind, me).takeIf { on })) } ?: comment },
            passages = passages.map { passage -> newer[passage.id]?.fold(passage) { it, (kind, on) -> it.reacting(kind, on) } ?: passage },
        )
    }
}
