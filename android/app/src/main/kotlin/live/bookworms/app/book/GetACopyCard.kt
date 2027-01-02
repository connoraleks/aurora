package live.bookworms.app.book

import androidx.compose.animation.animateContentSize
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.alpha
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.clearAndSetSemantics
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.AnnotatedString
import androidx.compose.ui.text.SpanStyle
import androidx.compose.ui.text.buildAnnotatedString
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.withStyle
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import java.util.Locale
import live.bookworms.app.R
import live.bookworms.app.design.Beside
import live.bookworms.app.design.CardAction
import live.bookworms.app.design.Chevron
import live.bookworms.app.design.Fold
import live.bookworms.app.design.FoldRow
import live.bookworms.app.design.Lines
import live.bookworms.app.design.NO_BROWSER
import live.bookworms.app.design.Overline
import live.bookworms.app.design.RowDivider
import live.bookworms.app.design.TextIcon
import live.bookworms.app.design.Theme
import live.bookworms.app.design.TitledCard
import live.bookworms.app.design.openLink
import live.bookworms.app.discover.SmallPrint
import live.bookworms.app.friends.BorrowOffers
import live.bookworms.app.friends.Offers
import live.bookworms.app.library.Note
import live.bookworms.app.usage.LocalCounts
import live.bookworms.rules.GetACopy
import live.bookworms.rules.PrintShop
import live.bookworms.rules.Signal

/**
 * Whether links to shops show. Google Play's rules on links to where digital books are sold don't
 * settle stores like these (read on 2026-12-29), so only free and library copies do, and the
 * printed book.
 */
object Shops {
    const val SHOWN = false

    /** On a phone set to the US, where the shop for printed books is. */
    fun printBooks(): Boolean = PrintShop.sellsIn(Locale.getDefault().country)
}

/** So many shops show before "All N stores". */
private const val FIRST = 2

/** Where to have a book you haven't started: from a friend, free, from your library, and from shops where they may show (GetACopyCard on the iPhone). */
@Composable
internal fun GetACopyCard(card: GetACopy?, offers: Offers?, say: (String) -> Unit) = TitledCard("Get a copy", end = if (card == null || card.foldPurchases || card.shopGroups.all { it.isPrint }) null else ({ SmallPrint("Opens the store's site") })) { Ways(card, offers, short = true, say) }

/** The same as a row of "More", once you've begun it. */
@Composable
internal fun GetACopyRow(card: GetACopy?, offers: Offers?, say: (String) -> Unit) = FoldRow(R.drawable.bag, "Get a copy", if (offers != null) "A friend would lend it" else card?.let(::rowWords)) { Ways(card, offers, short = false, say) }

/** A friend's copy comes first. */
@Composable
private fun Ways(card: GetACopy?, offers: Offers?, short: Boolean, say: (String) -> Unit) = Column(verticalArrangement = Arrangement.spacedBy(14.dp)) {
    if (offers != null) BorrowOffers(offers)
    if (card != null) Copies(card, short, say)
}

internal fun rowWords(card: GetACopy): String {
    val free = card.open.any { !it.isLibrary }
    return when {
        card.shopCount == 0 -> if (free) "Free copies" else "Libraries"
        card.shopGroups.all { it.isPrint } -> if (free) "Free copies and the print book" else if (card.open.isNotEmpty()) "Libraries and the print book" else "The print book"
        free -> "Stores and free copies"
        card.open.isNotEmpty() -> "Libraries and stores"
        else -> "Stores"
    }
}

@Composable
private fun Copies(card: GetACopy, short: Boolean, say: (String) -> Unit) = Column(Modifier.animateContentSize(), verticalArrangement = Arrangement.spacedBy(14.dp)) {
    var all by rememberSaveable { mutableStateOf(false) }
    card.note?.let { CopyNote(it) }
    for (group in card.open) CopyGroup(group, say)
    when {
        card.shopCount == 0 -> {}
        card.foldPurchases -> {
            RowDivider()
            Fold(all, { all = !all }) {
                Row(horizontalArrangement = Arrangement.spacedBy(6.dp), verticalAlignment = Alignment.CenterVertically) {
                    Beside(Modifier.weight(1f), under = 2.dp) {
                        Text("Buy another edition", style = Theme.callout.copy(fontWeight = FontWeight.SemiBold))
                        Text("${card.shopCount} stores", color = Theme.colors.inkMuted, style = Theme.callout)
                    }
                    Chevron(all)
                }
            }
            if (all) for (group in card.shopGroups) CopyGroup(group, say)
        }
        short && card.shopCount > FIRST && !all -> {
            Column(verticalArrangement = Arrangement.spacedBy(6.dp)) {
                // Under the libraries, so the first shops don't read as more places to borrow.
                if (card.open.isNotEmpty()) GroupTitle("Stores")
                Lines(card.shopGroups.flatMap { it.links }.take(FIRST), { it.id }) { CopyRow(it, say) }
            }
            CardAction("All ${card.shopCount} stores") { all = true }
        }
        else -> for (group in card.shopGroups) CopyGroup(group, say)
    }
}

