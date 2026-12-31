package live.bookworms.app.log

import androidx.compose.foundation.text.input.TextFieldState
import androidx.compose.foundation.text.input.setTextAndPlaceCursorAtEnd
import androidx.compose.runtime.derivedStateOf
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.saveable.Saver
import androidx.compose.runtime.setValue
import kotlin.math.roundToInt
import live.bookworms.app.data.ChapterLists
import live.bookworms.app.data.NewLog
import live.bookworms.app.data.ShelfRow
import live.bookworms.rules.Chapter
import live.bookworms.rules.Chapters
import live.bookworms.rules.Durations
import live.bookworms.rules.Format
import live.bookworms.rules.LogEntry
import live.bookworms.rules.LogInput
import live.bookworms.rules.LogMode
import live.bookworms.rules.LogResult
import live.bookworms.rules.LoggedPlace
import live.bookworms.rules.MinutesRead
import live.bookworms.rules.Percent
import live.bookworms.rules.PlayerFill
import live.bookworms.rules.PlayerText
import live.bookworms.rules.ProgressUnit
import live.bookworms.rules.ReadingTimer

/** Where on the sheet something is wrong. */
enum class LogField { Save, Format, Percent, Page, Pages, Time, Length, Chapter, ChapterTime, Minutes }

data class Wrong(val field: LogField, val words: String)

/** What "I finished the book" takes along. [format] only when it was picked here. */
data class LastStretch(val format: Format?, val note: String?, val minutes: Int?)

/**
 * Everything on the log sheet (LogProgressSheet on the iPhone), for the copy [row]. [timing] when
 * the reading timer is on this book: [timedMinutes] is filled in, and saving ends it.
 */
class LogForm(private val row: ShelfRow, timedMinutes: Int? = null, val timing: Boolean = false, private val usually: ProgressUnit = ProgressUnit.Pages) {
    /** Null until you say how you read it: Save asks, and doesn't guess. */
    var format by mutableStateOf(Format.of(row.format))
        private set
    var mode by mutableStateOf(LogEntry.defaultMode(format, usually))
        private set
    val modes: List<LogMode> get() = LogEntry.modes(format)

    val percent = TextFieldState(Percent.whole(row.percent).let { if (it > 0) "$it" else "" })
    val page = TextFieldState()
    val pages = TextFieldState(row.totalPages?.toString().orEmpty())
    val time = TextFieldState()
    val length = TextFieldState(row.totalSeconds?.let(Durations::hourMinute).orEmpty())
    val chapterTime = TextFieldState()
    val chapterLength = TextFieldState()
    val minutes: TextFieldState
    val note = TextFieldState()

    /** What the time read is for, or what the timer has to say. */
    val minutesNote: String

    private var lists by mutableStateOf(ChapterLists())
    val chapters: List<Chapter> by derivedStateOf { Chapters.merge(lists.text, lists.audio, lists.audioSeconds?.toDouble()) }
    var chapterIndex by mutableStateOf<Int?>(null)
        private set
    var chapterTimeIsLeft by mutableStateOf(false)

    init {
        val timed = ReadingTimer.logFill(timedMinutes)
        minutes = TextFieldState(timed.minutes?.toString().orEmpty())
        minutesNote = if (timing) timed.note else "Counts toward a minutes goal and your hours."
    }

    /** What it says to begin with, which stands for your place to the last digit. */
    private val asOpened = percent.text.toString()

    // Filling in

    fun pick(format: Format) {
        this.format = format
        mode = LogEntry.defaultMode(format, usually)
        said = null
    }

    fun pick(mode: LogMode) {
        this.mode = mode
        said = null
    }

    fun pickChapter(index: Int) {
        chapterIndex = index
    }

    /** The book's chapters came. They fill in what's still open, and change nothing you did. */
    fun knows(lists: ChapterLists) {
        this.lists = lists
        val seconds = lists.audioSeconds
        if (format == Format.Audiobook && length.text.isBlank() && seconds != null) length.setTextAndPlaceCursorAtEnd(Durations.hourMinute(seconds))
        if (chapterIndex?.let { it in chapters.indices } != true) chapterIndex = Chapters.at(chapters, row.percent)?.index
    }

    /** What came of the last screenshot of the player. */
    var pictureNote by mutableStateOf<String?>(null)
        private set

    /** One filled fields in. */
    var pictured = false
        private set

    /** What a screenshot of the player says goes in the fields, for you to check. */
    fun fill(picture: PictureText) {
        val fill = when (picture) {
            PictureText.Unopened -> PlayerFill("Couldn't open that picture.")
            PictureText.Unread -> PlayerFill("Couldn't read that picture. Try another screenshot, or type the time.")
            is PictureText.Words -> PlayerFill.of(PlayerText.read(picture.text, chapters), length.text.toString(), lists.audioSeconds)
        }
        pictureNote = fill.note
        if (fill.mode != null) pictured = true
        fill.mode?.let(::pick)
        fill.time?.let(time::setTextAndPlaceCursorAtEnd)
        fill.length?.let(length::setTextAndPlaceCursorAtEnd)
        fill.chapterIndex?.let { chapterIndex = it }
        fill.chapterTime?.let {
            chapterTime.setTextAndPlaceCursorAtEnd(it)
            chapterTimeIsLeft = fill.chapterTimeIsLeft
        }
        fill.chapterLength?.let(chapterLength::setTextAndPlaceCursorAtEnd)
    }

