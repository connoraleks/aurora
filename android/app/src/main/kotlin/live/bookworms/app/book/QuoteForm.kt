package live.bookworms.app.book

import androidx.compose.foundation.text.input.TextFieldState
import androidx.compose.foundation.text.input.setTextAndPlaceCursorAtEnd
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.saveable.Saver
import androidx.compose.runtime.setValue
import kotlin.math.roundToInt
import live.bookworms.app.data.ChapterLists
import live.bookworms.app.data.NewQuote
import live.bookworms.app.data.SavedQuote
import live.bookworms.rules.Chapter
import live.bookworms.rules.Chapters
import live.bookworms.rules.Percent
import live.bookworms.rules.QuotePlace
import live.bookworms.rules.Quotes
import live.bookworms.rules.Words

/** Where on the sheet something is wrong. */
internal enum class QuoteField { Body, Place, Note, Save }

/**
 * Everything on the sheet that adds a quote or changes [quote]. The percent, the page (for a book of
 * so many [pages]) and the chapter keep each other in step. A new one starts where you are, at [start].
 */
internal class QuoteForm(private val quote: SavedQuote?, val pages: Int?, start: Double?) {
    /** Where it is until you say otherwise. */
    private val from = quote?.place ?: QuotePlace(start)

    val body = TextFieldState(quote?.body.orEmpty())
    val note = TextFieldState(quote?.note.orEmpty())
    var onlyMe by mutableStateOf(quote?.onlyMe ?: false)

    val percent = TextFieldState(from.percent?.let(::shown).orEmpty())
    val page = TextFieldState(Quotes.pageIn(from.label)?.toString() ?: from.percent?.let(::pageAt).orEmpty())
    var chapters by mutableStateOf(emptyList<Chapter>())
        private set
    var chapterIndex by mutableStateOf<Int?>(null)
        private set

    /** Only a page you typed names the place ("p. 214"); one worked out from the percent doesn't. */
    private var typedPage by mutableStateOf(Quotes.pageIn(from.label) != null)
    private var touched by mutableStateOf(false)

    /** The place itself was changed, not only what it's called. */
    private var moved by mutableStateOf(false)

    /** What the fields last held, so that what one fills in for another isn't taken for typing. */
    private var percentWas = percent.text.toString()
    private var pageWas = page.text.toString()

    private fun shown(percent: Double): String = ((percent * 10).roundToInt() / 10.0).let { if (it % 1 == 0.0) "${it.toInt()}" else "$it" }
    private fun pageAt(percent: Double): String = pages?.takeIf { it > 0 }?.let { Quotes.pageAt(percent.coerceIn(0.0, 100.0), it).toString() }.orEmpty()

    /** Exactly where you are, for as long as the field says what it said. */
    private val typedPercent: Double? get() = percent.text.toString().trim().let { if (it == from.percent?.let(::shown)) from.percent else it.replace(',', '.').toDoubleOrNull() }

    private fun setPercent(to: Double) {
        percent.setTextAndPlaceCursorAtEnd(shown(to))
        percentWas = percent.text.toString()
    }

    private fun setPage(to: String) {
        page.setTextAndPlaceCursorAtEnd(to)
        pageWas = to
    }

    /** The percent was typed. */
    fun percentChanged() {
        if (percent.text.toString() == percentWas) return
        percentWas = percent.text.toString()
        typedPage = false
        touched = true
        moved = true
        val at = typedPercent ?: return
        setPage(pageAt(at))
        chapterIndex = Chapters.at(chapters, at)?.index
    }

    /** The page was typed. */
    fun pageChanged() {
        if (page.text.toString() == pageWas) return
        pageWas = page.text.toString()
        typedPage = pageWas.isNotBlank()
        touched = true
        moved = true
        val at = Quotes.place(null, typedNumber, pages, null).percent ?: return
        setPercent(at)
        chapterIndex = Chapters.at(chapters, at)?.index
    }

    private val typedNumber: Int? get() = page.text.toString().trim().toIntOrNull()

    /** To its end, so nobody still reading it is shown the quote early, unless the place is in it already. */
    fun pickChapter(index: Int?) {
        if (index == chapterIndex) return
        chapterIndex = index
        touched = true
        val picked = chapters.getOrNull(index ?: return) ?: return
        if (typedPercent?.let { it in picked.startPercent..picked.endPercent } == true) return
        moved = true
        val end = Percent.reach(picked.endPercent).toDouble()
        setPercent(end)
        setPage(pageAt(end))
        typedPage = false
    }

