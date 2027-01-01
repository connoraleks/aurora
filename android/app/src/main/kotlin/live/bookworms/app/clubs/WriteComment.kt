package live.bookworms.app.clubs

import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.foundation.text.input.TextFieldState
import androidx.compose.foundation.text.input.rememberTextFieldState
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.Slider
import androidx.compose.material3.SliderDefaults
import androidx.compose.material3.SliderState
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableDoubleStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.semantics.clearAndSetSemantics
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.semantics.stateDescription
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.input.KeyboardCapitalization
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import kotlin.math.ceil
import kotlin.math.floor
import kotlin.math.roundToInt
import kotlinx.serialization.Serializable
import live.bookworms.app.R
import live.bookworms.app.auth.takesFocus
import live.bookworms.app.design.AppSheet
import live.bookworms.app.design.Beside
import live.bookworms.app.design.FormPart
import live.bookworms.app.design.GlassField
import live.bookworms.app.design.PickField
import live.bookworms.app.design.SheetAction
import live.bookworms.app.design.TextIcon
import live.bookworms.app.design.Theme
import live.bookworms.app.design.digits
import live.bookworms.app.design.rememberSaving
import live.bookworms.app.library.Outcome
import live.bookworms.app.log.NumberField
import live.bookworms.rules.About
import live.bookworms.rules.Chapter
import live.bookworms.rules.Comment
import live.bookworms.rules.Discussion
import live.bookworms.rules.Passage
import live.bookworms.rules.Passages
import live.bookworms.rules.Quotes
import live.bookworms.rules.Spot
import live.bookworms.rules.SpotKind
import live.bookworms.rules.Words

/**
 * What somebody began to write: an answer to a comment ([to]) that opens no earlier than the [floor],
 * something on a [passage], or else something new, [about] what was picked on the page. It keeps what
 * it answers, so that stays over the box also when it goes from the page.
 */
@Serializable
data class Begun(val to: Comment? = null, val floor: Double = 0.0, val passage: Passage? = null, val about: String? = null)

/** Where the writer is in the book, and what the app knows of it. [pages] are those of their copy. */
internal class Whereabouts(val percent: Double, val pages: Int?, val chapters: List<Chapter>) {
    /** It's further on than the writer. */
    fun isPast(place: Double) = place > percent && percent < 100
}

/**
 * Writes a comment or an answer (CommentComposer on the iPhone), and says when the others get to read
 * it. The sheet goes once it's up, and else keeps all you typed. [tell] hears what fails after it's gone.
 */
@Composable
internal fun WriteCommentSheet(begun: Begun, here: Whereabouts, reader: TalkReader, post: suspend (Writing, String) -> Outcome, tell: (String) -> Unit, close: () -> Unit) {
    val answers = begun.to
    val earliest = ceil(begun.floor).coerceAtMost(100.0)
    val words = rememberTextFieldState()
    var about by rememberSaveable { mutableStateOf(begun.about) }
    val page = remember { here.pages?.let { Quotes.pageAt(here.percent, it) } ?: 1 }.toString()
    val first = rememberTextFieldState(page)
    val last = rememberTextFieldState(page)
    var place by rememberSaveable { mutableDoubleStateOf(maxOf(earliest, floor(here.percent))) }
    var chapter by rememberSaveable { mutableStateOf<Int?>(null) }

    val choices = Passages.about(here.chapters, here.percent, here.pages)
    val picked = choices.find { it.key == about } ?: choices.first()
    val reached = Discussion.chapterChoices(here.chapters, here.percent, begun.floor)
    val until = reached.choices.getOrNull((chapter ?: reached.selected).coerceAtMost(reached.choices.lastIndex))
    val spot = picked.spot ?: if (here.pages == null) Passages.percentSpot(place, here.chapters) else Passages.pagesSpot(first.page(here.pages), last.page(here.pages), here.pages, here.chapters)
    val writing = when {
        begun.passage != null -> Writing.Under(begun.passage, answers)
        answers == null -> Writing.About(spot)
        // By chapter it opens for who finished that. Else at the percent.
        until != null -> Writing.To(answers, maxOf(earliest, until.anchor.toDouble()), until.title)
        else -> Writing.To(answers, place, null)
    }

    CommentSheet(if (answers == null) "New comment" else "Reply", if (answers == null) "Post" else "Reply", "comment ${answers?.id} ${begun.passage?.id}", words, "", { post(writing, it) }, tell, close, over = if (begun.passage == null && answers == null) null else ({
        if (begun.passage != null) PassageHeading(begun.passage, reader)
        if (answers != null) Column(Modifier.semantics(mergeDescendants = true) {}, verticalArrangement = Arrangement.spacedBy(4.dp)) {
            Text("Replying to ${answers.who}", color = Theme.colors.inkMuted, style = Theme.footnote.copy(fontWeight = FontWeight.SemiBold))
            Text(reader.words(answers), color = Theme.colors.inkMuted, maxLines = 3, overflow = TextOverflow.Ellipsis, style = Theme.footnote)
        }
    }), box = if (answers == null) "What did you think?" else "Write a reply…", focused = true) {
        if (begun.passage != null) Opens(SpotKind.of(begun.passage.kind) ?: SpotKind.Pages, begun.passage.anchor)
        else if (answers == null) FormPart {
            Beside(Modifier.fillMaxWidth()) {
                Text("About", color = Theme.colors.inkMuted, style = Theme.callout)
                AboutPicker(choices, picked) { about = it.key }
            }
            if (picked.key == "pages") NamedPages(first, last) else if (picked.key == "percent") Place("Place in the book", place, 0.0) { place = it }
            Opens(spot.kind, spot.to)
            if (picked.spot == null && here.isPast(spot.to)) PastYou()
        } else if (until != null) FormPart("Clubmates see it once they finish that chapter.") {
            Text("Safe to read after", color = Theme.colors.inkMuted, style = Theme.callout)
            PickField("Safe to read after", reached.choices.map { it.title + if (it.current) " (where you are)" else "" }, reached.choices.indexOf(until)) { chapter = it }
        } else FormPart {
            Place("Spoilers up to", place, earliest) { place = it }
            if (here.isPast(place)) PastYou()
        }
    }
}