    /** The page you were on, in pages of your copy. */
    val fromPage: Int? get() = LogEntry.fromPage(row.percent, pages.text.toString(), row.totalPages)

    fun add(step: Int) = page.setTextAndPlaceCursorAtEnd(LogEntry.addPages(step, page.text.toString(), fromPage, pages.text.toString()))

    private val percentTyped: String get() = percent.text.toString().let { if (it == asOpened && row.percent > 0) row.percent.toString() else it }

    /** Where the slider stands: at what's typed. */
    val slider: Float get() = LogEntry.percent(percentTyped)?.toFloat() ?: 0f

    fun slide(to: Float) {
        val whole = to.roundToInt().toString()
        if (whole != percent.text.toString()) percent.setTextAndPlaceCursorAtEnd(whole)
    }

    // What it comes to

    private fun input() = LogInput(
        mode, format, percentTyped, page.text.toString(), pages.text.toString(), time.text.toString(), length.text.toString(),
        chapters, lists.audioSeconds, chapterIndex, chapterTime.text.toString(), chapterTimeIsLeft, chapterLength.text.toString(),
    )

    /** "Saves as 42% · Chapter 12". Null while something's missing. */
    val summary: String? get() = (LogEntry.read(input()) as? LogResult.Ready)?.let { LogEntry.summary(it.place) }

    private class Said(val wrong: Wrong, val about: Any)

    private var said by mutableStateOf<Said?>(null)
    private fun typed(): Any = listOf(input(), minutes.text.toString())

    /** What was wrong when you last tried, until you change something. */
    val wrong: Wrong? get() = said?.takeIf { it.about == typed() }?.wrong

    private fun say(field: LogField, words: String): Nothing? {
        said = Said(Wrong(field, words), typed())
        return null
    }

    /** It wasn't saved. Everything typed stays. */
    fun failed(words: String) {
        say(LogField.Save, words)
    }

    /** What to save, or null when something's [wrong]. */
    fun log(): NewLog? {
        val format = format ?: return say(LogField.Format, LogEntry.Words.PICK_FORMAT)
        val read = minutesRead() ?: return null
        val place = when (val result = LogEntry.read(input())) {
            is LogResult.Problem -> return say(fieldOf(result.words), result.words)
            is LogResult.Ready -> result.place
        }
        said = null
        return NewLog(format.key, place.percent, place.page, place.positionSeconds, place.chapter, typedNote(), read.minutes, changed(format, place))
    }

    /** What to save with "I finished the book", or null when something's [wrong]. */
    fun finish(): LastStretch? {
        val read = minutesRead() ?: return null
        said = null
        return LastStretch(format?.takeIf { it.key != row.format }, typedNote(), read.minutes)
    }

    /** Null when your copy says the same already: then it's one question less. */
    private fun changed(format: Format, place: LoggedPlace): NewLog.Copy? {
        val same = format.key == row.format && (place.totalPages ?: row.totalPages) == row.totalPages && (place.totalSeconds ?: row.totalSeconds) == row.totalSeconds
        return if (same) null else NewLog.Copy(place.totalPages, place.totalSeconds)
    }

    private fun minutesRead(): MinutesRead.Minutes? = when (val read = LogEntry.minutesRead(minutes.text.toString())) {
        is MinutesRead.Problem -> say(LogField.Minutes, read.words)
        is MinutesRead.Minutes -> read
    }

    private fun typedNote(): String? = note.text.trim().toString().ifEmpty { null }

    /** Whether closing would lose words. Numbers are quick to type again (as on the iPhone). */
    val unsaved: Boolean get() = typedNote() != null

    private fun fieldOf(words: String): LogField = when (words) {
        LogEntry.Words.PERCENT -> LogField.Percent
        LogEntry.Words.PAGE, LogEntry.Words.PAST_THE_END -> LogField.Page
        LogEntry.Words.PAGES -> LogField.Pages
        LogEntry.Words.TIME, LogEntry.Words.TOO_LONG -> LogField.Time
        LogEntry.Words.LENGTH -> LogField.Length
        LogEntry.Words.CHAPTER_TIME -> LogField.ChapterTime
        else -> LogField.Chapter
    }

    private val fields get() = listOf(percent, page, pages, time, length, chapterTime, chapterLength, minutes, note)

    companion object {
        /** Keeps what was typed while the phone turns, or closes the app and opens it again. */
        fun saver(row: ShelfRow, timedMinutes: Int?, timing: Boolean, usually: ProgressUnit) = Saver<LogForm, ArrayList<String?>>(
            save = { form ->
                ArrayList<String?>().apply {
                    add(form.format?.name)
                    add(form.mode.name)
                    add(form.chapterIndex?.toString())
                    add(form.chapterTimeIsLeft.toString())
                    add(form.pictureNote)
                    add(form.pictured.toString())
                    form.fields.mapTo(this) { it.text.toString() }
                }
            },
            restore = { saved ->
                LogForm(row, timedMinutes, timing, usually).apply {
                    format = saved[0]?.let(Format::valueOf)
                    mode = LogMode.valueOf(saved[1]!!)
                    chapterIndex = saved[2]?.toInt()
                    chapterTimeIsLeft = saved[3].toBoolean()
                    pictureNote = saved[4]
                    pictured = saved[5].toBoolean()
                    fields.forEachIndexed { i, field -> field.setTextAndPlaceCursorAtEnd(saved[6 + i].orEmpty()) }
                }
            },
        )
    }
}