    /** The book's chapters came. They change nothing you did. */
    fun knows(lists: ChapterLists) {
        if (chapters.isNotEmpty()) return
        chapters = Chapters.merge(lists.text, lists.audio, lists.audioSeconds?.toDouble())
        val named = chapters.find { it.title == from.label }
        chapterIndex = when {
            restored != null -> restored?.toIntOrNull()?.takeIf { it in chapters.indices }
            touched || named == null && !typedPage -> typedPercent?.let { Chapters.at(chapters, it)?.index }
            else -> named?.index
        }
    }

    /** The chapter that was picked before Android closed the app: "" for none. */
    private var restored: String? = null

    /**
     * As it came until something here changes it, except that a new one is named after its chapter. A
     * page only says where that is in the edition it was typed for, so naming its chapter doesn't move it.
     */
    private val place: QuotePlace get() =
        if (!touched && quote != null) from
        else Quotes.place(if (typedPage) null else typedPercent, if (typedPage) typedNumber else null, pages, chapterIndex?.let(chapters::getOrNull))
            .let { if (moved) it else it.copy(percent = from.percent?.let(Percent::clamp)) }

    private val cleaned get() = Quotes.clean(body.text.toString())
    val length: Int get() = Quotes.length(cleaned)
    val over: Boolean get() = length > Quotes.MAX

    /** There's something to save. */
    val ready: Boolean get() = length in 1..Quotes.MAX

    private val typedNote get() = note.text.toString().trim().ifEmpty { null }

    /** Whether closing would lose words. */
    val unsaved: Boolean get() = body.text.trim().toString() != quote?.body.orEmpty() || typedNote != quote?.note

    private class Said(val wrong: Pair<QuoteField, String>, val about: Any)

    private var said by mutableStateOf<Said?>(null)
    private fun typed(): Any = listOf(cleaned, typedNote, place, onlyMe)

    /** What was wrong when you last tried, until you change something. */
    val wrong: Pair<QuoteField, String>? get() = said?.takeIf { it.about == typed() }?.wrong

    private fun say(field: QuoteField, words: String): NewQuote? {
        said = Said(field to words, typed())
        return null
    }

    /** It wasn't saved. Everything typed stays. */
    fun failed(words: String) {
        say(QuoteField.Save, words)
    }

    /** What to save, or null when something's [wrong]. */
    fun quote(): NewQuote? {
        val note = typedNote
        val long = note?.let(Quotes::length) ?: 0
        if (long > Quotes.NOTE_MAX) return say(QuoteField.Note, "Notes can be ${Words.formatCount(Quotes.NOTE_MAX)} characters at most. This one is ${Words.formatCount(long)}.")
        Quotes.problem(cleaned, place.percent, onlyMe)?.let { return say(if (ready) QuoteField.Place else QuoteField.Body, it) }
        said = null
        return NewQuote(cleaned, note, place.copy(label = place.label?.take(Quotes.LABEL_MAX)), onlyMe)
    }

    companion object {
        /** Keeps what was typed while the phone turns, or closes the app and opens it again. */
        fun saver(quote: SavedQuote?, pages: Int?, start: Double?) = Saver<QuoteForm, ArrayList<String?>>(
            save = { form ->
                arrayListOf(
                    form.body.text.toString(), form.note.text.toString(), form.percent.text.toString(), form.page.text.toString(),
                    form.onlyMe.toString(), form.typedPage.toString(), form.touched.toString(),
                    // Until the chapters came there was none to pick.
                    if (form.chapters.isEmpty()) form.restored else form.chapterIndex?.toString().orEmpty(),
                    form.moved.toString(),
                )
            },
            restore = { saved ->
                QuoteForm(quote, pages, start).apply {
                    listOf(body, note, percent, page).forEachIndexed { i, field -> field.setTextAndPlaceCursorAtEnd(saved[i].orEmpty()) }
                    percentWas = percent.text.toString()
                    pageWas = page.text.toString()
                    onlyMe = saved[4].toBoolean()
                    typedPage = saved[5].toBoolean()
                    touched = saved[6].toBoolean()
                    restored = saved[7]
                    moved = saved[8].toBoolean()
                }
            },
        )
    }
}
