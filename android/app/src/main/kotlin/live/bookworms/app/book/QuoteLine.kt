package live.bookworms.app.book

import androidx.compose.foundation.clickable
import androidx.compose.foundation.gestures.detectTapGestures
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.FlowRow
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.offset
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.material3.Icon
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.draw.drawBehind
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.hapticfeedback.HapticFeedbackType
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.LocalHapticFeedback
import androidx.compose.ui.res.painterResource
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.em
import live.bookworms.app.R
import live.bookworms.app.data.SavedQuote
import live.bookworms.app.design.Avatar
import live.bookworms.app.design.Choice
import live.bookworms.app.design.ChoiceMenu
import live.bookworms.app.design.NO_SHARING
import live.bookworms.app.design.SmallPill
import live.bookworms.app.design.Theme
import live.bookworms.app.design.copyWords
import live.bookworms.app.design.emptyPlace
import live.bookworms.app.design.shareWords
import live.bookworms.rules.Quotes
import live.bookworms.rules.SpaceBook
import live.bookworms.rules.WebLinks
import live.bookworms.rules.WordFilter

/**
 * A passage somebody saved, with its note, whose it is ([by] is drawn in place of that) and where it's from. [covers]:
 * swear words are covered. One you shouldn't read yet waits, and [covered] says so. [say] tells what
 * didn't work, [picture] makes one of it, and [more] adds what else can be done with it.
 */
@Composable
internal fun QuoteLine(
    quote: SavedQuote, book: SpaceBook, covers: Boolean, say: (String) -> Unit, picture: () -> Unit, covered: String = Quotes.COVERED, by: (@Composable () -> Unit)? = if (quote.mine) null else ({ Whose(quote) }),
    more: MutableList<Choice>.() -> Unit,
) {
    var revealed by rememberSaveable { mutableStateOf(false) }
    if (quote.covered && !revealed) {
        Column(Modifier.fillMaxWidth().emptyPlace(14.dp).padding(12.dp), verticalArrangement = Arrangement.spacedBy(10.dp)) {
            Line {
                by?.invoke()
                Text(covered, color = Theme.colors.inkMuted, style = Theme.footnote)
            }
            SmallPill("Tap to reveal", { revealed = true })
        }
        return
    }
    val context = LocalContext.current
    val touch = LocalHapticFeedback.current
    val accent = Theme.colors.accent
    var menu by remember { mutableStateOf(false) }
    // Holding it is a second way to its menu.
    Row(
        Modifier.fillMaxWidth().pointerInput(Unit) {
            detectTapGestures(onLongPress = {
                touch.performHapticFeedback(HapticFeedbackType.LongPress)
                menu = true
            })
        }.drawBehind { drawRect(accent, Offset.Zero, Size(2.dp.toPx(), size.height)) }.padding(start = 14.dp),
    ) {
        Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(8.dp)) {
            Text("“${WordFilter.shown(quote.body, covers)}”", color = Theme.colors.ink, style = Theme.display(17).copy(fontWeight = FontWeight.Normal, lineHeight = 1.4.em))
            quote.note?.takeIf { it.isNotBlank() }?.let { Text(WordFilter.shown(it, covers), color = Theme.colors.inkMuted, style = Theme.callout) }
            Line {
                by?.invoke()
                Quotes.placeText(quote.percent, quote.placeLabel)?.let { Text(it, color = Theme.colors.inkMuted, style = Theme.footnote) }
                if (quote.pinned) Tag("Pinned")
                if (quote.onlyMe) Tag("Only me")
            }
        }
        // Its dots stand at the card's edge, beside the first line.
        Box(Modifier.offset(13.dp, (-11).dp)) {
            Box(
                Modifier.size(48.dp).clip(CircleShape).clickable(role = Role.Button) { menu = true }.semantics { contentDescription = "Quote options" },
                contentAlignment = Alignment.Center,
            ) { Icon(painterResource(R.drawable.more), null, Modifier.size(22.dp), tint = Theme.colors.inkMuted) }
            ChoiceMenu(menu, { menu = false }, buildList {
                add(Choice("Share", R.drawable.share) { if (!context.shareWords(Quotes.shareText(quote.body, book.title, book.authors, WebLinks.book(book.id)))) say(NO_SHARING) })
                add(Choice("Share as picture", R.drawable.picture) { picture() })
                add(Choice("Copy", R.drawable.copy) { context.copyWords(Quotes.shareText(quote.body, book.title, book.authors)) })
                more()
            })
        }
    }
}

/** What you can do with one of your own. One that's only yours isn't pinned. */
internal fun MutableList<Choice>.forYours(quote: SavedQuote, edit: () -> Unit, pin: () -> Unit, delete: () -> Unit) {
    add(Choice("Edit", R.drawable.edit) { edit() })
    if (!quote.onlyMe) add(Choice(if (quote.pinned) "Unpin" else "Pin to profile", if (quote.pinned) R.drawable.unpin else R.drawable.pin) { pin() })
    add(Choice("Delete", R.drawable.remove, danger = true, apart = true) { delete() })
}

/** Small things on a line, and on the next when they don't fit. */
@Composable
private fun Line(content: @Composable () -> Unit) = FlowRow(horizontalArrangement = Arrangement.spacedBy(8.dp), verticalArrangement = Arrangement.spacedBy(6.dp), itemVerticalAlignment = Alignment.CenterVertically) { content() }

@Composable
private fun Whose(quote: SavedQuote) {
    val name = quote.displayName ?: "A reader"
    Row(horizontalArrangement = Arrangement.spacedBy(6.dp), verticalAlignment = Alignment.CenterVertically) {
        Avatar(quote.avatarUrl, name, Modifier.size(20.dp))
        Text(name, color = Theme.colors.inkMuted, style = Theme.footnote.copy(fontWeight = FontWeight.SemiBold))
    }
}
