package live.bookworms.app.library

import kotlinx.coroutines.channels.BufferOverflow
import kotlinx.coroutines.delay
import kotlinx.coroutines.flow.MutableSharedFlow
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.SharedFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asSharedFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.flow.collectLatest
import kotlinx.coroutines.flow.combine
import live.bookworms.rules.FinishMoment

/** "Finished. Nice one! · Undo". Without [undo] it only says so. Its [button] may be another way on than back. */
class Note(val text: String, val undo: (() -> Unit)? = null, val button: String = "Undo")

/** The stamp, with or without confetti, that lands when you finish a book. [date] is on it: "DEC 29, 2026". */
class FinishPlay(val style: FinishMoment, val date: String) {
    /** It landed, so it doesn't land again when the phone turns. */
    var begun = false
}

/**
 * The one note above the tabs, the finish moment over everything, and the word that something was saved. There is one for the whole
 * app, because the sheet or page that changed the book is usually gone by then.
 */
class Notes {
    private val note = MutableStateFlow<Note?>(null)
    val now: StateFlow<Note?> = note.asStateFlow()

    private val play = MutableStateFlow<FinishPlay?>(null)
    val moment: StateFlow<FinishPlay?> = play.asStateFlow()

    /** A sheet shows the moment itself, so what lies under it doesn't. */
    val shownAbove = MutableStateFlow(false)

    private val under = MutableStateFlow(false)

    private val done = MutableSharedFlow<Unit>(extraBufferCapacity = 1, onBufferOverflow = BufferOverflow.DROP_OLDEST)

    /** Something of yours was saved, which may have earned you something. */
    val saves: SharedFlow<Unit> = done.asSharedFlow()

    fun saved() {
        done.tryEmit(Unit)
    }

    /** Takes the place of the note that was there. */
    fun show(text: String, undo: (() -> Unit)? = null) {
        note.value = Note(text, undo)
    }

    fun show(text: String, button: String, act: () -> Unit) {
        note.value = Note(text, act, button)
    }

    /** Takes back what the note told, or does what its button says, once, and the note goes. */
    fun undo() {
        val told = note.value ?: return
        note.value = null
        told.undo?.invoke()
    }

    fun clear() {
        note.value = null
    }

    fun play(style: FinishMoment, day: String) {
        if (style != FinishMoment.None) play.value = FinishPlay(style, FinishMoment.stampDate(day))
    }

    /** The moment is off the screen. */
    fun played() {
        play.value = null
    }

    /** A card lies over the page, so nobody can read the note under it. */
    fun covered(covered: Boolean) {
        under.value = covered
    }

    /**
     * Lets each note go in time. The screen that shows them runs this. [last] is how long the phone
     * wants a note that would stay for so many milliseconds to stay: longer for some readers.
     */
    suspend fun run(last: (Long) -> Long = { it }) = combine(note, play, under) { told, moment, under -> told.takeIf { moment == null && !under } }.collectLatest { told ->
        if (told == null) return@collectLatest
        delay(last(if (told.undo != null) WITH_UNDO else PLAIN))
        note.compareAndSet(told, null)
    }

    private companion object {
        const val WITH_UNDO = 7_000L
        const val PLAIN = 4_000L
    }
}