@Composable
private fun CopyGroup(group: GetACopy.Group, say: (String) -> Unit) = Column(verticalArrangement = Arrangement.spacedBy(6.dp)) {
    GroupTitle(group.title)
    group.note?.let { CopyNote(it) }
    Lines(group.links, { it.id }) { CopyRow(it, say) }
    group.footnote?.let { SmallPrint(it) }
}

@Composable
private fun GroupTitle(words: String) = Box(Modifier.semantics(mergeDescendants = true) { heading() }) { Overline(words) }

/** What a [GetACopy.Tone] is written in. */
private val GetACopy.Tone.ink: Color
    @Composable get() = when (this) {
        GetACopy.Tone.Good -> Theme.colors.success
        GetACopy.Tone.Warn -> Theme.colors.accent
        GetACopy.Tone.Plain -> Theme.colors.inkMuted
    }

/** And what it stands on. */
private val GetACopy.Tone.wash: Color
    @Composable get() = when (this) {
        GetACopy.Tone.Good -> Theme.colors.success.copy(alpha = 0.12f)
        GetACopy.Tone.Warn -> Theme.colors.accent.copy(alpha = 0.12f)
        GetACopy.Tone.Plain -> Theme.colors.surfaceSunken
    }

/** A line of advice, tinted for what it says. */
@Composable
private fun CopyNote(note: GetACopy.Note) = Row(
    Modifier.fillMaxWidth().background(note.look.wash, RoundedCornerShape(12.dp)).padding(horizontal = 12.dp, vertical = 10.dp),
    horizontalArrangement = Arrangement.spacedBy(8.dp),
) {
    Box(Modifier.padding(top = 6.dp).size(8.dp).background(note.look.ink, CircleShape))
    Text(
        buildAnnotatedString {
            note.lead?.let { withStyle(SpanStyle(fontWeight = FontWeight.SemiBold)) { append("$it ") } }
            append(note.text)
        },
        color = Theme.colors.ink, style = Theme.footnote,
    )
}

/** What starts the line of a place to have a book. */
@Composable
internal fun CopyTile(mark: @Composable () -> Unit) =
    Box(Modifier.size(36.dp * LocalDensity.current.fontScale.coerceIn(1f, 2f)).background(Theme.colors.surfaceSunken, RoundedCornerShape(10.dp)).clearAndSetSemantics {}, contentAlignment = Alignment.Center) { mark() }

/** One place to have it. */
@Composable
private fun CopyRow(link: GetACopy.Link, say: (String) -> Unit) =
    StoreRow(link.id, link.monogram, AnnotatedString(link.name), link.detail, "${link.name}. ${link.detail}. ${link.tagLabel}.", link.url, say) { CopyTag(link) }

/** A store or a library, which opens its app or the browser. [says] is all of it to TalkBack, and a [tag] ends it, or stands under it in large text. */
@Composable
internal fun StoreRow(id: String, monogram: String, name: AnnotatedString, detail: String, says: String, url: String, say: (String) -> Unit, tag: (@Composable () -> Unit)? = null) {
    val context = LocalContext.current
    val large = Theme.largeText
    val counts = LocalCounts.current
    val open = {
        counts.count(Signal.storeOpened(id))
        if (!context.openLink(url)) say(NO_BROWSER)
    }
    Row(
        Modifier.fillMaxWidth().clip(RoundedCornerShape(12.dp)).clickable(role = Role.Button, onClickLabel = "Open its app or your browser", onClick = open)
            .semantics(mergeDescendants = true) { contentDescription = says }.heightIn(min = 48.dp).padding(vertical = 8.dp),
        horizontalArrangement = Arrangement.spacedBy(12.dp), verticalAlignment = Alignment.CenterVertically,
    ) {
        CopyTile { Text(monogram, maxLines = 1, style = Theme.footnote.copy(fontWeight = FontWeight.Bold)) }
        Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(2.dp)) {
            Text(name, color = Theme.colors.ink, style = Theme.callout.copy(fontWeight = FontWeight.SemiBold))
            if (detail.isNotEmpty()) SmallPrint(detail)
            if (large) tag?.invoke()
        }
        if (!large) tag?.invoke()
        TextIcon(R.drawable.out, 16.dp, Theme.colors.inkFaint)
    }
}

/** "Free", "Library card", "DRM-free" or "Check store". */
@Composable
private fun CopyTag(link: GetACopy.Link) = Text(
    link.tagLabel, Modifier.background(link.look.wash, CircleShape).padding(horizontal = 8.dp, vertical = 4.dp),
    color = link.look.ink, maxLines = 1, style = Theme.footnote.copy(fontSize = 12.sp, lineHeight = 16.sp, fontWeight = FontWeight.SemiBold),
)
