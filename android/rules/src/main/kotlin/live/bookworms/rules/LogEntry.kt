package live.bookworms.rules

/** How a book is being read. [key] is the database's word. */
enum class Format(val key: String, val label: String) {
    Physical("physical", "Paper"),
    Ebook("ebook", "Ebook"),
    Audiobook("audiobook", "Audiobook"),
    ;

    companion object {
        fun of(key: String?): Format? = entries.firstOrNull { it.key == key }
    }
}

/** What a log counts in. */
enum class LogMode(val label: String) { Percent("Percent"), Page("Page"), TimeLeft("Time left"), Listened("Listened"), Chapter("Chapter") }

/** Everything on the log sheet that decides the place, as typed. */
data class LogInput(
    val mode: LogMode,
    val format: Format?,
    val percent: String = "",
    val page: String = "",
    val pages: String = "",
    val time: String = "",
    val length: String = "",
    val chapters: List<Chapter> = emptyList(),
    /** The length of the recording the chapter times came from. */
    val audioSeconds: Int? = null,
    val chapterIndex: Int? = null,
    val chapterTime: String = "",
    val chapterTimeIsLeft: Boolean = false,
    val chapterLength: String = "",
)

/** A place in a book, ready to save. The totals go on the shelf, so the next log needs only the position. */
data class LoggedPlace(
    val percent: Double,
    val page: Int? = null,
    val positionSeconds: Int? = null,
    val totalPages: Int? = null,
    val totalSeconds: Int? = null,
    val chapter: String? = null,
)

sealed interface LogResult {
    data class Ready(val place: LoggedPlace) : LogResult
    data class Problem(val words: String) : LogResult
}

sealed interface MinutesRead {
    /** Null when it was left empty, which is fine. */
    data class Minutes(val minutes: Int?) : MinutesRead
    data class Problem(val words: String) : MinutesRead
}

/** Turns what was typed on the log sheet into a place, or says what's missing (LogProgressSheet on the iPhone). */
object LogEntry {
    object Words {
        const val PERCENT = "Enter a percent from 0 to 100."
        const val PAGE = "Enter the page you're on."
        const val PAGES = "Enter how many pages your copy has."
        const val PAST_THE_END = "That page is past the end of the book."
        const val TIME = "Enter the time, like 6:12 or 6h 12m."
        const val LENGTH = "Enter the audiobook's length, like 10:05."
        const val TOO_LONG = "That's more than the whole audiobook."
        const val PICK_CHAPTER = "Pick a chapter."
        const val CHAPTER_TIME = "Enter the chapter time like 14:03."
        const val MINUTES = "Enter the time read in minutes, like 25."
        const val PICK_FORMAT = "Pick Paper, Ebook or Audiobook first."
    }

    /** The most pages the database takes. */
    private const val MAX_PAGES = 50_000

    private val DECIMAL = Regex("""\d+(?:\.\d*)?|\.\d+""")

    /**
     * The ways to log a format, its usual one first. Chapters are always offered: a book without a
     * chapter list finds one right there.
     */
    fun modes(format: Format?): List<LogMode> = when (format) {
        Format.Physical -> listOf(LogMode.Page, LogMode.Percent)
        Format.Ebook, null -> listOf(LogMode.Percent, LogMode.Page)
        Format.Audiobook -> listOf(LogMode.TimeLeft, LogMode.Listened, LogMode.Percent)
    } + LogMode.Chapter

    /** What a log opens with. A place on paper is a page, unless you [usually] count in percent; ebooks count in it anyway, and what you hear in time. */
    fun defaultMode(format: Format?, usually: ProgressUnit = ProgressUnit.Pages): LogMode =
        if (format == Format.Physical && usually == ProgressUnit.Percent) LogMode.Percent else modes(format).first()

    fun read(input: LogInput): LogResult = when (input.mode) {
        LogMode.Percent -> readPercent(input)
        LogMode.Page -> readPage(input)
        LogMode.TimeLeft, LogMode.Listened -> readTime(input)
        LogMode.Chapter -> readChapter(input)
    }

    /** "42", "42%" or "4,5", in any keyboard's digits. */
    fun percent(text: String): Double? {
        val typed = text.typed().removeSuffix("%").removeSuffix("٪").trim().replace(',', '.').replace('٫', '.')
        return if (DECIMAL.matches(typed)) typed.toDouble().takeIf { it <= 100 }?.let(Percent::clamp) else null
    }

