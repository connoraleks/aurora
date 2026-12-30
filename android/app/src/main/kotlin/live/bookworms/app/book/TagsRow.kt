package live.bookworms.app.book

import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.FlowRow
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.defaultMinSize
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.foundation.text.input.clearText
import androidx.compose.foundation.text.input.rememberTextFieldState
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.key
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.draw.drawBehind
import androidx.compose.ui.geometry.CornerRadius
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.graphics.drawscope.Stroke
import androidx.compose.ui.semantics.LiveRegionMode
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.clearAndSetSemantics
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.liveRegion
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.input.ImeAction
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import live.bookworms.app.R
import live.bookworms.app.design.FoldRow
import live.bookworms.app.design.GlassField
import live.bookworms.app.design.Hint
import live.bookworms.app.design.OnCard
import live.bookworms.app.design.SmallPill
import live.bookworms.app.design.TextIcon
import live.bookworms.app.design.Theme
import live.bookworms.app.design.reaching
import live.bookworms.app.design.seen
import live.bookworms.rules.BookTags
import live.bookworms.rules.TagCount

/** Your tags on a copy, and what can be done with them. */
internal class TagMoves(
    /** This copy's, in the order you added them. */
    val on: List<String>,
    /** Every tag you use, the most used first. */
    val mine: List<TagCount>,
    val add: (String) -> Unit, val remove: (String) -> Unit,
    /** Opens the Library on the books that carry it. */
    val open: (String) -> Unit,
)

private const val SHOWS = "Shows your books with this tag"

/** The Tags row of "More" (BookTagsRow on the iPhone): this copy's tags, the ones you use elsewhere, and a box for a new one. */
@Composable
internal fun TagsRow(tags: TagMoves) = FoldRow(R.drawable.tag, "Tags", BookTags.line(tags.on)) {
    val draft = rememberTextFieldState()
    var problem by rememberSaveable { mutableStateOf<String?>(null) }
    val typed = draft.text.toString()
    val full = tags.on.size >= BookTags.PER_BOOK
    fun submit(tag: String) {
        // The note over the box already says why.
        if (BookTags.tooLong(tag)) return
        problem = BookTags.problem(tag, tags.on)
        if (problem != null) return
        tags.add(BookTags.knownSpelling(tags.mine, tag))
        draft.clearText()
    }

    Hint("Your own labels for this book, like comfort read or borrowed from Mom. Only you see them.")
    if (tags.on.isNotEmpty()) Pills(between = 0.dp) { for (tag in tags.on) key(tag) { Chip(tag, { tags.open(tag) }) { tags.remove(tag) } } }
    if (full) return@FoldRow Hint("That's ${BookTags.PER_BOOK} tags, the most a book can have. Take one off to add another.")
    // When none of yours goes with what's typed, all of them stay.
    val suggested = BookTags.suggestions(tags.mine, tags.on, typed).ifEmpty { BookTags.suggestions(tags.mine, tags.on) }
    if (suggested.isNotEmpty()) {
        Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
            Text("Tags you use", color = Theme.colors.inkMuted, style = Theme.footnote)
            Pills { for (tag in suggested) key(tag) { SmallPill(tag, { submit(tag) }, icon = R.drawable.plus, says = "Add tag $tag") } }
        }
    }
    // Over the box: what's under it the keyboard covers.
    val wrong = if (BookTags.tooLong(typed)) "A tag can be up to ${BookTags.MAX} characters." else problem
    if (wrong != null) Text(wrong, Modifier.semantics { liveRegion = LiveRegionMode.Polite }, color = Theme.colors.danger, style = Theme.callout)
    Row(horizontalArrangement = Arrangement.spacedBy(12.dp), verticalAlignment = Alignment.CenterVertically) {
        GlassField(
            draft, "New tag", wrong = wrong != null, keyboard = KeyboardOptions(imeAction = ImeAction.Done), onChange = { problem = null }, onSubmit = { submit(draft.text.toString()) },
            around = Modifier.weight(1f, fill = false).widthIn(max = 320.dp),
        )
        SmallPill("Add tag", { submit(typed) }, enabled = BookTags.clean(typed).isNotEmpty() && !BookTags.tooLong(typed))
    }
}

@Composable
private fun Pills(between: Dp = 14.dp, content: @Composable () -> Unit) = FlowRow(horizontalArrangement = Arrangement.spacedBy(8.dp), verticalArrangement = Arrangement.spacedBy(between)) { content() }

/** A tag of this book: its name opens the Library, the ✕ takes it off. */
@Composable
private fun Chip(tag: String, open: () -> Unit, remove: () -> Unit) = OnCard {
    // Drawn lower than its two buttons take taps on.
    val under = Theme.card.surface
    val line = Theme.card.line
    Row(
        Modifier.reaching().drawBehind {
            val by = 7.dp.toPx()
            val high = size.height - 2 * by
            drawRoundRect(under, Offset(0f, by), Size(size.width, high), CornerRadius(high / 2))
            drawRoundRect(line, Offset(0f, by), Size(size.width, high), CornerRadius(high / 2), Stroke(1.dp.toPx()))
        },
        verticalAlignment = Alignment.CenterVertically,
    ) {
        Box(Modifier.weight(1f, fill = false).clickable(onClickLabel = SHOWS, role = Role.Button, onClick = open).defaultMinSize(48.dp, 48.dp).padding(start = 14.dp, end = 2.dp), contentAlignment = Alignment.Center) {
            Text(tag, maxLines = 1, overflow = TextOverflow.Ellipsis, style = Theme.footnote.copy(fontWeight = FontWeight.SemiBold))
        }
        Box(Modifier.size(48.dp).clip(CircleShape).clickable(role = Role.Button, onClick = remove).semantics { contentDescription = "Remove tag $tag" }, contentAlignment = Alignment.Center) {
            TextIcon(R.drawable.close, 14.dp, Theme.colors.inkMuted)
        }
    }
}

/** Your tags as ribbons under the title. */
@Composable
internal fun TagRibbons(tags: TagMoves) {
    if (tags.on.isEmpty()) return
    FlowRow(Modifier.padding(top = 2.dp), horizontalArrangement = Arrangement.spacedBy(6.dp), verticalArrangement = Arrangement.spacedBy(6.dp)) {
        for (tag in tags.on) key(tag) {
            Box(
                Modifier.reaching().clickable(onClickLabel = SHOWS, role = Role.Button) { tags.open(tag) }.semantics { contentDescription = "Your tag $tag" }.defaultMinSize(48.dp, 48.dp),
                contentAlignment = Alignment.CenterStart,
            ) { Ribbon(tag, Modifier.seen()) }
        }
    }
}

/** Square at its colored edge, and round at the far end. */
private val RibbonShape = RoundedCornerShape(topStart = 3.dp, bottomStart = 3.dp, topEnd = 14.dp, bottomEnd = 14.dp)

@Composable
private fun Ribbon(tag: String, modifier: Modifier) = OnCard {
    val edge = Theme.colors.accent
    Text(
        tag, modifier.clip(RibbonShape).background(Theme.card.surface).drawBehind { drawRect(edge, size = Size(3.dp.toPx(), size.height)) }.border(1.dp, Theme.card.line, RibbonShape)
            .padding(start = 10.dp, end = 11.dp, top = 5.dp, bottom = 5.dp).clearAndSetSemantics {},
        color = Theme.colors.ink, maxLines = 1, overflow = TextOverflow.Ellipsis, style = Theme.footnote.copy(fontWeight = FontWeight.Medium),
    )
}