/** Changes what you said. */
@Composable
internal fun EditCommentSheet(comment: Comment, save: suspend (String) -> Outcome, tell: (String) -> Unit, close: () -> Unit) {
    val words = rememberTextFieldState(comment.body)
    CommentSheet("Edit comment", "Save", "comment edit ${comment.id}", words, comment.body, save, tell, close, box = "Comment")
}

/** A sheet for the [words] of a comment, which were [before]. What's [over] the box says what it's on. */
@Composable
private fun CommentSheet(
    title: String, action: String, name: String, words: TextFieldState, before: String, send: suspend (String) -> Outcome, tell: (String) -> Unit, close: () -> Unit,
    over: (@Composable () -> Unit)? = null, box: String, focused: Boolean = false, under: (@Composable () -> Unit)? = null,
) {
    val saving = rememberSaving(name)
    val text = words.text.toString()
    val changed = text.trim() != before.trim()
    val length = Words.length(text.trim())
    AppSheet(
        title,
        close = {
            saving.left(tell)
            close()
        },
        unsaved = changed, done = saving.done(changed), action = SheetAction(action, saving.busy, changed && text.isNotBlank() && length <= Discussion.MOST) { saving.run { send(text) } },
    ) {
        over?.invoke()
        FormPart(wrong = (saving.answer as? Outcome.Failed)?.words) {
            GlassField(words, box, if (focused) Modifier.takesFocus() else Modifier, name = box, lines = 12, least = 4, wrong = length > Discussion.MOST, keyboard = KeyboardOptions(KeyboardCapitalization.Sentences))
            if (length > Discussion.MOST - NEAR) Text("${Words.formatCount(length)} / ${Words.formatCount(Discussion.MOST)}", Modifier.fillMaxWidth(), color = if (length > Discussion.MOST) Theme.colors.danger else Theme.colors.inkMuted, textAlign = TextAlign.End, style = Theme.footnote)
        }
        under?.invoke()
    }
}

/** From how many characters before the most on they're counted. */
private const val NEAR = 200

/** What was typed, as a page of the book. */
private fun TextFieldState.page(pages: Int) = (text.toString().toIntOrNull() ?: 1).coerceIn(1, pages)

@Composable
private fun NamedPages(first: TextFieldState, last: TextFieldState) = Row(horizontalArrangement = Arrangement.spacedBy(10.dp), verticalAlignment = Alignment.CenterVertically) {
    NumberField(first, "First page", "First page", wrong = false, Modifier.weight(1f), next = true, typed = Pages)
    Text("to", color = Theme.colors.inkMuted, style = Theme.callout)
    NumberField(last, "Last page", "Last page", wrong = false, Modifier.weight(1f), typed = Pages)
}

private val Pages = digits(6)

/** A percent of the book, whole ones from the [earliest] on. */
@OptIn(ExperimentalMaterial3Api::class)
@Composable
private fun Place(name: String, place: Double, earliest: Double, move: (Double) -> Unit) = Column {
    val says = Discussion.place(place)
    // Nothing comes after the end.
    val moves = earliest < 100
    Beside(if (moves) Modifier.fillMaxWidth().clearAndSetSemantics {} else Modifier.fillMaxWidth()) {
        Text(name, color = Theme.colors.inkMuted, style = Theme.callout)
        Text(says, style = Theme.callout.copy(fontWeight = FontWeight.SemiBold, fontFeatureSettings = "tnum"))
    }
    if (!moves) return@Column
    val at = remember(earliest) { SliderState(place.toFloat(), (99 - earliest).toInt(), trackRange = earliest.toFloat()..100f) }.also { it.value = place.toFloat() }
    Slider(
        at, { move(it.roundToInt().toDouble()) },
        Modifier.fillMaxWidth().semantics {
            contentDescription = name
            stateDescription = says
        },
        colors = SliderDefaults.colors(
            thumbColor = Theme.colors.accent, activeTrackColor = Theme.colors.accent, inactiveTrackColor = Theme.colors.surfaceSunken,
            activeTickColor = Color.Transparent, inactiveTickColor = Color.Transparent,
        ),
    )
}

/** When the others get to read it. */
@Composable
private fun Opens(kind: SpotKind, to: Double) = Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
    TextIcon(R.drawable.lock, 18.dp, Theme.colors.accent)
    Text(Passages.opens(kind, to), Modifier.weight(1f), color = Theme.colors.accent, style = Theme.footnote)
}

@Composable
private fun PastYou() = Text("That's past where you are, so you're tagging it for readers further along.", color = Theme.colors.accent, style = Theme.footnote)