    private fun readPercent(input: LogInput): LogResult {
        val percent = percent(input.percent) ?: return LogResult.Problem(Words.PERCENT)
        return ready(input, LoggedPlace(percent))
    }

    private fun readPage(input: LogInput): LogResult {
        val page = input.page.typedWhole() ?: return LogResult.Problem(Words.PAGE)
        val pages = input.pages.typedWhole()?.takeIf { it in 1..MAX_PAGES } ?: return LogResult.Problem(Words.PAGES)
        if (page > pages) return LogResult.Problem(Words.PAST_THE_END)
        return ready(input, LoggedPlace(Percent.clamp(page.toDouble() / pages * 100), page = page, totalPages = pages))
    }

    private fun readTime(input: LogInput): LogResult {
        val time = Durations.parse(input.time) ?: return LogResult.Problem(Words.TIME)
        val total = Durations.parse(input.length)?.takeIf { it > 0 } ?: return LogResult.Problem(Words.LENGTH)
        if (time > total) return LogResult.Problem(Words.TOO_LONG)
        val position = if (input.mode == LogMode.TimeLeft) total - time else time
        val percent = if (Chapters.sameEdition(input.audioSeconds?.toDouble(), total.toDouble())) {
            Chapters.percentFromAudio(input.chapters, position.toDouble(), total.toDouble())
        } else {
            Percent.clamp(position.toDouble() / total * 100)
        }
        return ready(input, LoggedPlace(percent, positionSeconds = position, totalSeconds = total))
    }

    private fun readChapter(input: LogInput): LogResult {
        val chapter = input.chapterIndex?.let(input.chapters::getOrNull) ?: return LogResult.Problem(Words.PICK_CHAPTER)
        val listening = input.format == Format.Audiobook
        var percent = chapter.startPercent
        if (listening && input.chapterTime.isNotBlank()) {
            val time = Durations.parseChapterClock(input.chapterTime)?.toDouble() ?: return LogResult.Problem(Words.CHAPTER_TIME)
            val length = Durations.parseChapterClock(input.chapterLength) ?: Durations.parse(input.chapterLength)
            percent = Chapters.percentFromTime(
                chapter,
                if (input.chapterTimeIsLeft) ChapterTime.Left(time) else ChapterTime.Elapsed(time),
                length?.toDouble(),
            )
        }
        val audioSeconds = input.audioSeconds?.takeIf { listening && chapter.audioStart != null }
        return LogResult.Ready(
            LoggedPlace(
                percent,
                positionSeconds = audioSeconds?.let { Chapters.audioFromPercent(input.chapters, percent, it.toDouble()) },
                totalSeconds = audioSeconds,
                chapter = chapter.title,
            ),
        )
    }

    private fun ready(input: LogInput, place: LoggedPlace) =
        LogResult.Ready(place.copy(chapter = Chapters.at(input.chapters, place.percent)?.title))

    /** The page a reader was on, in pages of their copy, which "+10" counts on from. */
    fun fromPage(percent: Double, typedPages: String, knownPages: Int?): Int? {
        val pages = (typedPages.typedWhole() ?: knownPages)?.takeIf { it > 0 } ?: return null
        return if (percent > 0) Math.round(percent / 100 * pages).toInt() else null
    }

    /** What the page field says after "+10": on from what's typed, else from [from], and never past the end. */
    fun addPages(step: Int, page: String, from: Int?, pages: String): String {
        val next = (page.typedWhole() ?: from ?: 0).toLong() + step
        val last = pages.typedWhole()?.takeIf { it > 0 } ?: Int.MAX_VALUE
        return next.coerceAtMost(last.toLong()).toString()
    }

    fun minutesRead(text: String): MinutesRead {
        if (text.isBlank()) return MinutesRead.Minutes(null)
        val minutes = text.typedWhole()?.takeIf { it in 1..ReadingTimer.MAX_MINUTES }
        return if (minutes == null) MinutesRead.Problem(Words.MINUTES) else MinutesRead.Minutes(minutes)
    }

    /** "Saves as 42% · Chapter 12". */
    fun summary(place: LoggedPlace): String = "Saves as ${Percent.text(place.percent)}" + place.chapter?.let { " · $it" }.orEmpty()
}
